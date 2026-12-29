//! Building the public index (CI) and reading it back (clients).
use crate::{config, format, format::{Files, Overrides, Wallpaper}, gpu, pack};
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, fs, path::{Path, PathBuf}, process::Command};

const HOME: &str = "https://ege-bulut.github.io/amoled-live";
const MAX_INDEX: u64 = 32 << 20;

#[derive(Clone, Serialize, Deserialize)]
pub struct Index {
    pub version: u32,
    /// Seconds since 1970. Clients refuse an index older than the last one they saw.
    pub issued: u64,
    pub wallpapers: Vec<Entry>,
}

#[derive(Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Entry {
    // Kept as plain JSON: serde cannot flatten a struct that denies unknown fields.
    pub manifest: serde_json::Value,
    pub sha256: String,
    pub fingerprint: String,
    pub bytes: usize,
    /// Share of pixels that are fully off in the poster frame, 0 to 1.
    pub off: f32,
    pub created: u64,
    pub updated: u64,
    /// Likes per window, filled in from the repository's reactions.
    #[serde(default)]
    pub likes: Likes,
    /// The issue whose thumbs-up reactions are the likes.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub issue: Option<u64>,
}

#[derive(Clone, Default, Serialize, Deserialize)]
pub struct Likes {
    pub day: u32,
    pub week: u32,
    pub month: u32,
    pub year: u32,
    pub all: u32,
    #[serde(default, skip_serializing)]
    pub issue: Option<u64>,
}

impl Entry {
    pub fn text(&self, field: &str) -> &str {
        self.manifest[field].as_str().unwrap_or("")
    }
}

fn now() -> u64 {
    std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).map_or(0, |d| d.as_secs())
}

/// First and last commit that touched a folder. Uncommitted work counts as new.
fn dates(dir: &Path) -> (u64, u64) {
    let out = Command::new("git").arg("-C").arg(dir).args(["log", "--format=%ct", "--", "."]).output();
    let text = out.map(|o| String::from_utf8_lossy(&o.stdout).into_owned()).unwrap_or_default();
    let times: Vec<u64> = text.lines().filter_map(|l| l.parse().ok()).collect();
    (times.last().copied().unwrap_or_else(now), times.first().copied().unwrap_or_else(now))
}

pub fn poster(screen: &gpu::Offscreen, w: &Wallpaper) -> Result<(Vec<u8>, f32), String> {
    let mut scene = gpu::Scene::new(&screen.gpu, w, None, &Overrides::new(), gpu::Offscreen::FORMAT)?;
    let dt = 1.0 / w.manifest.fps as f32;
    let mut input = gpu::Input { dt, day: 0.5, pointer: [9.0; 2], click_age: 1e6, ..Default::default() };
    if scene.has_memory() {
        for step in 0..(w.manifest.poster / dt) as u32 {
            input.time = step as f32 * dt;
            screen.draw(&mut scene, &input, false);
            if step % 64 == 63 {
                screen.wait();
            }
        }
    }
    input.time = w.manifest.poster;
    screen.draw(&mut scene, &input, true);
    let image = screen.read()?;
    let off = image.pixels().filter(|p| p.0[..3] == [0, 0, 0]).count() as f32 / image.pixels().len() as f32;
    let mut jpeg = Vec::new();
    image::codecs::jpeg::JpegEncoder::new_with_quality(&mut jpeg, 84)
        .encode_image(&image::DynamicImage::ImageRgba8(image).to_rgb8())
        .map_err(|e| e.to_string())?;
    Ok((jpeg, off))
}

pub fn build(source: &Path, out: &Path, likes: Option<&Path>, key: Option<String>) -> Result<(), String> {
    let mut all: BTreeMap<String, (Files, Option<String>)> = BTreeMap::new();
    let entries = fs::read_dir(source).map_err(|e| format!("{}: {e}", source.display()))?;
    for dir in entries.flatten().map(|e| e.path()).filter(|p| p.is_dir()) {
        let name = dir.file_name().unwrap().to_string_lossy().into_owned();
        let files = format::read_folder(&dir)?;
        let w = Wallpaper::from_files(&files).map_err(|e| format!("{name}: {e}"))?;
        if w.manifest.id != name {
            return Err(format!("{name}: the folder and the id '{}' must match", w.manifest.id));
        }
        all.insert(name, (files, w.manifest.remix_of));
    }
    let prints = pack::lineage(&all)?;
    let likes: BTreeMap<String, Likes> = match likes {
        Some(path) => serde_json::from_slice(&fs::read(path).map_err(|e| e.to_string())?).map_err(|e| e.to_string())?,
        None => BTreeMap::new(),
    };
    for folder in ["p", "t"] {
        fs::create_dir_all(out.join(folder)).map_err(|e| e.to_string())?;
    }
    let screen = gpu::Offscreen::new((960, 540))?;
    let mut wallpapers = Vec::new();
    for (id, (files, _)) in &all {
        let w = Wallpaper::from_files(files)?;
        let package = pack::pack(files).map_err(|e| format!("{id}: {e}"))?;
        let (jpeg, off) = poster(&screen, &w).map_err(|e| format!("{id}: {e}"))?;
        fs::write(out.join(format!("p/{id}.amoled")), &package).map_err(|e| e.to_string())?;
        fs::write(out.join(format!("t/{id}.jpg")), jpeg).map_err(|e| e.to_string())?;
        let (created, updated) = dates(&source.join(id));
        wallpapers.push(Entry {
            manifest: serde_json::to_value(&w.manifest).unwrap(),
            sha256: pack::sha256(&package),
            fingerprint: prints[id].clone(),
            bytes: package.len(),
            off: (off * 1000.0).round() / 1000.0,
            created,
            updated,
            issue: likes.get(id).and_then(|l| l.issue),
            likes: likes.get(id).cloned().unwrap_or_default(),
        });
    }
    let index = serde_json::to_vec(&Index { version: 1, issued: now(), wallpapers }).unwrap();
    let signature = out.join("index.sig");
    match key {
        Some(key) => fs::write(signature, pack::sign(&key, &index)?).map_err(|e| e.to_string())?,
        // An old signature next to a new index would only look like an attack.
        None if signature.exists() => fs::remove_file(signature).map_err(|e| e.to_string())?,
        None => eprintln!("no signing key: clients will refuse this index"),
    }
    fs::write(out.join("index.json"), &index).map_err(|e| e.to_string())?;
    println!("{} wallpapers, index {} KB", all.len(), index.len() / 1024);
    Ok(())
}

