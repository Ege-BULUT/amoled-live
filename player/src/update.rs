//! Keeps this program up to date. Every release has a list of checksums, signed with the key
//! whose public half is built in, so nobody else can publish an update for it.
use crate::{config, gallery, pack};
use flate2::read::DeflateDecoder;
use sha2::{Digest, Sha256};
#[cfg(target_os = "macos")]
use std::process::Command;
use std::{
    fs,
    io::{self, ErrorKind, Read, Write},
    path::{Path, PathBuf},
};

const RELEASES: &str = "https://github.com/Ege-BULUT/amoled-live/releases/latest/download";
pub const VERSION: &str = env!("CARGO_PKG_VERSION");
const PACKAGE: &str = if cfg!(target_os = "macos") {
    "-mac-portable.zip"
} else if cfg!(windows) {
    "-windows-portable.zip"
} else {
    "-linux-portable.zip"
};
#[cfg(not(target_os = "macos"))]
const PROGRAMS: &[&str] = if cfg!(windows) { &["amoled.exe", "amoled-live.exe"] } else { &["amoled"] };

pub enum Found {
    Current,
    /// On disk already. It runs after the next start.
    Installed(String),
    /// This copy cannot replace itself: a system package, a locked folder or a build of your own.
    Manual(String),
}

fn number(version: &str) -> Option<[u32; 3]> {
    let parts: Vec<u32> = version.split('.').map(|p| p.parse().ok()).collect::<Option<_>>()?;
    parts.try_into().ok()
}

/// The version, file name and checksum of our package, if the list has one newer than `own`.
fn newer(list: &str, own: &str) -> Option<(String, String, String)> {
    let line = list.lines().find(|l| l.ends_with(PACKAGE))?;
    let (sha256, file) = line.split_once("  ")?;
    let version = file.strip_prefix("amoled-live-")?.strip_suffix(PACKAGE)?;
    (number(version)? > number(own)?).then(|| (version.into(), file.into(), sha256.into()))
}

/// What to replace: the Mac app, or the folder of a portable or installed copy.
fn place() -> Option<PathBuf> {
    let own = config::own();
    if cfg!(target_os = "macos") {
        // The outermost .app: the player runs from the helper inside it.
        return own.ancestors().filter(|p| p.extension().is_some_and(|e| e == "app")).last().map(Path::to_path_buf);
    }
    let folder = own.parent()?;
    (folder.join("data").is_dir() || folder.join("unins000.exe").is_file()).then(|| folder.to_path_buf())
}

fn open(file: &str) -> Result<Box<dyn Read>, String> {
    let base = std::env::var("AMOLED_RELEASES").unwrap_or(RELEASES.into());
    let fail = |e: String| format!("{base}/{file}: {e}");
    if !base.starts_with("https://") {
        return fs::File::open(Path::new(&base).join(file)).map(|f| Box::new(f) as _).map_err(|e| fail(e.to_string()));
    }
    let response = gallery::http(15 * 60).get(format!("{base}/{file}")).call().map_err(|e| fail(e.to_string()))?;
    if !response.status().is_success() {
        return Err(fail(format!("the server answered {}", response.status().as_u16())));
    }
    Ok(Box::new(response.into_body().into_reader()))
}

fn text(file: &str) -> Result<String, String> {
    let mut out = String::new();
    open(file)?.take(64 << 10).read_to_string(&mut out).map_err(|e| format!("{file}: {e}"))?;
    Ok(out)
}

