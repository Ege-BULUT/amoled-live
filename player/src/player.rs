//! The desktop player: one window per monitor, underneath everything else.
use crate::{
    config::{self, Config, modified},
    format::{Overrides, Wallpaper},
    gpu::{Gpu, Input, Passes, Scene},
    screens::{Canvas, Place, canvas, places},
    lockscreen,
    tray::Tray,
};
use std::{
    collections::BTreeMap,
    path::{Path, PathBuf},
    process::Stdio,
    sync::Arc,
    time::{Duration, Instant, SystemTime},
};
use wgpu::*;
use winit::{
    application::ApplicationHandler,
    dpi::{LogicalPosition, LogicalSize, PhysicalPosition, PhysicalSize},
    event::WindowEvent,
    event_loop::{ActiveEventLoop, ControlFlow, EventLoop, EventLoopProxy},
    window::{Window, WindowId, WindowLevel},
};

#[cfg_attr(target_os = "macos", path = "host/macos.rs")]
#[cfg_attr(windows, path = "host/windows.rs")]
#[cfg_attr(all(unix, not(target_os = "macos")), path = "host/linux.rs")]
mod host;

const BATTERY_FPS: u32 = 15;
/// A frame slower than this, many times over, means the shader is too heavy for this GPU.
const SLOW: Duration = Duration::from_millis(250);

/// What a screen shows. When any of this changes the scene is built again.
#[derive(Clone, PartialEq)]
struct Show {
    dir: PathBuf,
    /// Newest file in the folder, so an edited wallpaper counts as a new one.
    stamp: Option<SystemTime>,
    rows: Option<u32>,
    /// Set when the picture is spread over several screens.
    canvas: Option<Canvas>,
}

struct Running {
    show: Show,
    wallpaper: Arc<Wallpaper>,
    scene: Scene,
    clock: f32,
    last: Instant,
    next: Instant,
    /// Draw once even while paused.
    fresh: bool,
    click: [f32; 2],
    click_age: f32,
    clicked: bool,
}

struct Screen {
    window: Arc<Window>,
    surface: Surface<'static>,
    config: SurfaceConfiguration,
    /// Size, position and scale all come from here, never from the window: a window
    /// that is not on its screen yet answers with the scale of another one.
    place: Place,
    running: Option<Running>,
    occluded: bool,
    covered: bool,
}

impl Screen {
    fn visible(&self) -> bool {
        self.running.is_some() && !self.occluded && !self.covered
    }

    /// The whole picture, of which this window shows the part at `offset`.
    fn canvas(&self) -> Canvas {
        let own = Canvas { size: self.place.size, offset: [0.0; 2] };
        self.running.as_ref().and_then(|r| r.show.canvas).unwrap_or(own)
    }

    /// Pointer in the shader's `uv`, or far away when it is not on this picture.
    fn pointer(&self) -> [f32; 2] {
        let at = || {
            // Wayland does not say where a preview is, so nothing is known about the pointer.
            self.window.inner_position().ok()?;
            let (p, _) = host::pointer(self.place.scale)?;
            let origin = self.place.position;
            let Canvas { size, offset } = self.canvas();
            let (w, h) = (size.0 as f64, size.1 as f64);
            let (x, y) = (p.0 - origin.0 as f64 + offset[0] as f64, p.1 - origin.1 as f64 + offset[1] as f64);
            let inside = (0.0..w).contains(&x) && (0.0..h).contains(&y);
            inside.then(|| [((x * 2.0 - w) / w.min(h)) as f32, ((h - y * 2.0) / w.min(h)) as f32])
        };
        at().unwrap_or([9.0; 2])
    }
}

struct Player {
    instance: Instance,
    gpu: Option<Gpu>,
    screens: Vec<Screen>,
    places: Vec<Place>,
    preview: bool,
    /// The real wallpaper, not a preview or a screen saver.
    desktop: bool,
    /// Where the pointer was when the screen saver came up. Moving it ends the show.
    rest: Option<PhysicalPosition<f64>>,
    source: Source,
    settings: Config,
    stamp: Option<SystemTime>,
    checked: Instant,
    power_checked: Option<Instant>,
    /// The program file and its time at the start. A newer file means an update.
    program: (PathBuf, Option<SystemTime>),
    update_at: Instant,
    battery: bool,
    down: bool,
    slow: u32,
    wake: EventLoopProxy<()>,
    tray: Option<Tray>,
}