fn source() -> String {
    std::env::var("AMOLED_GALLERY").ok().or(config::load().gallery).unwrap_or(HOME.into())
}

/// The system's own TLS: smaller, and it follows the system's certificates.
pub fn http(seconds: u64) -> ureq::Agent {
    use ureq::tls::{RootCerts, TlsConfig, TlsProvider};
    let tls = TlsConfig::builder().provider(TlsProvider::NativeTls).root_certs(RootCerts::PlatformVerifier).build();
    ureq::Agent::config_builder()
        .tls_config(tls)
        .https_only(!source().starts_with("http://127.0.0.1"))
        .timeout_global(Some(std::time::Duration::from_secs(seconds)))
        .http_status_as_error(false)
        .build()
        .into()
}

pub fn fetch(path: &str, limit: u64) -> Result<Vec<u8>, String> {
    let base = source();
    let fail = |e: String| format!("{base}/{path}: {e}");
    if !base.starts_with("https://") && !base.starts_with("http://127.0.0.1") {
        return fs::read(Path::new(&base).join(path)).map_err(|e| fail(e.to_string()));
    }
    let mut response = http(60).get(format!("{base}/{path}")).call().map_err(|e| fail(e.to_string()))?;
    if !response.status().is_success() {
        return Err(fail(format!("the server answered {}", response.status().as_u16())));
    }
    response.body_mut().with_config().limit(limit).read_to_vec().map_err(|e| fail(e.to_string()))
}

/// Download, verify and remember the index. Returns the raw bytes and signature too.
pub fn index() -> Result<(Index, Vec<u8>, String), String> {
    // Two files, so a cache in between may hold an old one next to a new one. Then ask past it.
    let get = |past: &str| {
        let bytes = fetch(&format!("index.json{past}"), MAX_INDEX)?;
        let signature = String::from_utf8(fetch(&format!("index.sig{past}"), 1024)?).map_err(|_| "index.sig is not text")?;
        pack::verify(&bytes, &signature).map(|_| (bytes, signature))
    };
    let (bytes, signature) = match get("") {
        Err(_) if source().starts_with("https:") => get(&format!("?{}", now()))?,
        other => other?,
    };
    let index: Index = serde_json::from_slice(&bytes).map_err(|e| format!("index.json: {e}"))?;
    let seen_path = config::dir().join("index-issued");
    let seen = fs::read_to_string(&seen_path).ok().and_then(|s| s.trim().parse().ok()).unwrap_or(0);
    if index.issued < seen {
        return Err("the gallery sent an index older than one already seen, refusing it".into());
    }
    let _ = fs::create_dir_all(config::dir());
    let _ = fs::write(seen_path, index.issued.to_string());
    Ok((index, bytes, signature))
}

/// In an installed folder: the package it came from, to notice updates.
pub const ORIGIN: &str = "package.sha256";

/// Download a wallpaper into the local library and return its folder.
pub fn install(id: &str) -> Result<PathBuf, String> {
    if !format::is_slug(id) {
        return Err(format!("'{id}' is not a wallpaper id"));
    }
    let (index, ..) = index()?;
    let entry = index.wallpapers.iter().find(|w| w.text("id") == id);
    let entry = entry.ok_or(format!("no wallpaper called '{id}'"))?;
    let package = fetch(&format!("p/{id}.amoled"), pack::MAX_PACKED as u64)?;
    if pack::sha256(&package) != entry.sha256 {
        return Err("the package does not match the signed index, refusing it".into());
    }
    let files = pack::unpack(&package)?;
    let w = Wallpaper::from_files(&files)?;
    w.compile(w.main_pass(w.manifest.rows))?;
    if w.manifest.id != id {
        return Err("the package carries a different id".into());
    }
    let dir = config::library().join(id);
    pack::write_folder(&files, &dir)?;
    fs::write(dir.join(ORIGIN), &entry.sha256).map_err(|e| e.to_string())?;
    Ok(dir)
}
