//! The app window: the gallery page in the system's own webview.
//!
//! There is no local web server. The page talks to `answer` through a private URL
//! scheme that only this window can reach.
use crate::{
    autostart,
    config::{self, Config, Saved},
    format::{self, Overrides, Wallpaper},
    gallery, gpu, lockscreen, pack, update::{self, Found},
    screens::{Place, places},
};
use base64::Engine;
use serde_json::{Value, json};
use std::{borrow::Cow, collections::BTreeMap, fs, path::PathBuf, process::{Command, Stdio}, sync::Mutex};
use winit::{
    application::ApplicationHandler,
    event::WindowEvent,
    event_loop::{ActiveEventLoop, EventLoop},
    window::{Window, WindowId},
};
use wry::{WebContext, WebView, WebViewBuilder, http::Response};

const SITE: &[(&str, &str, &[u8])] = &[
    ("index.html", "text/html; charset=utf-8", include_bytes!("../../site/index.html")),
    ("style.css", "text/css", include_bytes!("../../site/style.css")),
    ("app.js", "text/javascript", include_bytes!("../../site/app.js")),
    ("text.js", "text/javascript", include_bytes!("../../site/text.js")),
    ("engine.js", "text/javascript", include_bytes!("../../site/engine.js")),
    ("filter.js", "text/javascript", include_bytes!("../../site/filter.js")),
    ("semantic.js", "text/javascript", include_bytes!("../../site/semantic.js")),
    ("semantic.bin", "application/octet-stream", include_bytes!("../../site/semantic.bin")),
    ("font.png", "image/png", include_bytes!("../../site/font.png")),
    ("archivo.woff2", "font/woff2", include_bytes!("../../site/archivo.woff2")),
    ("archivo-ext.woff2", "font/woff2", include_bytes!("../../site/archivo-ext.woff2")),
];
const POLICY: &str = "default-src 'self'; img-src 'self' blob: data:; media-src blob:; style-src 'self' 'unsafe-inline'; object-src 'none'; base-uri 'none'";

const MAX_UPLOAD: usize = 64 << 20;

fn upload() -> std::sync::MutexGuard<'static, Option<Vec<u8>>> {
    static UPLOAD: Mutex<Option<Vec<u8>>> = Mutex::new(None);
    UPLOAD.lock().unwrap_or_else(|e| e.into_inner())
}

/// The monitors, as the window last saw them. Requests run on other threads.
fn screens() -> std::sync::MutexGuard<'static, Vec<Place>> {
    static SCREENS: Mutex<Vec<Place>> = Mutex::new(Vec::new());
    SCREENS.lock().unwrap_or_else(|e| e.into_inner())
}

struct App {
    window: Option<(WebView, Window)>,
    web: WebContext,
}

/// `again`: the window before this one is still closing, after an update.
pub fn run(again: bool) -> Result<(), String> {
    #[cfg(target_os = "linux")]
    {
        // The Linux webview is a GTK widget, and winit can host it on X11 only.
        // SAFETY: called before any other thread exists.
        unsafe { std::env::set_var("GDK_BACKEND", "x11") };
        gtk::init().map_err(|e| e.to_string())?;
    }
    #[allow(unused_mut)]
    let mut builder = EventLoop::<String>::with_user_event();
    #[cfg(target_os = "linux")]
    winit::platform::x11::EventLoopBuilderExtX11::with_x11(&mut builder);
    let Some(_lock) = config::wait_lock("app", again) else {
        return config::signal("show"); // already open: bring that window forward
    };
    let _ = config::take_signal();
    let c = config::load();
    if c.enabled && c.has_any() {
        start_player()?; // comes back after Exit in the tray menu
    }
    if autostart::is_on() && std::env::var_os("AMOLED_HOME").is_none() {
        autostart::set(true)?; // the app may have moved since
    }
    let events = builder.build().map_err(|e| e.to_string())?;
    let window = events.create_proxy();
    std::thread::spawn(move || {
        loop {
            std::thread::sleep(std::time::Duration::from_millis(300));
            if let Some(what) = config::take_signal() {
                let _ = window.send_event(what);
            }
        }
    });
    // Without a folder of its own, WebView2 keeps its files next to the program.
    let web = WebContext::new(Some(config::dir().join("web")));
    events.run_app(&mut App { window: None, web }).map_err(|e| e.to_string())
}