/// Follow the config file, show one folder in a normal window, or fill the screens until someone is back.
pub enum Source {
    Config,
    Preview(PathBuf),
    Saver,
}

pub fn run(source: Source) -> Result<(), String> {
    let preview = matches!(source, Source::Preview(_));
    let desktop = matches!(source, Source::Config);
    let lock = if !desktop { None } else { Some(config::wait_lock("player", true).ok_or("the player is already running")?) };
    #[allow(unused_mut)]
    let mut builder = EventLoop::builder();
    #[cfg(target_os = "macos")]
    if !preview {
        use winit::platform::macos::{ActivationPolicy, EventLoopBuilderExtMacOS};
        builder.with_activation_policy(ActivationPolicy::Accessory).with_activate_ignoring_other_apps(false);
    }
    #[cfg(all(unix, not(target_os = "macos")))]
    if !preview {
        use winit::platform::x11::EventLoopBuilderExtX11;
        builder.with_x11();
    }
    let events = builder.build().map_err(|e| e.to_string())?;
    let display = Box::new(events.owned_display_handle());
    let mut player = Player {
        instance: Instance::new(InstanceDescriptor::new_with_display_handle(display)),
        gpu: None,
        screens: Vec::new(),
        places: Vec::new(),
        preview,
        desktop,
        rest: None,
        source,
        settings: Config::default(),
        stamp: None,
        checked: Instant::now(),
        power_checked: None,
        program: (config::program(), modified(&config::program())),
        update_at: Instant::now() + Duration::from_secs(60), // the network may not be there yet at login
        battery: false,
        down: false,
        slow: 0,
        wake: events.create_proxy(),
        tray: None,
    };
    player.reload();
    if player.saver() && lockscreen::chosen(&player.settings).is_none() {
        return Err("no wallpaper to show".into());
    }
    if desktop && !player.settings.enabled {
        return Err("the live wallpaper is switched off: turn it on in the app, or use `amoled set`".into());
    }
    events.run_app(&mut player).map_err(|e| e.to_string())?;
    if player.replaced() {
        drop(lock);
        crate::app::start_player()?;
    }
    Ok(())
}

/// In a process of its own, so that the download never counts as this one's memory.
fn update() {
    let mut command = std::process::Command::new(config::program());
    command.arg("update").stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null());
    #[cfg(windows)]
    std::os::windows::process::CommandExt::creation_flags(&mut command, config::NO_CONSOLE);
    if let Ok(mut child) = command.spawn() {
        std::thread::spawn(move || child.wait());
    }
}

pub fn newest(dir: &Path) -> Option<SystemTime> {
    std::fs::read_dir(dir).ok()?.flatten().filter_map(|f| modified(&f.path())).max()
}

impl Player {
    fn saver(&self) -> bool {
        matches!(self.source, Source::Saver)
    }

    fn replaced(&self) -> bool {
        let (program, start) = &self.program;
        self.desktop && modified(program).is_some_and(|now| Some(now) != *start)
    }

    /// Reads the settings again if they changed.
    fn reload(&mut self) {
        let stamp = match &self.source {
            Source::Preview(dir) => newest(dir),
            Source::Config | Source::Saver => modified(&config::path()),
        };
        if stamp == self.stamp && stamp.is_some() {
            return;
        }
        self.stamp = stamp;
        self.settings = match &self.source {
            Source::Preview(dir) => Config { wallpaper: Some(dir.clone()), ..Default::default() },
            Source::Config | Source::Saver => match config::read() {
                Ok(settings) => settings,
                Err(e) => return eprintln!("{e}"), // keep what is running
            },
        };
        self.settings.paused &= !self.saver();
        if let Some(tray) = &self.tray {
            tray.set_paused(self.settings.paused);
        }
        self.arrange();
    }

