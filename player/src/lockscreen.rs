//! The lock screen. No system lets a program draw on it, but a screen saver may: a Mac runs
//! it behind the password field, Windows runs it until someone is back and then asks for the
//! password. Linux has no common way, so there it is not offered.
use crate::config::{self, Config};
use std::path::PathBuf;

/// `Config::screens` keeps the lock screen's own wallpaper under this name.
pub const NAME: &str = "lock";
pub const CAN: bool = cfg!(any(target_os = "macos", windows));

/// Its own wallpaper, or else the one on the desktop.
pub fn chosen(c: &Config) -> Option<PathBuf> {
    c.screens.get(NAME).or(c.wallpaper.as_ref()).or(c.screens.values().next()).filter(|d| d.is_dir()).cloned()
}

#[cfg(target_os = "macos")]
pub use mac::*;
#[cfg(windows)]
pub use windows::*;
#[cfg(not(any(target_os = "macos", windows)))]
pub use none::*;

#[cfg(target_os = "macos")]
mod mac {
    use super::*;
    use crate::{format, pack, player};
    use plist::Value;
    use std::{fs, path::Path, process::Command};

    fn home(path: &str) -> PathBuf {
        PathBuf::from(std::env::var_os("HOME").unwrap_or_default()).join("Library").join(path)
    }
    fn installed() -> PathBuf {
        home("Screen Savers/amoled-live.saver")
    }
    /// Where macOS remembers the desktop picture and the screen saver.
    fn choice() -> PathBuf {
        home("Application Support/com.apple.wallpaper/Store/Index.plist")
    }
    /// What the screen saver reads, always here: it cannot know about AMOLED_HOME.
    fn folder() -> PathBuf {
        home("Application Support/amoled-live/saver")
    }

    pub fn is_on() -> bool {
        installed().is_dir()
    }

    fn tool(program: &str, args: &[&Path]) -> Result<(), String> {
        let out = Command::new(program).args(args).output().map_err(|e| e.to_string())?;
        out.status.success().then_some(()).ok_or_else(|| format!("{program}: {}", String::from_utf8_lossy(&out.stderr).trim()))
    }

    /// Copies the screen saver out of the app, unless this version is there already.
    fn copy() -> Result<(), String> {
        let app = config::own().ancestors().filter(|p| p.extension().is_some_and(|e| e == "app")).last();
        let source = app.ok_or("the lock screen needs the app, not only the program")?.join("Contents/Resources/amoled-live.saver");
        let mark = |bundle: &Path| fs::read(bundle.join("Contents/_CodeSignature/CodeResources")).ok();
        if mark(&source).is_some() && mark(&source) == mark(&installed()) {
            return Ok(());
        }
        let _ = fs::remove_dir_all(installed());
        tool("/usr/bin/ditto", &[&source, &installed()])
    }

    pub fn set(on: bool) -> Result<(), String> {
        let backup = folder().join("before.plist");
        if on {
            fs::create_dir_all(folder()).map_err(|e| e.to_string())?;
            if !is_on() {
                fs::copy(choice(), &backup).map_err(|e| format!("cannot back up the present choice: {e}"))?;
            }
            copy()?;
            refresh()?;
            // macOS lets only the person choose a screen saver.
            return tool("/usr/bin/open", &[Path::new("x-apple.systempreferences:com.apple.ScreenSaver-Settings.extension")]);
        }
        if backup.is_file() {
            give_back(&backup).map_err(|e| format!("cannot bring the old choice back: {e}"))?;
            fs::remove_file(&backup).map_err(|e| e.to_string())?;
        }
        if is_on() {
            fs::remove_dir_all(installed()).map_err(|e| e.to_string())?;
        }
        Ok(())
    }

    fn give_back(backup: &Path) -> Result<(), Box<dyn std::error::Error>> {
        let (before, mut now) = (Value::from_file(backup)?, Value::from_file(choice())?);
        if !ours(&now) {
            return Ok(()); // never chosen, or the person has chosen another one since
        }
        let part = |name| before.as_dictionary().and_then(|d| d.get(name));
        without_ours(&mut now, Some(&before), part("AllSpacesAndDisplays").or(part("SystemDefault")));
        let new = choice().with_extension("new");
        if now == before {
            fs::copy(backup, &new)?;
        } else {
            now.to_file_binary(&new)?;
        }
        fs::rename(new, choice())?;
        // It reads the file only when it starts, and macOS starts it again at once.
        Ok(tool("/usr/bin/killall", &[Path::new("WallpaperAgent")])?)
    }