/// For the task bar on Windows and Linux. A Mac takes it from the app bundle.
fn icon() -> Option<winit::window::Icon> {
    let image = image::load_from_memory(include_bytes!("../runtime/icon.png")).ok()?.into_rgba8();
    let (width, height) = image.dimensions();
    winit::window::Icon::from_rgba(image.into_raw(), width, height).ok()
}

impl ApplicationHandler<String> for App {
    fn user_event(&mut self, events: &ActiveEventLoop, what: String) {
        if what == "quit" {
            events.exit();
        } else if let Some((_, window)) = &self.window {
            window.set_minimized(false);
            window.focus_window();
        }
    }

    fn resumed(&mut self, events: &ActiveEventLoop) {
        if self.window.is_some() {
            return;
        }
        *screens() = places(events);
        let attributes = Window::default_attributes()
            .with_title("amoled-live")
            .with_window_icon(icon())
            .with_inner_size(winit::dpi::LogicalSize::new(1440, 860))
            .with_min_inner_size(winit::dpi::LogicalSize::new(720, 480));
        let build = || {
            let window = events.create_window(attributes).map_err(|e| e.to_string())?;
            let ours = |url: &str| url.starts_with("amoled://localhost/") || url.starts_with("http://amoled.localhost/");
            let builder = WebViewBuilder::new_with_web_context(&mut self.web)
                .with_background_color((0, 0, 0, 255))
                .with_devtools(cfg!(debug_assertions))
                .with_navigation_handler(move |url| ours(&url))
                .with_asynchronous_custom_protocol("amoled".into(), |_, request, reply| {
                    std::thread::spawn(move || reply.respond(answer(request.uri().path(), request.uri().query())));
                })
                .with_new_window_req_handler(|url, _| {
                    // Only our own repository opens, and it opens in the real browser.
                    if url.starts_with("https://github.com/Ege-BULUT/amoled-live/") {
                        browse(&url);
                    }
                    wry::NewWindowResponse::Deny
                })
                .with_ipc_handler(|message| {
                    // Files are too long for a query string. The next `import` call picks this up.
                    let bytes = base64::prelude::BASE64_STANDARD.decode(message.body());
                    *upload() = bytes.ok().filter(|b| b.len() <= MAX_UPLOAD);
                })
                .with_url(if cfg!(windows) { "http://amoled.localhost/" } else { "amoled://localhost/" });
            #[cfg(target_os = "macos")]
            let view = mac::attach(builder, &window)?;
            #[cfg(not(target_os = "macos"))]
            let view = builder.build(&window).map_err(|e| e.to_string())?;
            Ok::<_, String>((view, window))
        };
        match build() {
            Ok(pair) => self.window = Some(pair),
            Err(e) => {
                eprintln!("{e}");
                events.exit();
            }
        }
    }

    fn window_event(&mut self, events: &ActiveEventLoop, _: WindowId, event: WindowEvent) {
        match event {
            WindowEvent::CloseRequested => events.exit(),
            WindowEvent::Focused(true) => *screens() = places(events),
            // The Linux webview does not follow its window by itself.
            #[cfg(target_os = "linux")]
            WindowEvent::Resized(size) => {
                if let Some((view, _)) = &self.window {
                    let position = winit::dpi::LogicalPosition::new(0, 0).into();
                    let _ = view.set_bounds(wry::Rect { position, size: size.into() });
                }
            }
            _ => {}
        }
    }

    #[cfg(target_os = "linux")]
    fn about_to_wait(&mut self, events: &ActiveEventLoop) {
        while gtk::events_pending() {
            gtk::main_iteration_do(false);
        }
        let soon = std::time::Instant::now() + std::time::Duration::from_millis(8);
        events.set_control_flow(winit::event_loop::ControlFlow::WaitUntil(soon));
    }
}

#[cfg(target_os = "macos")]
mod mac {
    use objc2::{MainThreadMarker, runtime::Sel, sel};
    use objc2_app_kit::{NSApplication, NSAutoresizingMaskOptions, NSMenu, NSMenuItem};
    use objc2_foundation::{NSString, ns_string};
    use wry::{WebView, WebViewBuilder, WebViewExtMacOS};