    /// What the settings want on this screen. The last value: spread with others?
    fn wanted(&self, place: &Place) -> Option<(PathBuf, Option<u32>, Overrides, bool)> {
        let c = &self.settings;
        if self.saver() {
            let dir = lockscreen::chosen(c)?;
            let id = dir.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
            let saved = c.saved.get(&id).cloned().unwrap_or_default();
            return Some((dir, saved.rows, saved.params, false));
        }
        if let Some(dir) = c.screens.get(&place.name).filter(|d| d.is_dir()) {
            let id = dir.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default();
            let saved = c.saved.get(&id).cloned().unwrap_or_default();
            return Some((dir.clone(), saved.rows, saved.params, false));
        }
        let dir = c.wallpaper.clone().filter(|d| d.is_dir())?;
        Some((dir, c.rows, c.params.clone(), c.span && !self.preview))
    }

    /// Puts the wanted wallpapers on the screens and keeps every scene that is still right.
    fn arrange(&mut self) {
        let Some(gpu) = &self.gpu else { return };
        let wanted: Vec<_> = self.screens.iter().map(|s| self.wanted(&s.place)).collect();
        let shared = |w: &Option<(_, _, _, bool)>| w.as_ref().is_some_and(|w| w.3);
        let spread: Vec<Place> =
            self.screens.iter().zip(&wanted).filter(|(_, w)| shared(w)).map(|(s, _)| s.place.clone()).collect();
        let mut loaded: BTreeMap<PathBuf, Option<Arc<Wallpaper>>> = BTreeMap::new();
        let mut compiled: Vec<(PathBuf, Option<u32>, Passes)> = Vec::new();
        let now = Instant::now();
        for (s, wanted) in self.screens.iter_mut().zip(wanted) {
            let Some((dir, rows, params, span)) = wanted else {
                // Nothing chosen: give the real desktop back.
                s.running = None;
                s.window.set_visible(false);
                continue;
            };
            let canvas = (span && spread.len() > 1).then(|| canvas(&s.place, &spread));
            let show = Show { stamp: newest(&dir), dir, rows, canvas };
            if let Some(r) = s.running.as_mut().filter(|r| r.show == show) {
                // Only sliders moved: keep the running state and swap the values.
                if let Err(e) = r.scene.set_params(&r.wallpaper, &params) {
                    eprintln!("{e}");
                }
                r.fresh = true;
                continue;
            }
            let wallpaper = loaded.entry(show.dir.clone()).or_insert_with(|| {
                let load = Wallpaper::load(&show.dir).map_err(|e| eprintln!("{}: {e}", show.dir.display()));
                load.ok().map(Arc::new)
            });
            // On an error the last good one stays.
            let Some(wallpaper) = wallpaper.clone() else { continue };
            // Every surface here has the same format, so screens can share the compiled shaders.
            let known = compiled.iter().find(|c| (&c.0, c.1) == (&show.dir, rows)).map(|c| c.2.clone());
            let passes = known.map_or_else(|| Passes::new(gpu, &wallpaper, rows, s.config.format), Ok);
            match passes.and_then(|p| Ok((p.clone(), Scene::with(gpu, &wallpaper, rows, &params, p)?))) {
                Ok((passes, scene)) => {
                    compiled.push((show.dir.clone(), rows, passes));
                    s.running = Some(Running {
                        show,
                        wallpaper,
                        scene,
                        clock: 0.0,
                        last: now,
                        next: now,
                        fresh: true,
                        click: [0.0; 2],
                        click_age: 1e6,
                        clicked: false,
                    });
                    s.window.set_visible(true);
                    self.slow = 0;
                }
                Err(e) => eprintln!("{}: {e}", wallpaper.manifest.id),
            }
        }
        if !compiled.is_empty() {
            host::trim();
        }
        self.fit();
    }

    /// Pixel wallpapers may render smaller; the window system scales them up for free.
    fn fit(&mut self) {
        let Some(gpu) = &self.gpu else { return };
        for s in &mut self.screens {
            let (width, height) = s.place.size;
            let scale = s.running.as_mut().map_or(1.0, |r| {
                r.fresh = true;
                render_scale(r, &s.place)
            });
            let (width, height) = (((width as f32 * scale) as u32).max(1), ((height as f32 * scale) as u32).max(1));
            if (s.config.width, s.config.height) != (width, height) || s.surface.get_configuration().is_none() {
                s.config.width = width;
                s.config.height = height;
                s.surface.configure(&gpu.device, &s.config);
            }
        }
    }

