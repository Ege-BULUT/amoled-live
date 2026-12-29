//! The icon in the menu bar or system tray. It belongs to the player, so it stays
//! for as long as a wallpaper does, also when the app window is closed.
use crate::config;
use std::{process::{Command, Stdio}, sync::{Arc, mpsc::Receiver}};
use tray_icon::{
    Icon, TrayIcon, TrayIconBuilder,
    menu::{Menu, MenuEvent, MenuItem, PredefinedMenuItem},
};

pub struct Tray {
    _icon: TrayIcon,
    pause: MenuItem,
    clicks: Receiver<String>,
    words: [&'static str; 4],
}

impl Tray {
    /// `wake` is called after every click, from any thread.
    pub fn new(wake: impl Fn() + Send + Sync + 'static) -> Result<Self, String> {
        let turkish = sys_locale::get_locale().is_some_and(|l| l.starts_with("tr"));
        let words = if turkish { ["Uygulamayı aç", "Duraklat", "Devam et", "Çıkış"] } else { ["Open app", "Pause", "Resume", "Exit"] };
        let item = |id: &str, text: &str| MenuItem::with_id(id, text, true, None);
        let pause = item("pause", words[1]);
        let line = PredefinedMenuItem::separator;
        let menu = Menu::with_items(&[&item("open", words[0]), &line(), &pause, &line(), &item("exit", words[3])])
            .map_err(|e| e.to_string())?;
        let mac = cfg!(target_os = "macos");
        let picture: &[u8] = if mac { include_bytes!("../runtime/tray.png") } else { include_bytes!("../runtime/icon.png") };
        let picture = image::load_from_memory(picture).map_err(|e| e.to_string())?.into_rgba8();
        let (w, h) = picture.dimensions();
        let picture = Icon::from_rgba(picture.into_raw(), w, h).map_err(|e| e.to_string())?;
        let icon = TrayIconBuilder::new().with_menu(Box::new(menu)).with_tooltip("amoled-live");
        #[cfg(target_os = "macos")]
        let icon = icon.with_icon_templated(picture); // the menu bar colours it
        #[cfg(not(target_os = "macos"))]
        let icon = icon.with_icon(picture);
        let icon = icon.build().map_err(|e| e.to_string())?;
        let (send, clicks) = std::sync::mpsc::channel();
        MenuEvent::set_event_handler(Some(Arc::new(move |e: MenuEvent| {
            let _ = send.send(e.id().0.to_string());
            wake();
        })));
        Ok(Self { _icon: icon, pause, clicks, words })
    }

    pub fn set_paused(&self, paused: bool) {
        self.pause.set_text(self.words[1 + paused as usize]);
    }

    /// Does what was clicked. True when the player has to quit.
    pub fn handle(&self) -> bool {
        while let Ok(id) = self.clicks.try_recv() {
            let done = match id.as_str() {
                "open" => open_app(false),
                "pause" => config::edit(|c| c.paused = !c.paused),
                _ => {
                    // The window goes too. `enabled` stays as it is: the wallpaper is
                    // back when the app is opened again.
                    let _ = config::signal("quit");
                    return true;
                }
            };
            if let Err(e) = done {
                eprintln!("{e}");
            }
        }
        false
    }
}

pub fn open_app(again: bool) -> Result<(), String> {
    // The outermost .app: this process runs from the helper inside it.
    let bundle = config::own().ancestors().filter(|p| p.extension().is_some_and(|e| e == "app")).last();
    let mut command = match bundle {
        Some(bundle) if cfg!(target_os = "macos") => {
            let mut open = Command::new("/usr/bin/open");
            // `open` starts the app with a clean environment.
            if let Ok(home) = std::env::var("AMOLED_HOME") {
                open.arg("--env").arg(format!("AMOLED_HOME={home}"));
            }
            if again {
                open.arg("-n").arg(bundle).args(["--args", "app", "--again"]);
            } else {
                open.arg(bundle);
            }
            open
        }
        _ => {
            let mut app = Command::new(config::program());
            app.arg("app"); // a second copy only brings the first one forward
            app.args(again.then_some("--again"));
            app
        }
    };
    command.stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    #[cfg(unix)]
    std::os::unix::process::CommandExt::process_group(&mut command, 0);
    command.spawn().map(drop).map_err(|e| e.to_string())
}
