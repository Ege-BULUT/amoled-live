//! The desktop player: one window per monitor, underneath everything else.
use crate::{
    config::{self, Config},
    format::Wallpaper,
    gpu::{Gpu, Input, Scene},
    tray::Tray,
};
use std::{
    sync::Arc,
    time::{Duration, Instant, SystemTime},
};
use wgpu::*;
use winit::{
    application::ApplicationHandler,
    dpi::{PhysicalPosition, PhysicalSize},
    event::WindowEvent,
    event_loop::{ActiveEventLoop, ControlFlow, EventLoop, EventLoopProxy},
    window::{Window, WindowId},
};

#[cfg_attr(target_os = "macos", path = "host/macos.rs")]
#[cfg_attr(windows, path = "host/windows.rs")]
#[cfg_attr(all(unix, not(target_os = "macos")), path = "host/linux.rs")]
mod host;

const BATTERY_FPS: u32 = 15;
/// A frame slower than this, many times over, means the shader is too heavy for this GPU.
const SLOW: Duration = Duration::from_millis(250);

struct Screen {
    window: Arc<Window>,
    surface: Surface<'static>,
    config: SurfaceConfiguration,
    scene: Option<Scene>,
    occluded: bool,
    covered: bool,
    click: [f32; 2],
    click_age: f32,
}

/// Where a monitor is and how big, in physical pixels, and its scale.
type Place = (PhysicalPosition<i32>, PhysicalSize<u32>, f64);

fn places(events: &ActiveEventLoop) -> Vec<Place> {
    events.available_monitors().map(|m| (m.position(), m.size(), m.scale_factor())).collect()
}

struct Player {
    instance: Instance,
    gpu: Option<Gpu>,
    screens: Vec<Screen>,
    preview: bool,
    source: Source,
    wallpaper: Option<Wallpaper>,
    settings: Config,
    stamp: Option<SystemTime>,
    checked: Instant,
    power_checked: Option<Instant>,
    battery: bool,
    clock: f32,
    last: Instant,
    next: Instant,
    down: bool,
    places: Vec<Place>,
    slow: u32,
    wake: EventLoopProxy<()>,
    tray: Option<Tray>,
}

/// Follow the config file, or show one folder in a normal window.
pub enum Source {
    Config,
    Preview(std::path::PathBuf),
}

pub fn run(source: Source) -> Result<(), String> {
    let lock = config::lock("player");
    if matches!(source, Source::Config) && lock.is_none() {
        return Err("the player is already running".into());
    }
    let _lock = matches!(source, Source::Config).then_some(lock);
    #[allow(unused_mut)]
    let mut builder = EventLoop::builder();
    let preview = matches!(source, Source::Preview(_));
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
    let now = Instant::now();
    let mut player = Player {
        instance: Instance::new(InstanceDescriptor::new_with_display_handle(display)),
        gpu: None,
        screens: Vec::new(),
        preview,
        source,
        wallpaper: None,
        settings: Config::default(),
        stamp: None,
        checked: now,
        power_checked: None,
        battery: false,
        clock: 0.0,
        last: now,
        next: now,
        down: false,
        places: Vec::new(),
        slow: 0,
        wake: events.create_proxy(),
        tray: None,
    };
    player.reload(true);
    events.run_app(&mut player).map_err(|e| e.to_string())
}

fn modified(path: &std::path::Path) -> Option<SystemTime> {
    std::fs::metadata(path).and_then(|m| m.modified()).ok()
}

impl Player {
    /// Newest change among the files we show.
    fn current_stamp(&self) -> Option<SystemTime> {
        let folder = |dir: &std::path::Path| {
            std::fs::read_dir(dir).ok()?.flatten().filter_map(|f| modified(&f.path())).max()
        };
        match &self.source {
            Source::Preview(dir) => folder(dir),
            Source::Config => modified(&config::path()),
        }
    }