    fn open(&mut self, events: &ActiveEventLoop, mut place: Place) -> Result<(), String> {
        let mut attributes = Window::default_attributes().with_title("amoled-live");
        if self.preview {
            attributes = attributes.with_inner_size(LogicalSize::new(1280, 720));
        } else {
            attributes = attributes.with_decorations(false).with_resizable(false).with_active(false).with_visible(false);
            // A Mac lays its screens out in points. Given pixels, winit converts them with
            // the scale of the main screen, which is wrong for every other one.
            let [x, y, w, h] = place.rect();
            attributes = if cfg!(target_os = "macos") {
                attributes.with_position(LogicalPosition::new(x, y)).with_inner_size(LogicalSize::new(w, h))
            } else {
                attributes.with_position(PhysicalPosition::new(x, y)).with_inner_size(PhysicalSize::new(w, h))
            };
            attributes = if self.desktop {
                host::attributes(attributes, place.position)
            } else {
                attributes.with_active(true).with_window_level(WindowLevel::AlwaysOnTop)
            };
        }
        let window = Arc::new(events.create_window(attributes).map_err(|e| e.to_string())?);
        if self.desktop {
            host::attach(&window);
        } else if !self.preview {
            window.set_cursor_visible(false);
        }
        let surface = self.instance.create_surface(window.clone()).map_err(|e| e.to_string())?;
        if self.gpu.is_none() {
            self.gpu = Some(Gpu::new(&self.instance, Some(&surface))?);
        }
        let gpu = self.gpu.as_ref().unwrap();
        if self.preview {
            place.size = window.inner_size().into();
            place.position = window.inner_position().map_or((0, 0), Into::into);
            place.scale = window.scale_factor();
        }
        let mut config = surface
            .get_default_config(&gpu.adapter, place.size.0.max(1), place.size.1.max(1))
            .ok_or("this GPU cannot draw to the desktop window")?;
        // Colours are authored in display space, so avoid a second sRGB curve.
        config.format = config.format.remove_srgb_suffix();
        // Two pictures per screen instead of three. They are most of our memory.
        config.desired_maximum_frame_latency = 1;
        config.present_mode = PresentMode::AutoVsync;
        self.screens.push(Screen { window, surface, config, place, running: None, occluded: false, covered: false });
        Ok(())
    }

    /// Windows for the monitors as they are now.
    fn rebuild(&mut self, events: &ActiveEventLoop) {
        self.screens.clear();
        for place in self.places.clone() {
            if let Err(e) = self.open(events, place) {
                eprintln!("{e}");
                return events.exit();
            }
        }
        self.arrange();
    }

    fn step(&self, w: &Wallpaper) -> Duration {
        let own = w.manifest.fps.min(self.settings.max_fps.unwrap_or(60)).max(1);
        Duration::from_secs_f64(1.0 / if self.battery { own.min(BATTERY_FPS) } else { own } as f64)
    }

