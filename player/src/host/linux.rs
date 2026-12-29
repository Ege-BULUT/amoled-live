//! X11, and XWayland on compositors that keep desktop windows at the bottom.
// ponytail: no wlr-layer-shell yet, so Sway and Hyprland need it before they are supported.
use std::sync::OnceLock;
use winit::platform::x11::{WindowAttributesExtX11, WindowType};
use winit::window::{Window, WindowAttributes};
use x11rb::{connection::Connection, protocol::xproto::*, rust_connection::RustConnection};

fn x11() -> Option<&'static (RustConnection, u32)> {
    static X: OnceLock<Option<(RustConnection, u32)>> = OnceLock::new();
    X.get_or_init(|| {
        let (c, screen) = x11rb::connect(None).ok()?;
        let root = c.setup().roots[screen].root;
        Some((c, root))
    })
    .as_ref()
}

fn property(c: &RustConnection, window: u32, name: &str) -> Option<Vec<u32>> {
    let atom = c.intern_atom(true, name.as_bytes()).ok()?.reply().ok()?.atom;
    let reply = c.get_property(false, window, atom, AtomEnum::ANY, 0, 64).ok()?.reply().ok()?;
    Some(reply.value32()?.collect())
}

pub fn attributes(a: WindowAttributes, _: (i32, i32)) -> WindowAttributes {
    a.with_x11_window_type(vec![WindowType::Desktop])
}

/// Compiling a wallpaper leaves freed memory behind. Give it back to the system.
pub fn trim() {
    #[cfg(target_env = "gnu")]
    {
        unsafe extern "C" {
            fn malloc_trim(pad: usize) -> i32;
        }
        // SAFETY: part of glibc, may be called at any time.
        unsafe { malloc_trim(0) };
    }
}

pub fn ready() -> bool {
    true
}

pub fn attach(window: &Window) {
    let _ = window.set_cursor_hittest(false);
}

pub fn pointer(_scale: f64) -> Option<((f64, f64), bool)> {
    let (c, root) = x11()?;
    let p = c.query_pointer(*root).ok()?.reply().ok()?;
    Some(((p.root_x as f64, p.root_y as f64), p.mask.contains(KeyButMask::BUTTON1)))
}

pub fn on_desktop() -> bool {
    let check = || {
        let (c, root) = x11()?;
        let child = c.query_pointer(*root).ok()?.reply().ok()?.child;
        if child == 0 {
            return Some(true);
        }
        let desktop = c.intern_atom(true, b"_NET_WM_WINDOW_TYPE_DESKTOP").ok()?.reply().ok()?.atom;
        Some(property(c, child, "_NET_WM_WINDOW_TYPE").is_some_and(|t| t.contains(&desktop)))
    };
    check().unwrap_or(false)
}

/// The active window is on this monitor and is full screen or maximised both ways.
pub fn covered(window: &Window) -> bool {
    let check = || {
        let (c, root) = x11()?;
        let active = *property(c, *root, "_NET_ACTIVE_WINDOW")?.first()?;
        if active == 0 {
            return None;
        }
        let size = c.get_geometry(active).ok()?.reply().ok()?;
        let at = c.translate_coordinates(active, *root, size.width as i16 / 2, size.height as i16 / 2).ok()?.reply().ok()?;
        let (ours, area) = (window.inner_position().ok()?, window.inner_size());
        let inside = |p: i16, start: i32, length: u32| (start..start + length as i32).contains(&(p as i32));
        if !inside(at.dst_x, ours.x, area.width) || !inside(at.dst_y, ours.y, area.height) {
            return None;
        }
        let state = property(c, active, "_NET_WM_STATE")?;
        let has = |name: &str| {
            c.intern_atom(true, name.as_bytes())
                .ok()
                .and_then(|a| a.reply().ok())
                .is_some_and(|a| state.contains(&a.atom))
        };
        let tall = has("_NET_WM_STATE_MAXIMIZED_VERT");
        Some(has("_NET_WM_STATE_FULLSCREEN") || (tall && has("_NET_WM_STATE_MAXIMIZED_HORZ")))
    };
    check().unwrap_or(false)
}

pub fn on_battery() -> bool {
    let supplies = std::fs::read_dir("/sys/class/power_supply").into_iter().flatten().flatten();
    supplies.into_iter().any(|s| {
        std::fs::read_to_string(s.path().join("status")).is_ok_and(|t| t.trim() == "Discharging")
    })
}