    fn reload(&mut self, first: bool) {
        let stamp = self.current_stamp();
        if stamp == self.stamp && !first {
            return;
        }
        self.stamp = stamp;
        let new = match &self.source {
            Source::Config => config::load(),
            Source::Preview(dir) => Config { wallpaper: Some(dir.clone()), ..Default::default() },
        };
        let same = !self.preview
            && self.wallpaper.is_some()
            && new.wallpaper == self.settings.wallpaper
            && new.rows == self.settings.rows;
        self.settings = new;
        if let Some(tray) = &self.tray {
            tray.set_paused(self.settings.paused);
        }
        if same {
            // Only sliders moved: keep the running state and swap the values.
            for screen in &mut self.screens {
                if let (Some(scene), Some(w)) = (&mut screen.scene, &self.wallpaper)
                    && let Err(e) = scene.set_params(w, &self.settings.params)
                {
                    eprintln!("{e}");
                }
            }
            return;
        }
        let Some(dir) = &self.settings.wallpaper else {
            // Nothing chosen: give the real desktop back.
            self.wallpaper = None;
            for s in &mut self.screens {
                s.scene = None;
                s.window.set_visible(false);
            }
            return;
        };
        match Wallpaper::load(dir) {
            Ok(w) => {
                self.wallpaper = Some(w);
                self.clock = 0.0;
                self.slow = 0;
                self.build_scenes();
            }
            // Keep showing the last good one.
            Err(e) => eprintln!("{}: {e}", dir.display()),
        }
    }

    fn build_scenes(&mut self) {
        let (Some(gpu), Some(w)) = (&self.gpu, &self.wallpaper) else { return };
        for screen in &mut self.screens {
            match Scene::new(gpu, w, self.settings.rows, &self.settings.params, screen.config.format) {
                Ok(scene) => {
                    screen.scene = Some(scene);
                    screen.window.set_visible(true);
                }
                Err(e) => eprintln!("{}: {e}", w.manifest.id),
            }
        }
        self.fit();
    }

    /// Pixel wallpapers may render smaller; the window system scales them up for free.
    fn fit(&mut self) {
        let (Some(gpu), Some(w)) = (&self.gpu, &self.wallpaper) else { return };
        let ascii = self.settings.rows.or(w.manifest.rows).is_some();
        // ponytail: X11 cannot stretch a smaller surface, so Linux always renders at full size.
        let scale = if ascii || cfg!(all(unix, not(target_os = "macos"))) { 1.0 } else { w.manifest.scale };
        for s in &mut self.screens {
            let size = s.window.inner_size();
            s.config.width = ((size.width as f32 * scale) as u32).max(1);
            s.config.height = ((size.height as f32 * scale) as u32).max(1);
            s.surface.configure(&gpu.device, &s.config);
        }
    }

    fn open(&mut self, events: &ActiveEventLoop, (position, size, scale): Place) -> Result<(), String> {
        let mut attributes = Window::default_attributes().with_title("amoled-live");
        if self.preview {
            attributes = attributes.with_inner_size(winit::dpi::LogicalSize::new(1280, 720));
        } else {
            attributes = host::attributes(attributes.with_decorations(false).with_resizable(false));
            // A Mac lays its screens out in points. Given pixels, winit converts them with
            // the scale of the main screen, which is wrong for every other one.
            attributes = if cfg!(target_os = "macos") {
                attributes.with_position(position.to_logical::<f64>(scale)).with_inner_size(size.to_logical::<f64>(scale))
            } else {
                attributes.with_position(position).with_inner_size(size)
            };
            attributes = attributes
                .with_active(false)
                .with_visible(false);
        }
        let window = Arc::new(events.create_window(attributes).map_err(|e| e.to_string())?);
        if !self.preview {
            host::attach(&window);
        }
        let surface = self.instance.create_surface(window.clone()).map_err(|e| e.to_string())?;
        if self.gpu.is_none() {
            self.gpu = Some(Gpu::new(&self.instance, Some(&surface))?);
        }
        let gpu = self.gpu.as_ref().unwrap();
        let mut config = surface
            .get_default_config(&gpu.adapter, size.width.max(1), size.height.max(1))
            .ok_or("this GPU cannot draw to the desktop window")?;
        // Colours are authored in display space, so avoid a second sRGB curve.
        config.format = config.format.remove_srgb_suffix();
        config.desired_maximum_frame_latency = 1;
        config.present_mode = PresentMode::AutoVsync;
        self.screens.push(Screen { window, surface, config, scene: None, occluded: false, covered: false, click: [0.0; 2], click_age: 1e6 });
        Ok(())
    }