    /// Draws every screen that is due. `now` is the same for all of them, so the parts
    /// of a spread picture stay in step.
    fn draw(&mut self, now: Instant) {
        let down = host::pointer(1.0).is_some_and(|p| p.1);
        let pressed = down && !self.down && host::on_desktop();
        self.down = down;
        let paused = self.settings.paused;
        let spread_visible = self.screens.iter().any(|s| s.visible() && s.running.as_ref().unwrap().show.canvas.is_some());
        let steps: Vec<_> =
            self.screens.iter().map(|s| s.running.as_ref().map_or(Duration::ZERO, |r| self.step(&r.wallpaper))).collect();
        let Some(gpu) = &self.gpu else { return };

        for (s, step) in self.screens.iter_mut().zip(steps) {
            let (visible, at, whole) = (s.visible(), s.pointer(), s.canvas());
            let Some(r) = &mut s.running else { continue };
            if pressed && at[0] < 9.0 {
                r.click = at;
                r.clicked = true;
            }
            // A covered part of a spread picture still has to remember what happens in it.
            let follows = r.show.canvas.is_some() && spread_visible;
            if paused || !(visible || follows) {
                r.last = now;
                r.next = now;
                if !(visible && r.fresh) {
                    continue;
                }
            }
            if now < r.next && !r.fresh {
                continue;
            }
            // Never more than one step ahead, however many extra frames were drawn.
            r.next = (r.next + step).clamp(now, now + step);
            let dt = (now - r.last).as_secs_f32().min(0.1);
            r.last = now;
            r.clock = (r.clock + dt) % 4096.0;
            r.click_age = if std::mem::take(&mut r.clicked) { 0.0 } else { (r.click_age + dt).min(1e6) };
            let input = Input {
                time: r.clock,
                day: day_fraction(),
                dt,
                pointer: at,
                down,
                click: r.click,
                click_age: r.click_age,
            };
            let scale = render_scale(r, &s.place);
            let size = ((whole.size.0 as f32 * scale) as u32, (whole.size.1 as f32 * scale) as u32);
            let window = [whole.offset[0] * scale, whole.offset[1] * scale, s.config.width as f32, s.config.height as f32];
            if !visible {
                r.scene.frame(gpu, None, size.max((1, 1)), window, &input);
                continue;
            }
            let frame = match s.surface.get_current_texture() {
                CurrentSurfaceTexture::Success(t) | CurrentSurfaceTexture::Suboptimal(t) => t,
                CurrentSurfaceTexture::Outdated | CurrentSurfaceTexture::Lost => {
                    s.surface.configure(&gpu.device, &s.config);
                    continue;
                }
                _ => continue,
            };
            let view = frame.texture.create_view(&Default::default());
            r.scene.frame(gpu, Some(&view), size.max((1, 1)), window, &input);
            s.window.pre_present_notify();
            gpu.queue.present(frame);
            r.fresh = false;
        }

        // Stop a wallpaper that would make the whole system crawl.
        self.slow = if now.elapsed() > SLOW { self.slow + 1 } else { 0 };
        if self.slow > 8 {
            eprintln!("stopped: this wallpaper is too heavy for this GPU");
            for s in &mut self.screens {
                s.running = None;
                s.window.set_visible(false);
            }
        }
    }
}

/// Pixels to draw for each pixel of the screen, along one side.
fn render_scale(r: &Running, place: &Place) -> f32 {
    // ponytail: X11 cannot stretch a smaller surface, so Linux always renders at full size.
    if cfg!(all(unix, not(target_os = "macos"))) {
        return 1.0;
    }
    let ascii = r.show.rows.or(r.wallpaper.manifest.rows).is_some();
    let own = if ascii { 1.0 } else { r.wallpaper.manifest.scale };
    own.min(enough(place.size, place.scale))
}

/// A dense screen needs no more pixels than a 1080p one. Its frames are most of the
/// memory this program uses: 20 MB each on a Retina laptop. Never below one per point.
fn enough((w, h): (u32, u32), density: f64) -> f32 {
    let limit = (1920.0 * 1080.0 / (w as f64 * h as f64)).sqrt();
    limit.max(1.0 / density).min(1.0) as f32
}

/// Local time of day, 0 at midnight and 0.5 at noon.
fn day_fraction() -> f32 {
    use std::sync::OnceLock;
    static OFFSET: OnceLock<i64> = OnceLock::new();
    let offset = *OFFSET.get_or_init(crate::local_offset);
    let now = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH).map_or(0, |d| d.as_secs() as i64);
    (now + offset).rem_euclid(86_400) as f32 / 86_400.0
}

impl ApplicationHandler for Player {
    fn resumed(&mut self, events: &ActiveEventLoop) {
        if !self.screens.is_empty() {
            return;
        }
        self.places = if self.preview {
            vec![Place { name: "preview".into(), position: (0, 0), size: (1280, 720), scale: 1.0 }]
        } else {
            places(events)
        };
        self.rebuild(events);
        if self.desktop && self.tray.is_none() {
            let wake = self.wake.clone();
            match Tray::new(move || _ = wake.send_event(())) {
                Ok(tray) => {
                    tray.set_paused(self.settings.paused);
                    self.tray = Some(tray);
                }
                // Some Linux desktops have no tray. The wallpaper works without one.
                Err(e) => eprintln!("no tray icon: {e}"),
            }
        }
    }