    /// `build` would replace the window's content view, but winit keeps using that
    /// view as its own and crashes when the window loses focus. So the page goes
    /// inside winit's view and grows with it.
    pub fn attach(builder: WebViewBuilder, window: &winit::window::Window) -> Result<WebView, String> {
        let view = builder.build_as_child(window).map_err(|e| e.to_string())?;
        let page = view.webview();
        page.setAutoresizingMask(NSAutoresizingMaskOptions::ViewWidthSizable | NSAutoresizingMaskOptions::ViewHeightSizable);
        if let (Some(window), Some(parent)) = (page.window(), unsafe { page.superview() }) {
            page.setFrame(parent.bounds()); // wry starts children at 200 x 200
            window.makeFirstResponder(Some(&page));
        }
        menus();
        Ok(view)
    }

    /// Text fields only answer to Command-C, -V and so on when a menu offers them.
    fn menus() {
        let main = MainThreadMarker::new().expect("the app runs on the main thread");
        let Some(bar) = NSApplication::sharedApplication(main).mainMenu() else { return };
        let edit: &[(&NSString, Sel, &NSString)] = &[
            (ns_string!("Undo"), sel!(undo:), ns_string!("z")),
            (ns_string!("Redo"), sel!(redo:), ns_string!("Z")),
            (ns_string!("Cut"), sel!(cut:), ns_string!("x")),
            (ns_string!("Copy"), sel!(copy:), ns_string!("c")),
            (ns_string!("Paste"), sel!(paste:), ns_string!("v")),
            (ns_string!("Select All"), sel!(selectAll:), ns_string!("a")),
        ];
        let window: &[(&NSString, Sel, &NSString)] = &[
            (ns_string!("Minimize"), sel!(performMiniaturize:), ns_string!("m")),
            (ns_string!("Close"), sel!(performClose:), ns_string!("w")),
        ];
        for (title, items) in [(ns_string!("Edit"), edit), (ns_string!("Window"), window)] {
            let menu = NSMenu::initWithTitle(main.alloc(), title);
            for (name, action, key) in items {
                // SAFETY: standard actions that AppKit sends to whatever has the focus.
                unsafe { menu.addItemWithTitle_action_keyEquivalent(name, Some(*action), key) };
            }
            let holder = NSMenuItem::new(main);
            holder.setSubmenu(Some(&menu));
            bar.addItem(&holder);
        }
    }
}

fn browse(url: &str) {
    let program = if cfg!(target_os = "macos") { "open" } else if cfg!(windows) { "explorer" } else { "xdg-open" };
    let _ = Command::new(program).arg(url).spawn();
}

fn answer(path: &str, query: Option<&str>) -> Response<Cow<'static, [u8]>> {
    let path = path.trim_start_matches('/');
    let path = if path.is_empty() { "index.html" } else { path };
    let result = if let Some((_, kind, bytes)) = SITE.iter().find(|f| f.0 == path) {
        Ok((*kind, Cow::Borrowed(*bytes)))
    } else if let Some(name) = path.strip_prefix("api/") {
        // JSON travels percent-encoded in the query: request bodies do not reach
        // custom schemes on every webview.
        let input = query.and_then(|q| q.strip_prefix("d=")).map(decode).unwrap_or_default();
        let input = serde_json::from_str(&input).unwrap_or(Value::Null);
        api(name, &input).map(|v| ("application/json", Cow::Owned(v.to_string().into_bytes())))
    } else {
        file(path, query).map(|(kind, bytes)| (kind, Cow::Owned(bytes)))
    };
    let reply = |status, kind: &str, body| {
        Response::builder()
            .status(status)
            .header("Content-Type", kind)
            .header("Content-Security-Policy", POLICY)
            .header("Cache-Control", "no-store")
            .body(body)
            .unwrap()
    };
    match result {
        Ok((kind, body)) => reply(200, kind, body),
        Err(e) => reply(400, "text/plain; charset=utf-8", Cow::Owned(e.into_bytes())),
    }
}