/// Looks for a newer release and puts it in place of this one.
pub fn run() -> Result<Found, String> {
    let _turn = config::lock("update").ok_or("an update is already running")?;
    let list = text("SHA256SUMS")?;
    pack::verify(list.as_bytes(), &text("SHA256SUMS.sig")?)?;
    let Some((version, file, sha256)) = newer(&list, VERSION) else { return Ok(Found::Current) };
    // This process may be older than the program on disk.
    let done = config::dir().join("updated");
    let mark = || format!("{version} {:?}", config::modified(config::own()));
    if fs::read_to_string(&done).is_ok_and(|v| v == mark()) {
        return Ok(Found::Installed(version));
    }
    let Some(place) = place() else { return Ok(Found::Manual(version)) };
    // On the same disk as the program, so that the exchange is a rename.
    let parent = if cfg!(target_os = "macos") { place.parent().unwrap_or(&place) } else { &place };
    let room = parent.join(".amoled-live-update");
    let _ = fs::remove_dir_all(&room);
    if fs::create_dir(&room).is_err() {
        return Ok(Found::Manual(version));
    }
    let result = download(&file, &sha256, &room.join("new.zip")).and_then(|_| exchange(&place, &room));
    let _ = fs::remove_dir_all(&room); // Windows keeps the running program until the next update
    match result {
        // macOS lets a person forbid apps to change apps.
        Err(e) if e.kind() == ErrorKind::PermissionDenied => return Ok(Found::Manual(version)),
        other => other.map_err(|e| e.to_string())?,
    }
    fs::write(done, mark()).map_err(|e| e.to_string())?;
    Ok(Found::Installed(version))
}

fn download(file: &str, sha256: &str, to: &Path) -> io::Result<()> {
    let (mut from, mut out, mut hash) = (open(file).map_err(io::Error::other)?.take(256 << 20), fs::File::create(to)?, Sha256::new());
    let mut part = vec![0; 64 << 10];
    loop {
        match from.read(&mut part)? {
            0 => break,
            n => {
                hash.update(&part[..n]);
                out.write_all(&part[..n])?;
            }
        }
    }
    (pack::hex(hash.finalize()) == sha256).then_some(()).ok_or_else(|| io::Error::other(format!("{file} does not match the signed list, refusing it")))
}

/// Old out, new in. If the second step fails, the old one comes back.
fn swap(old: &Path, new: &Path, room: &Path) -> io::Result<()> {
    let aside = room.join("old").join(old.file_name().unwrap());
    fs::create_dir_all(aside.parent().unwrap())?;
    fs::rename(old, &aside)?;
    fs::rename(new, old).inspect_err(|_| _ = fs::rename(&aside, old))
}

#[cfg(target_os = "macos")]
fn exchange(app: &Path, room: &Path) -> io::Result<()> {
    let tool = |program: &str, args: &[&std::ffi::OsStr]| {
        let out = Command::new(program).args(args).output()?;
        out.status.success().then_some(()).ok_or_else(|| io::Error::other(format!("{program}: {}", String::from_utf8_lossy(&out.stderr).trim())))
    };
    let new = room.join("amoled-live.app");
    tool("/usr/bin/ditto", &["-x".as_ref(), "-k".as_ref(), room.join("new.zip").as_ref(), room.as_ref()])?;
    tool("/usr/bin/codesign", &["--verify".as_ref(), "--deep".as_ref(), new.as_ref()])?;
    swap(app, &new, room)
}

#[cfg(not(target_os = "macos"))]
fn exchange(folder: &Path, room: &Path) -> io::Result<()> {
    let zip = fs::read(room.join("new.zip"))?;
    for name in PROGRAMS {
        let bytes = unzip(&zip, &format!("amoled-live/{name}")).ok_or_else(|| io::Error::other(format!("{name} is not in the package")))?;
        fs::write(room.join(name), bytes)?;
        #[cfg(unix)]
        fs::set_permissions(room.join(name), std::os::unix::fs::PermissionsExt::from_mode(0o755))?;
    }
    PROGRAMS.iter().try_for_each(|name| swap(&folder.join(name), &room.join(name), room))
}

