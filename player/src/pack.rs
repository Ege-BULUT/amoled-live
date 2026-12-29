//! The `.amoled` package and the signed index.
//!
//! Package: "AMOLED1\n", SHA-256 of the rest, then raw deflate of entries:
//! u8 name length, name, u32 LE size, bytes.
//!
//! Trust, end to end:
//! 1. The public repository holds the source. Its CI compiles and packs it.
//! 2. The CI signs index.json with an Ed25519 key. The public half is built into every client.
//! 3. The index lists the SHA-256 of each package, so no host or mirror can swap one.
//! 4. A client unpacks with size limits, validates the manifest and every shader again,
//!    and runs the result on the GPU only. There is no script, no network and no file access.
//! 5. Each fingerprint includes the parent's, so a remix pins the history it came from.
use crate::format::{FILES, Files, Pass, Wallpaper};
use base64::{Engine, prelude::BASE64_STANDARD as B64};
use ed25519_dalek::{Signature, Signer, SigningKey, VerifyingKey};
use flate2::{Compression, read::DeflateDecoder, write::DeflateEncoder};
use sha2::{Digest, Sha256};
use std::{collections::BTreeMap, io::{Read, Write}, path::Path};

const MAGIC: &[u8] = b"AMOLED1\n";
pub const MAX_PACKED: usize = 8 << 20;
const MAX_UNPACKED: u64 = 32 << 20;
pub const TRUSTED_KEY: &str = include_str!("../runtime/trusted.pub");

pub fn hex(bytes: impl AsRef<[u8]>) -> String {
    bytes.as_ref().iter().map(|b| format!("{b:02x}")).collect()
}
pub fn sha256(bytes: &[u8]) -> String {
    hex(Sha256::digest(bytes))
}

/// Compiled GLSL ES for the browser and Android travels with the source.
fn with_compiled(files: &Files) -> Result<Files, String> {
    let w = Wallpaper::from_files(files)?;
    let mut out = files.clone();
    let mut add = |name: &str, pass| w.to_gles(pass).map(|code| out.insert(format!("gles/{name}"), code.into()));
    add("glyph", Pass::Glyph)?;
    if w.manifest.glow > 0.0 {
        add("glow", Pass::Glow)?;
    }
    match w.manifest.draws {
        crate::format::Draws::Cells => add("cells", Pass::Cells)?,
        crate::format::Draws::Pixels => {
            add("pixels", Pass::Pixels)?;
            add("convert", Pass::Convert)?
        }
    };
    if w.state.is_some() {
        add("state", Pass::State)?;
    }
    Ok(out)
}

pub fn pack(files: &Files) -> Result<Vec<u8>, String> {
    let mut deflate = DeflateEncoder::new(Vec::new(), Compression::best());
    for (name, bytes) in &with_compiled(files)? {
        deflate.write_all(&[name.len() as u8]).unwrap();
        deflate.write_all(name.as_bytes()).unwrap();
        deflate.write_all(&(bytes.len() as u32).to_le_bytes()).unwrap();
        deflate.write_all(bytes).unwrap();
    }
    let body = deflate.finish().unwrap();
    let out = [MAGIC, &Sha256::digest(&body), &body].concat();
    if out.len() > MAX_PACKED {
        return Err(format!("package is {} MB, the limit is {} MB", out.len() >> 20, MAX_PACKED >> 20));
    }
    Ok(out)
}

/// Source files only. Compiled code from a package is never trusted on the desktop.
pub fn unpack(bytes: &[u8]) -> Result<Files, String> {
    let rest = bytes.strip_prefix(MAGIC).filter(|r| r.len() > 32 && bytes.len() <= MAX_PACKED);
    let (sum, body) = rest.ok_or("not an .amoled package")?.split_at(32);
    if Sha256::digest(body)[..] != *sum {
        return Err("the package is damaged".into());
    }
    let mut raw = Vec::new();
    DeflateDecoder::new(body).take(MAX_UNPACKED + 1).read_to_end(&mut raw).map_err(|e| e.to_string())?;
    if raw.len() as u64 > MAX_UNPACKED {
        return Err("the package unpacks to more than 32 MB".into());
    }
    let mut files = Files::new();
    let mut rest = &raw[..];
    let mut take = |n: usize| -> Result<&[u8], String> {
        let (head, tail) = rest.split_at_checked(n).ok_or("the package is cut short")?;
        rest = tail;
        Ok(head)
    };
    while let Ok(n) = take(1) {
        let name = std::str::from_utf8(take(n[0] as usize)?).map_err(|_| "bad file name")?.to_string();
        let size = u32::from_le_bytes(take(4)?.try_into().unwrap()) as usize;
        let data = take(size)?.to_vec();
        // Names come from a fixed list, so a package cannot write anywhere else.
        if FILES.contains(&name.as_str()) {
            if files.insert(name, data).is_some() {
                return Err("a file appears twice".into());
            }
        } else if !name.starts_with("gles/") {
            return Err(format!("unexpected file '{name}'"));
        }
    }
    Ok(files)
}

/// Hash of the source chained to the parent's fingerprint.
pub fn fingerprint(files: &Files, parent: Option<&str>) -> String {
    let mut h = Sha256::new();
    h.update(parent.unwrap_or("origin"));
    for (name, bytes) in files {
        h.update((name.len() as u64).to_le_bytes());
        h.update(name);
        h.update((bytes.len() as u64).to_le_bytes());
        h.update(bytes);
    }
    hex(h.finalize())
}