fn decode(s: &str) -> String {
    let b = s.as_bytes();
    let mut out = Vec::with_capacity(b.len());
    let mut i = 0;
    while i < b.len() {
        let hex = (b[i] == b'%').then(|| s.get(i + 1..i + 3).and_then(|h| u8::from_str_radix(h, 16).ok())).flatten();
        out.push(hex.unwrap_or(b[i]));
        i += if hex.is_some() { 3 } else { 1 };
    }
    String::from_utf8_lossy(&out).into_owned()
}

/// Index, posters and packages. Installed ones come from disk and work offline.
fn file(path: &str, query: Option<&str>) -> Result<(&'static str, Vec<u8>), String> {
    if path == "index.json" {
        return gallery::index().map(|(_, bytes, _)| ("application/json", bytes));
    }
    let (folder, name) = path.split_once('/').ok_or("not found")?;
    let id = name.rsplit_once('.').map_or(name, |n| n.0);
    if !format::is_slug(id) {
        return Err("not found".into());
    }
    let dir = config::library().join(id);
    match folder {
        "s" | "t" if name.ends_with(".avif") => picture(folder, id, query).map(|b| ("image/avif", b)),
        "t" if dir.exists() => {
            let cached = dir.join("poster.jpg");
            if let Ok(bytes) = fs::read(&cached) {
                return Ok(("image/jpeg", bytes));
            }
            let (bytes, _) = gallery::poster(&gpu::Offscreen::new((960, 540))?, &Wallpaper::load(&dir)?)?;
            let _ = fs::write(cached, &bytes);
            Ok(("image/jpeg", bytes))
        }
        "t" => gallery::fetch(path, 4 << 20).map(|b| ("image/jpeg", b)),
        "p" if dir.exists() => pack::pack(&format::read_folder(&dir)?).map(|b| ("application/octet-stream", b)),
        "p" => {
            let (index, ..) = gallery::index()?;
            let bytes = gallery::fetch(path, pack::MAX_PACKED as u64)?;
            let known = index.wallpapers.iter().any(|w| w.text("id") == id && w.sha256 == pack::sha256(&bytes));
            known.then_some(("application/octet-stream", bytes)).ok_or("the package does not match the signed index".into())
        }
        _ => Err("not found".into()),
    }
}

/// The small pictures, still (s) and moving (t), stay on disk, so a start downloads only new ones.
fn picture(kind: &str, id: &str, query: Option<&str>) -> Result<Vec<u8>, String> {
    let version = query.and_then(|q| q.strip_prefix("v=")).filter(|v| v.len() == 16 && v.bytes().all(|b| b.is_ascii_hexdigit()));
    let folder = config::dir().join("pictures");
    let stem = format!("{kind}-{id}");
    let kept = folder.join(format!("{stem}.{}", version.ok_or("not found")?));
    if let Ok(bytes) = fs::read(&kept) {
        return Ok(bytes);
    }
    let bytes = gallery::fetch(&format!("{kind}/{id}.avif"), 1 << 20)?;
    let _ = fs::create_dir_all(&folder);
    for old in fs::read_dir(&folder).into_iter().flatten().flatten().map(|e| e.path()).filter(|p| p.file_stem().is_some_and(|s| s == stem.as_str())) {
        let _ = fs::remove_file(old);
    }
    let _ = fs::write(kept, &bytes);
    Ok(bytes)
}

fn installed() -> Vec<Value> {
    let folders = fs::read_dir(config::library()).into_iter().flatten().flatten().map(|e| e.path());
    folders
        .filter_map(|dir| {
            dir.file_name()?.to_str().filter(|n| format::is_slug(n))?;
            let w = Wallpaper::load(&dir).ok()?;
            let sha256 = fs::read_to_string(dir.join(gallery::ORIGIN)).ok();
            let time = fs::metadata(&dir).and_then(|m| m.modified()).ok()?;
            let time = time.duration_since(std::time::UNIX_EPOCH).ok()?.as_secs();
            Some(json!({"manifest": w.manifest, "installed": time, "sha256": sha256}))
        })
        .collect()
}

fn put(c: &mut Config, id: &str, screen: Option<&str>) {
    let dir = config::library().join(id);
    if let Some(screen) = screen {
        c.screens.insert(screen.into(), dir);
    } else {
        let saved = c.saved.get(id).cloned().unwrap_or_default();
        c.wallpaper = Some(dir);
        c.params = saved.params;
        c.rows = saved.rows;
    }
}