    fn fps(&self) -> u32 {
        let own = self.wallpaper.as_ref().map_or(1, |w| w.manifest.fps);
        let own = own.min(self.settings.max_fps.unwrap_or(60)).max(1);
        if self.battery { own.min(BATTERY_FPS) } else { own }
    }

    fn draw(&mut self) {
        let now = Instant::now();
        let real = (now - self.last).as_secs_f32();
        self.last = now;
        let dt = real.min(0.1);
        self.clock = (self.clock + dt) % 4096.0;
        let Some(gpu) = &self.gpu else { return };

        let down = host::pointer(1.0).is_some_and(|p| p.1);
        let pressed = down && !self.down && host::on_desktop();
        self.down = down;

        for s in &mut self.screens {
            s.click_age = (s.click_age + dt).min(1e6);
            let Some(scene) = &mut s.scene else { continue };
            if s.occluded || s.covered {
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
            let mut at = [9.0; 2];
            let pointer = host::pointer(s.window.scale_factor());
            if let (Some((p, _)), Ok(origin)) = (pointer, s.window.inner_position()) {
                let size = s.window.inner_size();
                let (w, h) = (size.width as f64, size.height as f64);
                let (x, y) = (p.0 - origin.x as f64, p.1 - origin.y as f64);
                if (0.0..w).contains(&x) && (0.0..h).contains(&y) {
                    at = [((x * 2.0 - w) / w.min(h)) as f32, ((h - y * 2.0) / w.min(h)) as f32];
                    if pressed {
                        s.click = at;
                        s.click_age = 0.0;
                    }
                }
            }
            let input = Input {
                time: self.clock,
                day: day_fraction(),
                dt,
                pointer: at,
                down,
                click: s.click,
                click_age: s.click_age,
            };
            let view = frame.texture.create_view(&Default::default());
            scene.frame(gpu, Some(&view), (s.config.width, s.config.height), &input);
            s.window.pre_present_notify();
            gpu.queue.present(frame);
        }

        // Stop a wallpaper that would make the whole system crawl.
        self.slow = if now.elapsed() > SLOW { self.slow + 1 } else { 0 };
        if self.slow > 8 {
            eprintln!("stopped: this wallpaper is too heavy for this GPU");
            self.screens.iter_mut().for_each(|s| s.scene = None);
        }
    }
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
            vec![(PhysicalPosition::new(0, 0), PhysicalSize::new(1280, 720), 1.0)]
        } else {
            places(events)
        };
        for place in self.places.clone() {
            if let Err(e) = self.open(events, place) {
                eprintln!("{e}");
                events.exit();
                return;
            }
        }
        self.build_scenes();
        self.last = Instant::now();
        if !self.preview && self.tray.is_none() {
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
        match event {
            WindowEvent::CloseRequested => events.exit(),
            WindowEvent::Resized(_) => self.fit(),
            WindowEvent::Occluded(hidden) => {
                if let Some(s) = self.screens.iter_mut().find(|s| s.window.id() == id) {
                    s.occluded = hidden;
                }
            }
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
            self.reload(false);
            if !self.preview && !self.settings.enabled {
                return events.exit();
            }
            if !self.preview {
                for s in &mut self.screens {
                    s.covered = host::covered(&s.window);
                }
                // Plugged in, unplugged, moved or set to another resolution.
                let now = places(events);
                if now != self.places && !now.is_empty() {
                    self.screens.clear();
                    self.resumed(events);
                }
            }
        }
        if self.power_checked.is_none_or(|t| now - t > Duration::from_secs(60)) {
            self.power_checked = Some(now);
            self.battery = !self.preview && host::on_battery();
        }
        let hidden = self.screens.iter().all(|s| s.occluded || s.covered || s.scene.is_none());
        if self.settings.paused || hidden {
            // Nothing to show: no GPU work, wake only to look for changes.
            self.last = now;
            self.next = now;
            events.set_control_flow(ControlFlow::WaitUntil(now + Duration::from_millis(500)));
            return;
        }
        if now >= self.next {
            self.draw();
            let step = Duration::from_secs_f64(1.0 / self.fps() as f64);
            self.next = (self.next + step).max(Instant::now());
        }
        events.set_control_flow(ControlFlow::WaitUntil(self.next));
    }
}
