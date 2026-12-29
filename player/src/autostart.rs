//! Start the player at login, the way each system expects it.
#[cfg(unix)]
use std::path::PathBuf;

#[cfg(unix)]
fn file() -> Option<PathBuf> {
    let home = PathBuf::from(std::env::var_os("HOME")?);
    Some(if cfg!(target_os = "macos") {
        home.join("Library/LaunchAgents/com.egebulut.amoledlive.plist")
    } else {
        home.join(".config/autostart/amoled-live.desktop")
    })
}

#[cfg(unix)]
pub fn is_on() -> bool {
    file().is_some_and(|f| f.exists())
}

#[cfg(unix)]
pub fn set(on: bool) -> Result<(), String> {
    let file = file().ok_or("HOME is not set")?;
    if !on {
        return match std::fs::remove_file(&file) {
            Err(e) if e.kind() != std::io::ErrorKind::NotFound => Err(e.to_string()),
            _ => Ok(()),
        };
    }
    let program = crate::config::program()?;
    let program = program.to_str().ok_or("the program path is not UTF-8")?;
    let text = if cfg!(target_os = "macos") {
        let program = program.replace('&', "&amp;").replace('<', "&lt;");
        format!(
            r#"<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>com.egebulut.amoledlive</string>
<key>ProgramArguments</key><array><string>{program}</string><string>run</string></array>
<key>RunAtLoad</key><true/>
</dict></plist>
"#
        )
    } else {
        let program = program.replace('\\', "\\\\").replace('"', "\\\"");
        format!("[Desktop Entry]\nType=Application\nName=amoled-live\nExec=\"{program}\" run\nX-GNOME-Autostart-enabled=true\n")
    };
    std::fs::create_dir_all(file.parent().unwrap())
        .and_then(|_| std::fs::write(&file, text))
        .map_err(|e| format!("{}: {e}", file.display()))
}

#[cfg(windows)]
const KEY: [&str; 4] = [r"HKCU\Software\Microsoft\Windows\CurrentVersion\Run", "/v", "amoled-live", "/f"];

#[cfg(windows)]
fn reg(args: &[&str]) -> bool {
    use std::os::windows::process::CommandExt;
    std::process::Command::new("reg").args(args).creation_flags(crate::config::NO_CONSOLE).output().is_ok_and(|o| o.status.success())
}
#[cfg(windows)]
pub fn is_on() -> bool {
    reg(&["query", KEY[0], KEY[1], KEY[2]])
}
#[cfg(windows)]
pub fn set(on: bool) -> Result<(), String> {
    let run = format!("\"{}\" run", crate::config::program()?.display());
    let done = if on {
        reg(&["add", KEY[0], KEY[1], KEY[2], "/d", &run, KEY[3]])
    } else {
        !is_on() || reg(&["delete", KEY[0], KEY[1], KEY[2], KEY[3]])
    };
    done.then_some(()).ok_or("Windows refused the change".into())
}