/// On one screen, or on all of them.
fn apply(id: &str, screen: Option<&str>) -> Result<(), String> {
    let dir = config::library().join(id);
    let w = Wallpaper::load(&dir)?;
    w.compile(w.main_pass(w.manifest.rows))?;
    config::edit(|c| {
        if screen.is_none() {
            c.screens.clear();
        }
        put(c, id, screen);
        c.paused = false;
        c.enabled = true;
    })?;
    if config::load().has_any() { start_player() } else { Ok(()) }
}

/// Starts `amoled run` on its own, unless it is already there.
pub fn start_player() -> Result<(), String> {
    if config::lock("player").is_none() {
        return Ok(());
    }
    let mut command = Command::new(config::program());
    command.arg("run").stdin(Stdio::null()).stdout(Stdio::null());
    let log = fs::File::create(config::dir().join("player.log")).map_err(|e| e.to_string())?;
    command.stderr(log);
    #[cfg(unix)]
    std::os::unix::process::CommandExt::process_group(&mut command, 0);
    #[cfg(windows)]
    std::os::windows::process::CommandExt::creation_flags(&mut command, config::NO_CONSOLE);
    command.spawn().map(drop).map_err(|e| e.to_string())
}

fn api(name: &str, input: &Value) -> Result<Value, String> {
    let id = input["id"].as_str().unwrap_or("");
    if !id.is_empty() && !format::is_slug(id) {
        return Err("bad id".into());
    }
    let dir = config::library().join(id);
    let trash = config::dir().join("trash").join(id);
    let needs_id = || if id.is_empty() { Err("id is missing".to_string()) } else { Ok(()) };
    match name {
        "state" => {
            let c = config::load();
            let name = |dir: &PathBuf| dir.file_name().filter(|_| dir.is_dir()).map(|n| n.to_string_lossy().into_owned());
            let show = |p: &Place| json!({"name": p.name, "rect": p.rect(), "size": p.size, "own": c.screens.get(&p.name).and_then(name)});
            let places = screens().clone();
            let mut screens: Vec<_> = places.iter().map(show).collect();
            // On the map the lock screen stands to the right of the last monitor.
            let lock = lockscreen::is_on();
            if let Some(last) = places.last().filter(|_| lock) {
                let [x, y, w, h] = last.rect();
                screens.push(json!({"name": lockscreen::NAME, "rect": [x + w * 1.15, y, w, h], "size": last.size, "own": c.screens.get(lockscreen::NAME).and_then(name)}));
            }
            return Ok(json!({
                "installed": installed(), "favorites": c.favorites, "saved": c.saved,
                "lock": lockscreen::CAN.then(|| json!({"on": lock, "choose": cfg!(target_os = "macos")})),
                "auto_update": c.auto_update, "welcomed": c.welcomed, "version": update::VERSION,
                "applied": c.wallpaper.as_ref().and_then(name), "enabled": c.enabled && c.has_any(), "span": c.span, "screens": screens, "autostart": autostart::is_on(),
            }));
        }
        "install" => gallery::install(id).map(drop)?,
        "apply" => {
            needs_id()?;
            apply(id, input["screen"].as_str())?;
        }
        // Back to what the other screens show.
        "follow" => config::edit(|c| {
            c.screens.remove(input["screen"].as_str().unwrap_or(""));
        })?,
        "span" => config::edit(|c| c.span = input["on"].as_bool() == Some(true))?,
        "tune" => {
            needs_id()?;
            let params: Overrides = serde_json::from_value(input["params"].clone()).map_err(|e| e.to_string())?;
            let rows = input["rows"].as_u64().map(|r| r as u32);
            if rows.is_some_and(|r| !format::ROWS.contains(&r)) {
                return Err("rows must be 24-200".into());
            }
            Wallpaper::load(&dir)?.uniforms(&params)?;
            config::edit(|c| {
                if c.wallpaper.as_ref() == Some(&dir) {
                    c.params = params.clone();
                    c.rows = rows;
                }
                c.saved.insert(id.into(), Saved { params, rows });
            })?;
        }
        "favorite" => {
            needs_id()?;
            config::edit(|c| {
                c.favorites.retain(|f| f != id);
                if input["on"].as_bool() == Some(true) {
                    c.favorites.push(id.into());
                }
            })?;
        }
        // Moved, not erased, so the page can offer an undo.
        "delete" => {
            needs_id()?;
            fs::create_dir_all(trash.parent().unwrap()).map_err(|e| e.to_string())?;
            let _ = fs::remove_dir_all(&trash);
            fs::rename(&dir, &trash).map_err(|e| e.to_string())?;
            config::edit(|c| {
                if c.wallpaper.as_ref() == Some(&dir) {
                    c.wallpaper = None;
                }
                c.screens.retain(|_, d| *d != dir);
            })?;
        }
        "restore" => {
            needs_id()?;
            fs::rename(&trash, &dir).map_err(|e| e.to_string())?;
            // Back to where it was shown, too.
            config::edit(|c| {
                if input["all"].as_bool() == Some(true) {
                    put(c, id, None);
                }
                input["screens"].as_array().into_iter().flatten().filter_map(Value::as_str).for_each(|s| put(c, id, Some(s)));
            })?;
        }
        "enabled" => {
            let on = input["on"].as_bool() == Some(true);
            config::edit(|c| c.enabled = on)?;
            if on && config::load().has_any() {
                start_player()?;
            }
        }
        "autostart" => autostart::set(input["on"].as_bool() == Some(true))?,
        "lockscreen" => {
            let on = input["on"].as_bool() == Some(true);
            lockscreen::set(on)?;
            if !on {
                config::edit(|c| _ = c.screens.remove(lockscreen::NAME))?;
            }
        }
        "auto_update" => config::edit(|c| {
            c.auto_update = input["on"].as_bool() == Some(true);
            c.welcomed = true;
        })?,
        "update" => {
            let (state, version) = match update::run()? {
                Found::Current => ("current", update::VERSION.into()),
                Found::Installed(v) => ("ready", v),
                Found::Manual(v) => ("manual", v),
            };
            return Ok(json!({"state": state, "version": version}));
        }
        // The new program waits until this window is gone.
        "restart" => {
            crate::tray::open_app(true)?;
            config::signal("quit")?;
        }
        "remix" => {
            let from = input["from"].as_str().filter(|f| format::is_slug(f)).ok_or("bad id")?;
            needs_id()?;
            if dir.exists() {
                return Err(format!("'{id}' is already in your library"));
            }
            let source: PathBuf = config::library().join(from);
            let source = if source.exists() { source } else { gallery::install(from)? };
            let mut files = format::read_folder(&source)?;
            let mut m: Value = serde_json::from_slice(files.get("wallpaper.json").ok_or("this wallpaper is not complete, install it again")?).map_err(|e| e.to_string())?;
            m["remixOf"] = from.into();
            m["id"] = id.into();
            m["title"] = input["title"].clone();
            m["author"] = input["author"].clone();
            // The sliders as they stand become the remix's own defaults.
            let chosen: BTreeMap<String, Value> = serde_json::from_value(input["params"].clone()).unwrap_or_default();
            for p in m["params"].as_array_mut().into_iter().flatten() {
                if let Some(v) = p["name"].as_str().and_then(|n| chosen.get(n)) {
                    p["default"] = v.clone();
                }
            }
            if input["rows"].is_u64() {
                m["rows"] = input["rows"].clone();
            }
            files.insert("wallpaper.json".into(), crate::manifest(m));
            Wallpaper::from_files(&files)?;
            pack::write_folder(&files, &dir)?;
        }
        "import" => {
            needs_id()?;
            if dir.exists() {
                return Err(format!("'{id}' is already in your library"));
            }
            let bytes = upload().take().ok_or("the file did not arrive")?;
            // Videos arrive as finished frames, decoded by the page. Pictures arrive as they are.
            let media = if bytes.starts_with(b"AMED") {
                bytes
            } else {
                let kind = input["kind"].as_str().filter(|k| k.len() < 6 && k.chars().all(|c| c.is_ascii_alphanumeric()));
                let file = config::dir().join(format!("import.{}", kind.ok_or("unknown file type")?));
                fs::write(&file, bytes).map_err(|e| e.to_string())?;
                let made = crate::media::import(&file, 320, 15, 12.0);
                let _ = fs::remove_file(&file);
                made?
            };
            let text = |key: &str| input[key].as_str().unwrap_or("").to_string();
            let files = crate::imported(media, id, &text("title"), &text("author"), Some(90), 15);
            Wallpaper::from_files(&files)?;
            pack::write_folder(&files, &dir)?;
        }
        _ => return Err("unknown request".into()),
    }
    if let Err(e) = lockscreen::refresh() {
        eprintln!("lock screen: {e}");
    }
    Ok(json!({"ok": true}))
}