/// Fingerprints for a whole gallery. Fails on a missing parent or a loop.
pub fn lineage(all: &BTreeMap<String, (Files, Option<String>)>) -> Result<BTreeMap<String, String>, String> {
    let mut done: BTreeMap<String, String> = BTreeMap::new();
    while done.len() < all.len() {
        let before = done.len();
        for (id, (files, parent)) in all {
            if done.contains_key(id) {
                continue;
            }
            let print = match parent {
                None => fingerprint(files, None),
                Some(p) if !all.contains_key(p) => return Err(format!("{id}: remixOf '{p}' does not exist")),
                Some(p) => match done.get(p) {
                    Some(parent) => fingerprint(files, Some(parent)),
                    None => continue,
                },
            };
            done.insert(id.clone(), print);
        }
        if done.len() == before {
            return Err("remixOf forms a loop".into());
        }
    }
    Ok(done)
}

pub fn generate_key() -> Result<(String, String), String> {
    let mut seed = [0u8; 32];
    getrandom::fill(&mut seed).map_err(|e| e.to_string())?;
    let key = SigningKey::from_bytes(&seed);
    Ok((B64.encode(seed), B64.encode(key.verifying_key().as_bytes())))
}

pub fn sign(secret: &str, data: &[u8]) -> Result<String, String> {
    let seed = B64.decode(secret.trim()).ok().and_then(|b| <[u8; 32]>::try_from(b).ok());
    let key = SigningKey::from_bytes(&seed.ok_or("the signing key must be 32 bytes in base64")?);
    if B64.encode(key.verifying_key().as_bytes()) != TRUSTED_KEY.trim() {
        return Err("this signing key does not match runtime/trusted.pub".into());
    }
    Ok(B64.encode(key.sign(data).to_bytes()))
}

pub fn verify(data: &[u8], signature: &str) -> Result<(), String> {
    verify_with(TRUSTED_KEY, data, signature)
}
fn verify_with(public: &str, data: &[u8], signature: &str) -> Result<(), String> {
    let check = || {
        let key = <[u8; 32]>::try_from(B64.decode(public.trim()).ok()?).ok()?;
        let signature = Signature::from_slice(&B64.decode(signature.trim()).ok()?).ok()?;
        VerifyingKey::from_bytes(&key).ok()?.verify_strict(data, &signature).ok()
    };
    check().ok_or("the signature is not valid, refusing to use this data".into())
}

/// Write unpacked source files into a folder.
pub fn write_folder(files: &Files, dir: &Path) -> Result<(), String> {
    // Built aside and then renamed, so a full disk never leaves half a wallpaper behind.
    let aside = dir.with_extension("new");
    let _ = std::fs::remove_dir_all(&aside);
    std::fs::create_dir_all(&aside).map_err(|e| format!("{}: {e}", aside.display()))?;
    for (name, bytes) in files {
        std::fs::write(aside.join(name), bytes).map_err(|e| format!("{name}: {e}"))?;
    }
    let _ = std::fs::remove_dir_all(dir);
    std::fs::rename(&aside, dir).map_err(|e| format!("{}: {e}", dir.display()))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn files() -> Files {
        crate::format::read_folder(Path::new("../wallpapers/widow-walk")).unwrap()
    }

    #[test]
    fn package_round_trip_and_tampering() {
        let files = files();
        let mut package = pack(&files).unwrap();
        assert_eq!(unpack(&package).unwrap(), files);
        let last = package.len() - 1;
        package[last] ^= 1;
        assert_eq!(unpack(&package).unwrap_err(), "the package is damaged");
        assert!(unpack(b"AMOLED1\n").is_err());
    }

    #[test]
    fn refuses_foreign_files() {
        let mut body = DeflateEncoder::new(Vec::new(), Compression::fast());
        body.write_all(b"\x0a../evil.sh\x01\0\0\0x").unwrap();
        let body = body.finish().unwrap();
        let package = [MAGIC, &Sha256::digest(&body), &body].concat();
        assert!(unpack(&package).unwrap_err().contains("unexpected file"));
    }

    #[test]
    fn signatures() {
        let (secret, public) = generate_key().unwrap();
        let key = SigningKey::from_bytes(&B64.decode(secret).unwrap().try_into().unwrap());
        let signature = B64.encode(key.sign(b"index").to_bytes());
        assert!(verify_with(&public, b"index", &signature).is_ok());
        assert!(verify_with(&public, b"indeX", &signature).is_err());
        assert!(verify_with(&generate_key().unwrap().1, b"index", &signature).is_err());
    }

    #[test]
    fn a_remix_pins_its_history() {
        let mut all = BTreeMap::from([
            ("a".to_string(), (files(), None)),
            ("b".to_string(), (files(), Some("a".to_string()))),
        ]);
        let before = lineage(&all).unwrap();
        all.get_mut("a").unwrap().0.insert("art.txt".into(), b"x".to_vec());
        assert_ne!(before["b"], lineage(&all).unwrap()["b"]);
        all.get_mut("a").unwrap().1 = Some("b".into());
        assert!(lineage(&all).unwrap_err().contains("loop"));
    }
}