/// One file out of a zip whose checksum is already known to be right.
#[cfg_attr(target_os = "macos", allow(dead_code))]
fn unzip(zip: &[u8], name: &str) -> Option<Vec<u8>> {
    let int = |at: usize, size: usize| Some(zip.get(at..at + size)?.iter().rev().fold(0usize, |n, b| n << 8 | *b as usize));
    let end = zip.windows(4).rposition(|w| w == b"PK\x05\x06")?;
    let mut at = int(end + 16, 4)?;
    for _ in 0..int(end + 10, 2)? {
        let (method, packed, size, long) = (int(at + 10, 2)?, int(at + 20, 4)?, int(at + 24, 4)?, int(at + 28, 2)?);
        if zip.get(at + 46..at + 46 + long)? == name.as_bytes() {
            let head = int(at + 42, 4)?;
            let start = head + 30 + int(head + 26, 2)? + int(head + 28, 2)?;
            let data = zip.get(start..start + packed)?;
            let mut out = Vec::new();
            match method {
                0 => out.extend_from_slice(data),
                8 => _ = DeflateDecoder::new(data).read_to_end(&mut out).ok()?,
                _ => return None,
            }
            return (out.len() == size).then_some(out);
        }
        at += 46 + long + int(at + 30, 2)? + int(at + 32, 2)?;
    }
    None
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn only_newer_releases_count() {
        let list = format!("aa  amoled-live-0.10.0-android.apk\nbb  amoled-live-0.10.0{PACKAGE}\n");
        let found = |own| newer(&list, own).map(|f| f.0);
        assert_eq!(newer(&list, "0.9.9"), Some(("0.10.0".into(), format!("amoled-live-0.10.0{PACKAGE}"), "bb".into())));
        assert_eq!((found("0.10.0"), found("0.10.1"), found("1.0.0")), (None, None, None));
        assert_eq!(newer(&list.replace("0.10.0", "../../0.11.0"), "0.9.9"), None);
        assert_eq!(newer("", "0.9.9"), None);
    }

    // A portable package with stand-ins: amoled holds "hello" (stored), the .exe files 300 zeros (deflated).
    const ZIP: &[u8] = include_bytes!("../tests/portable.zip");

    #[test]
    fn reads_a_zip() {
        assert_eq!(unzip(ZIP, "amoled-live/amoled").unwrap(), b"hello");
        assert_eq!(unzip(ZIP, "amoled-live/amoled.exe").unwrap(), [0; 300]);
        assert_eq!(unzip(ZIP, "amoled-live/other"), None);
        assert_eq!(unzip(&ZIP[..ZIP.len() / 2], "amoled-live/amoled"), None);
    }

    /// The first program is this very test, running, because Windows treats those differently.
    #[cfg(not(target_os = "macos"))]
    #[test]
    fn replaces_running_programs() {
        let folder = std::env::temp_dir().join(format!("amoled-update-{}", std::process::id()));
        let room = folder.join(".amoled-live-update");
        fs::create_dir_all(&room).unwrap();
        fs::write(room.join("new.zip"), ZIP).unwrap();
        for name in PROGRAMS {
            fs::copy(std::env::current_exe().unwrap(), folder.join(name)).unwrap();
        }
        let mut running = std::process::Command::new(folder.join(PROGRAMS[0]))
            .args(["--ignored", "--exact", "update::tests::sleeps"])
            .stdout(std::process::Stdio::null())
            .spawn()
            .unwrap();
        exchange(&folder, &room).unwrap();
        assert!(running.try_wait().unwrap().is_none(), "the old program must go on");
        for name in PROGRAMS {
            assert_eq!(fs::read(folder.join(name)).unwrap(), unzip(ZIP, &format!("amoled-live/{name}")).unwrap());
            assert!(room.join("old").join(name).is_file());
        }
        running.kill().unwrap();
        running.wait().unwrap();
        fs::remove_dir_all(folder).unwrap();
    }

    #[cfg(not(target_os = "macos"))]
    #[test]
    #[ignore = "a program to replace while it runs"]
    fn sleeps() {
        std::thread::sleep(std::time::Duration::from_secs(20));
    }
}