    fn window_event(&mut self, events: &ActiveEventLoop, id: WindowId, event: WindowEvent) {
        let saver = self.saver();
        let ours = self.screens.iter_mut().find(|s| s.window.id() == id);
        match event {
            WindowEvent::CloseRequested => events.exit(),
            WindowEvent::KeyboardInput { .. } | WindowEvent::MouseInput { .. } | WindowEvent::MouseWheel { .. } if saver => events.exit(),
            WindowEvent::CursorMoved { position, .. } if saver => {
                let rest = *self.rest.get_or_insert(position);
                if (position.x - rest.x).hypot(position.y - rest.y) > 12.0 {
                    events.exit();
                }
            }
            // Only the preview has a window that a person can move and resize.
            WindowEvent::Resized(_) | WindowEvent::Moved(_) if self.preview => {
                let mut resized = false;
                if let Some(s) = ours {
                    let size = s.window.inner_size().into();
                    resized = std::mem::replace(&mut s.place.size, size) != size;
                    s.place.position = s.window.inner_position().map_or((0, 0), Into::into);
                    s.place.scale = s.window.scale_factor();
                }
                if resized {
                    self.fit();
                }
            }
            WindowEvent::Occluded(hidden) => {
                if let Some(s) = ours {
                    s.occluded = hidden;
                }
            }
            // Windows takes our windows along when Explorer restarts: open new ones.
            WindowEvent::Destroyed if ours.is_some() => self.places.clear(),
            _ => {}
        }
    }

    fn about_to_wait(&mut self, events: &ActiveEventLoop) {
        if self.tray.as_ref().is_some_and(Tray::handle) {
            return events.exit();
        }
        let now = Instant::now();
        if now - self.checked > Duration::from_millis(300) {
            self.checked = now;
            self.reload();
            if self.desktop && !self.settings.enabled || self.replaced() {
                return events.exit();
            }
            if self.desktop && now > self.update_at {
                self.update_at = now + Duration::from_secs(24 * 3600);
                if self.settings.auto_update && self.settings.welcomed {
                    update();
                }
            }
            if self.gpu.as_ref().is_some_and(Gpu::lost) {
                self.screens.clear();
                self.places.clear();
                self.gpu = None;
            }
            if self.desktop {
                for s in &mut self.screens {
                    s.covered = host::covered(&s.window);
                }
                // Plugged in, unplugged, moved or set to another resolution.
                let now = places(events);
                if now != self.places && !now.is_empty() && host::ready() {
                    self.places = now;
                    self.rebuild(events);
                }
            } else if self.screens.is_empty() {
                self.resumed(events);
            }
        }
        if self.power_checked.is_none_or(|t| now - t > Duration::from_secs(60)) {
            self.power_checked = Some(now);
            self.battery = !self.preview && host::on_battery();
        }
        let idle = self.settings.paused || !self.screens.iter().any(Screen::visible);
        let due = |s: &Screen| s.running.as_ref().is_some_and(|r| r.fresh || r.next <= now);
        if self.screens.iter().any(|s| s.visible() && due(s)) || idle {
            self.draw(now);
        }
        // With nothing to show there is no GPU work: wake only to look for changes.
        let next = self.screens.iter().filter(|s| s.visible()).filter_map(|s| s.running.as_ref()).map(|r| r.next).min();
        let wait = next.filter(|_| !idle).unwrap_or(now + Duration::from_millis(500));
        events.set_control_flow(ControlFlow::WaitUntil(wait));
    }
}

#[cfg(test)]
mod tests {
    #[test]
    fn dense_screens_draw_fewer_pixels() {
        let enough = super::enough;
        assert_eq!(enough((1920, 1080), 1.0), 1.0);
        assert_eq!(enough((2560, 1440), 1.0), 1.0); // large but not dense: it would look soft
        assert_eq!(enough((3840, 2160), 2.0), 0.5);
        assert!((enough((2880, 1800), 2.0) - 0.632).abs() < 0.001); // a Retina laptop
    }
}
