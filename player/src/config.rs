//! What the player shows. The CLI and the app write this file, the running
//! player notices the change: no sockets and no daemon protocol.
use crate::format::Overrides;
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, fs, path::PathBuf};

/// Slider positions the user left a wallpaper at.
#[derive(Clone, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Saved {
    pub params: Overrides,
    pub rows: Option<u32>,
}

#[derive(Clone, Debug, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Config {
    pub wallpaper: Option<PathBuf>,
    pub params: Overrides,
    /// ASCII canvas size chosen by the user. None keeps the author's choice.
    pub rows: Option<u32>,
    /// Upper limit. The wallpaper's own fps still applies when lower.
    pub max_fps: Option<u32>,
    pub paused: bool,
    /// False tells a running player to quit.
    pub enabled: bool,
    pub favorites: Vec<String>,
    pub saved: BTreeMap<String, Saved>,
    /// Another gallery: an https address or a local folder.
    pub gallery: Option<String>,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            wallpaper: None,
            params: Overrides::new(),
            rows: None,
            max_fps: None,
            paused: false,
            enabled: true,
            favorites: Vec::new(),
            saved: BTreeMap::new(),
            gallery: None,
        }
    }
}

pub fn dir() -> PathBuf {
    let env = |name| std::env::var_os(name).map(PathBuf::from);
    let base = if let Some(custom) = env("AMOLED_HOME") {
        return custom;
    } else if cfg!(target_os = "macos") {
        env("HOME").map(|h| h.join("Library/Application Support"))
    } else if cfg!(windows) {
        env("APPDATA")
    } else {
        env("XDG_CONFIG_HOME").or_else(|| env("HOME").map(|h| h.join(".config")))
    };
    base.unwrap_or_else(std::env::temp_dir).join("amoled-live")
}

pub fn library() -> PathBuf {
    dir().join("library")
}

/// Held by the player while it runs, so there is never more than one.
pub fn lock() -> Option<fs::File> {
    fs::create_dir_all(dir()).ok()?;
    let file = fs::File::create(dir().join("player.lock")).ok()?;
    file.try_lock().is_ok().then_some(file)
}

pub fn path() -> PathBuf {
    dir().join("config.json")
}

pub fn load() -> Config {
    fs::read_to_string(path()).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
}

pub fn save(config: &Config) -> Result<(), String> {
    let write = || {
        fs::create_dir_all(dir())?;
        // Rename, so the player never reads half a file.
        let temporary = dir().join("config.json.new");
        fs::write(&temporary, serde_json::to_string_pretty(config)?)?;
        fs::rename(temporary, path())
    };
    write().map_err(|e: std::io::Error| format!("{}: {e}", path().display()))
}
