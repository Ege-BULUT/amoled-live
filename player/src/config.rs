//! What the player shows. The CLI and the app write this file, the running
//! player notices the change: no sockets and no daemon protocol.
use crate::format::Overrides;
use serde::{Deserialize, Serialize};
use std::{collections::BTreeMap, fs, path::{Path, PathBuf}, sync::OnceLock, time::SystemTime};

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
    /// Spread one wallpaper over all screens that have none of their own.
    pub span: bool,
    /// Screens with a wallpaper of their own, by name. Its sliders are in `saved`.
    pub screens: BTreeMap<String, PathBuf>,
    pub favorites: Vec<String>,
    pub saved: BTreeMap<String, Saved>,
    /// Another gallery: an https address or a local folder.
    pub gallery: Option<String>,
    /// Look for a newer program at every start and install it.
    pub auto_update: bool,
    /// The first window has been answered. Nothing updates itself before that.
    pub welcomed: bool,
}

impl Config {
    /// Is there anything to show?
    pub fn has_any(&self) -> bool {
        self.wallpaper.is_some() || self.screens.keys().any(|name| name != crate::lockscreen::NAME)
    }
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
            span: false,
            screens: BTreeMap::new(),
            favorites: Vec::new(),
            saved: BTreeMap::new(),
            gallery: None,
            auto_update: true,
            welcomed: false,
        }
    }
}

#[cfg(windows)]
pub const NO_CONSOLE: u32 = 0x0800_0000; // CREATE_NO_WINDOW

/// This program's file, as it was at the start: an update moves the running one aside.
pub fn own() -> &'static Path {
    static OWN: OnceLock<PathBuf> = OnceLock::new();
    OWN.get_or_init(|| std::env::current_exe().unwrap_or_default())
}

pub fn modified(path: &Path) -> Option<SystemTime> {
    fs::metadata(path).and_then(|m| m.modified()).ok()
}

/// A file or folder next to the program. A Mac app has no place there.
pub fn beside(name: &str) -> Option<PathBuf> {
    Some(own().parent().filter(|_| !cfg!(target_os = "macos"))?.join(name))
}

/// The program to start in the background. Windows has a second copy that opens no
/// console. A Mac app has a helper inside: as the app itself, the player would take the
/// place of the window in the Dock and in Spotlight.
pub fn program() -> PathBuf {
    let own = own();
    let quiet = if cfg!(target_os = "macos") {
        own.parent().map(|p| p.join("../Helpers/amoled-player.app/Contents/MacOS/amoled")).and_then(|p| p.canonicalize().ok())
    } else {
        beside("amoled-live.exe")
    };
    quiet.filter(|p| p.is_file()).unwrap_or(own.into())
}

/// Tells an open app window to "show" itself or to "quit".
pub fn signal(what: &str) -> Result<(), String> {
    fs::write(dir().join("app.signal"), what).map_err(|e| e.to_string())
}

pub fn take_signal() -> Option<String> {
    let file = dir().join("app.signal");
    let what = fs::read_to_string(&file).ok().filter(|s| !s.is_empty())?;
    fs::remove_file(file).ok()?;
    Some(what)
}

pub fn dir() -> PathBuf {
    let env = |name| std::env::var_os(name).map(PathBuf::from);
    let base = if let Some(custom) = env("AMOLED_HOME") {
        return custom;
    } else if let Some(portable) = beside("data").filter(|d| d.is_dir()) {
        return portable; // the portable download brings this folder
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

/// Held by the "player" and by the "app" while they run, so there is never more than one.
pub fn lock(name: &str) -> Option<fs::File> {
    fs::create_dir_all(dir()).ok()?;
    let file = fs::File::create(dir().join(format!("{name}.lock"))).ok()?;
    file.try_lock().is_ok().then_some(file)
}

/// The same, but while another copy is on its way out it waits, five seconds at most.
pub fn wait_lock(name: &str, patient: bool) -> Option<fs::File> {
    (0..if patient { 50 } else { 1 }).find_map(|i| {
        std::thread::sleep(std::time::Duration::from_millis(100 * i.min(1)));
        lock(name)
    })
}

pub fn path() -> PathBuf {
    dir().join("config.json")
}

pub fn read() -> Result<Config, String> {
    match fs::read_to_string(path()) {
        Err(e) if e.kind() == std::io::ErrorKind::NotFound => Ok(Config::default()),
        Err(e) => Err(format!("{}: {e}", path().display())),
        Ok(text) => serde_json::from_str(&text).map_err(|e| format!("{}: {e}", path().display())),
    }
}

pub fn load() -> Config {
    read().unwrap_or_default()
}

/// Change the settings. The app, the player and the command line may all do this at once.
pub fn edit(change: impl FnOnce(&mut Config)) -> Result<(), String> {
    fs::create_dir_all(dir()).map_err(|e| e.to_string())?;
    let turn = fs::File::create(dir().join("config.lock")).map_err(|e| e.to_string())?;
    turn.lock().map_err(|e| e.to_string())?;
    let mut config = read().unwrap_or_else(|e| {
        // Start over, but never throw away favourites and sliders because of a typo.
        let kept = dir().join("config.json.broken");
        eprintln!("{e}\nStarting with new settings. The old file is kept as {}", kept.display());
        let _ = fs::rename(path(), kept);
        Config::default()
    });
    change(&mut config);
    save(&config)
}

fn save(config: &Config) -> Result<(), String> {
    let write = || {
        fs::create_dir_all(dir())?;
        // Rename, so the player never reads half a file.
        let temporary = dir().join("config.json.new");
        fs::write(&temporary, serde_json::to_string_pretty(config)?)?;
        fs::rename(temporary, path())
    };
    write().map_err(|e: std::io::Error| format!("{}: {e}", path().display()))
}