    fn ours(v: &Value) -> bool {
        const NAME: &[u8] = b"amoled-live.saver";
        match v {
            Value::Dictionary(d) => d.values().any(ours),
            Value::Array(a) => a.iter().any(ours),
            Value::Data(d) => d.windows(NAME.len()).any(|w| w == NAME),
            _ => false,
        }
    }

    /// Puts what was there `before` in the place of our screen saver. A desktop picture that the
    /// person chose since then stays. `main` helps for a screen that was not there before.
    fn without_ours(now: &mut Value, before: Option<&Value>, main: Option<&Value>) {
        // Linked: one choice for the desktop and the screen saver.
        fn part<'a>(entry: Option<&'a Value>, name: &str) -> Option<&'a Value> {
            let entry = entry?.as_dictionary()?;
            entry.get(name).or(entry.get("Linked"))
        }
        let picture = |entry| part(entry, "Desktop").and_then(|d| d.as_dictionary()?.get("Content"));
        if part(Some(now), "Idle").is_some_and(ours) {
            if let Some(old) = before.filter(|_| picture(before) == picture(Some(now))) {
                *now = old.clone();
            } else if let Some(idle) = part(before, "Idle").or(part(main, "Idle")).or(part(Some(now), "Desktop")).cloned() {
                now.as_dictionary_mut().unwrap().insert("Idle".into(), idle);
            }
        } else if let Some(entries) = now.as_dictionary_mut() {
            for (key, entry) in entries.iter_mut() {
                without_ours(entry, before.and_then(|b| b.as_dictionary()?.get(key)), main);
            }
        }
    }

    #[test]
    fn only_our_choice_is_taken_back() {
        let dict = |parts: &[(&str, Value)]| Value::Dictionary(parts.iter().map(|(k, v)| (k.to_string(), v.clone())).collect());
        let choice = |what: &str| dict(&[("Content", Value::Data(what.into())), ("LastUse", (what.len() as u64).into())]);
        let single = |d: &str, i: &str| dict(&[("Type", "individual".into()), ("Desktop", choice(d)), ("Idle", choice(i))]);
        let linked = dict(&[("Type", "linked".into()), ("Linked", choice("black"))]);
        let saver = "file:///Library/Screen%20Savers/amoled-live.saver";
        let off = |now: Value, before: &Value| {
            let mut all = dict(&[("All", now)]);
            without_ours(&mut all, Some(&dict(&[("All", before.clone())])), Some(before));
            all.as_dictionary().unwrap()["All"].clone()
        };
        assert!(off(single("black", saver), &linked) == linked);
        assert!(off(single("black", saver), &single("black", "clock")) == single("black", "clock"));
        assert!(off(single("beach", saver), &linked) == single("beach", "black"), "the new desktop picture stays");
        assert!(off(single("beach", "flowers"), &linked) == single("beach", "flowers"), "another screen saver stays");
    }

    /// Gives the screen saver the wallpaper of the moment. Cheap when nothing changed.
    pub fn refresh() -> Result<(), String> {
        if !is_on() {
            return Ok(());
        }
        copy()?;
        let c = config::load();
        let Some(dir) = chosen(&c) else { return Ok(()) };
        let id = dir.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
        let saved = c.saved.get(&id).cloned().unwrap_or_default();
        let settings = serde_json::json!({"params": saved.params, "rows": saved.rows});
        write("settings.json", settings.to_string().as_bytes())?;
        let source = format!("{} {:?}", dir.display(), player::newest(&dir));
        let mark = folder().join("source");
        if fs::read_to_string(&mark).is_ok_and(|s| s == source) {
            return Ok(());
        }
        write("wallpaper.amoled", &pack::pack(&format::read_folder(&dir)?)?)?;
        write("source", source.as_bytes())
    }

    /// The screen saver may read at any moment, so it never finds half a file.
    fn write(name: &str, bytes: &[u8]) -> Result<(), String> {
        let new = folder().join("new");
        fs::write(&new, bytes).and_then(|_| fs::rename(&new, folder().join(name))).map_err(|e| format!("{name}: {e}"))
    }
}