#[cfg(test)]
mod tests {
    use super::*;

    /// The whole life of a library entry, against a gallery built by `amoled index`.
    /// Run with AMOLED_HOME and AMOLED_GALLERY pointing at throwaway folders.
    #[test]
    #[ignore = "needs a signed gallery: see tools/app-test.sh"]
    fn library_round_trip() {
        assert!(std::env::var("AMOLED_HOME").is_ok(), "refusing to touch the real library");
        let ask = |name: &str, input: Value| api(name, &input);
        let state = || ask("state", Value::Null).unwrap();
        ask("install", json!({"id": "visor"})).unwrap();
        assert_eq!(state()["installed"][0]["manifest"]["id"], "visor");
        ask("tune", json!({"id": "visor", "params": {"eyes": false}, "rows": 60})).unwrap();
        assert!(ask("tune", json!({"id": "visor", "params": {"eyes": 7}, "rows": 60})).is_err());
        ask("favorite", json!({"id": "visor", "on": true})).unwrap();
        assert_eq!(state()["favorites"], json!(["visor"]));
        ask("favorite", json!({"id": "visor", "on": false})).unwrap();
        assert_eq!(state()["favorites"], json!([]));
        let remix = json!({"from": "visor", "id": "my-visor", "title": "Mine", "author": "Ayşe", "params": {"turn_speed": 1.0}, "rows": 70});
        ask("remix", remix.clone()).unwrap();
        assert!(ask("remix", remix).unwrap_err().contains("already"));
        let made = Wallpaper::load(&config::library().join("my-visor")).unwrap().manifest;
        assert_eq!((made.remix_of.as_deref(), made.rows), (Some("visor"), Some(70)));
        assert_eq!(answer("/t/my-visor.jpg", None).status(), 200);
        assert_eq!(answer("/p/my-visor.amoled", None).status(), 200);
        ask("delete", json!({"id": "visor"})).unwrap();
        assert_eq!(state()["installed"].as_array().unwrap().len(), 1);
        ask("restore", json!({"id": "visor", "all": false, "screens": ["Left"]})).unwrap();
        assert_eq!(config::load().screens["Left"], config::library().join("visor"));
        ask("follow", json!({"screen": "Left"})).unwrap();
        assert!(!config::load().has_any());
        ask("span", json!({"on": true})).unwrap();
        assert_eq!(state()["span"], true);
        // A typo in the settings must not cost the favourites.
        ask("favorite", json!({"id": "visor", "on": true})).unwrap();
        fs::write(config::path(), fs::read_to_string(config::path()).unwrap().replace("\"max_fps\": null", "\"max_fps\": \"30\"")).unwrap();
        ask("span", json!({"on": false})).unwrap();
        assert!(fs::read_to_string(config::dir().join("config.json.broken")).unwrap().contains("visor"));
        assert_eq!(state()["installed"].as_array().unwrap().len(), 2);
        for bad in ["../../etc", "a/b", "..", ""] {
            assert!(ask("delete", json!({"id": bad})).is_err(), "{bad}");
        }
        // A picture is downloaded once per version, and the older one goes.
        fs::create_dir_all(config::dir().join("pictures")).unwrap();
        fs::write(config::dir().join("pictures/t-visor.0000000000000000"), "old").unwrap();
        assert_eq!(answer("/t/visor.avif", Some("v=0123456789abcdef")).status(), 200);
        let kept: Vec<_> = fs::read_dir(config::dir().join("pictures")).unwrap().flatten().map(|e| e.file_name()).collect();
        assert_eq!(kept, ["t-visor.0123456789abcdef"]);
        assert_eq!(answer("/t/visor.avif", Some("v=../../../config")).status(), 400);
        assert_eq!(answer("/t/../../config.json", None).status(), 400);
        assert_eq!(answer("/api/state", Some("d=%7B%7D")).status(), 200);
    }
}