#[cfg(windows)]
mod windows {
    use super::*;
    use std::{collections::BTreeMap, fs, os::windows::process::CommandExt, process::Command};
    use windows_sys::Win32::UI::WindowsAndMessaging::{SPI_SETSCREENSAVEACTIVE, SPI_SETSCREENSAVESECURE, SPI_SETSCREENSAVETIMEOUT, SPIF_SENDCHANGE, SystemParametersInfoW};

    const KEY: &str = r"HKCU\Control Panel\Desktop";

    fn reg(args: &[&str]) -> Option<String> {
        let out = Command::new("reg").args(args).creation_flags(config::NO_CONSOLE).output().ok()?;
        out.status.success().then(|| String::from_utf8_lossy(&out.stdout).into_owned())
    }
    fn get(name: &str) -> Option<String> {
        // "    SCRNSAVE.EXE    REG_SZ    C:\...\some file.scr"
        reg(&["query", KEY, "/v", name])?.lines().find_map(|l| l.split_once("REG_SZ").map(|(_, v)| v.trim().to_string()))
    }
    fn put(name: &str, value: Option<&str>) -> Result<(), String> {
        match value {
            Some(v) => reg(&["add", KEY, "/v", name, "/t", "REG_SZ", "/d", v, "/f"]).map(drop).ok_or("Windows refused the change".into()),
            None => Ok(_ = reg(&["delete", KEY, "/v", name, "/f"])),
        }
    }
    /// A screen saver is a program with another ending.
    fn file() -> PathBuf {
        config::dir().join("amoled-live.scr")
    }

    pub fn is_on() -> bool {
        get("SCRNSAVE.EXE").is_some_and(|v| v.eq_ignore_ascii_case(&file().to_string_lossy()))
    }

    pub fn set(on: bool) -> Result<(), String> {
        let backup = config::dir().join("saver-before.json");
        if on {
            if !is_on() {
                let names = ["SCRNSAVE.EXE", "ScreenSaveActive", "ScreenSaverIsSecure", "ScreenSaveTimeOut"];
                let before: BTreeMap<_, _> = names.map(|n| (n, get(n))).into();
                fs::write(&backup, serde_json::to_string(&before).unwrap()).map_err(|e| e.to_string())?;
            }
            fs::copy(config::program(), file()).map_err(|e| e.to_string())?;
            put("SCRNSAVE.EXE", Some(&file().to_string_lossy()))?;
            put("ScreenSaveActive", Some("1"))?;
            put("ScreenSaverIsSecure", Some("1"))?;
            if get("ScreenSaveTimeOut").and_then(|t| t.parse::<u32>().ok()).unwrap_or(0) < 60 {
                put("ScreenSaveTimeOut", Some("300"))?;
            }
        } else if let Ok(text) = fs::read_to_string(&backup) {
            let before: BTreeMap<String, Option<String>> = serde_json::from_str(&text).map_err(|e| e.to_string())?;
            before.iter().try_for_each(|(name, value)| put(name, value.as_deref()))?;
            let _ = fs::remove_file(backup);
        }
        // Windows reads these when someone signs in. This tells the running session too.
        for (what, name) in [
            (SPI_SETSCREENSAVETIMEOUT, "ScreenSaveTimeOut"),
            (SPI_SETSCREENSAVESECURE, "ScreenSaverIsSecure"),
            (SPI_SETSCREENSAVEACTIVE, "ScreenSaveActive"),
        ] {
            if let Some(value) = get(name).and_then(|v| v.parse().ok()) {
                unsafe { SystemParametersInfoW(what, value, std::ptr::null_mut(), SPIF_SENDCHANGE) };
            }
        }
        Ok(())
    }

    /// The screen saver reads the settings itself. Only its program has to follow an update.
    pub fn refresh() -> Result<(), String> {
        if is_on() && config::modified(&config::program()) > config::modified(&file()) {
            fs::copy(config::program(), file()).map_err(|e| e.to_string())?;
        }
        Ok(())
    }
}

#[cfg(not(any(target_os = "macos", windows)))]
mod none {
    pub fn is_on() -> bool {
        false
    }
    pub fn set(_: bool) -> Result<(), String> {
        Err("this system has no lock screen that a program may change".into())
    }
    pub fn refresh() -> Result<(), String> {
        Ok(())
    }
}
