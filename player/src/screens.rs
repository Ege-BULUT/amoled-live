//! The monitors, and how one wallpaper is laid over several of them.
use serde::Serialize;
use winit::event_loop::ActiveEventLoop;

#[derive(Clone, Debug, PartialEq, Serialize)]
pub struct Place {
    /// Stays the same between runs, so a wallpaper can be tied to it.
    pub name: String,
    /// Physical pixels.
    pub position: (i32, i32),
    pub size: (u32, u32),
    pub scale: f64,
}

impl Place {
    /// x, y, width, height on the desktop all monitors share: points on a Mac, where
    /// every screen has its own pixel size, and pixels elsewhere.
    pub fn rect(&self) -> [f64; 4] {
        let s = if cfg!(target_os = "macos") { self.scale } else { 1.0 };
        [self.position.0 as f64 / s, self.position.1 as f64 / s, self.size.0 as f64 / s, self.size.1 as f64 / s]
    }
}

/// From left to right. Two monitors of the same model get different names.
pub fn places(events: &ActiveEventLoop) -> Vec<Place> {
    let mut list: Vec<Place> = events
        .available_monitors()
        .map(|m| Place {
            name: m.name().unwrap_or("Monitor".into()),
            position: m.position().into(),
            size: m.size().into(),
            scale: m.scale_factor(),
        })
        .filter(|p| p.size.0 > 0 && p.size.1 > 0)
        .collect();
    list.sort_by(|a, b| a.rect().partial_cmp(&b.rect()).unwrap_or(std::cmp::Ordering::Equal));
    let models: Vec<String> = list.iter().map(|p| p.name.clone()).collect();
    for (i, place) in list.iter_mut().enumerate() {
        let before = models[..i].iter().filter(|m| **m == models[i]).count();
        if before > 0 {
            place.name += &format!(" ({})", before + 1);
        }
    }
    list
}

/// The picture a screen shows a part of: its size, and where the screen starts in it,
/// both in this screen's own pixels.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Canvas {
    pub size: (u32, u32),
    pub offset: [f32; 2],
}

/// `spread`: all screens that share the picture, this one included.
pub fn canvas(place: &Place, spread: &[Place]) -> Canvas {
    let own = place.rect();
    let density = place.size.0 as f64 / own[2];
    let edge = |pick: fn([f64; 4]) -> f64, better: fn(f64, f64) -> f64| {
        spread.iter().map(|p| pick(p.rect())).fold(pick(own), better)
    };
    let (left, top) = (edge(|r| r[0], f64::min), edge(|r| r[1], f64::min));
    let (right, bottom) = (edge(|r| r[0] + r[2], f64::max), edge(|r| r[1] + r[3], f64::max));
    let px = |length: f64| (length * density).round();
    Canvas {
        size: (px(right - left) as u32, px(bottom - top) as u32),
        offset: [px(own[0] - left) as f32, px(own[1] - top) as f32],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Where a pixel of a screen lands in the shader's `uv`, as in prelude.glsl.
    fn uv(c: Canvas, x: f32, y: f32) -> [f32; 2] {
        let (w, h) = (c.size.0 as f32, c.size.1 as f32);
        [((x + c.offset[0]) * 2.0 - w) / w.min(h), (h - (y + c.offset[1]) * 2.0) / w.min(h)]
    }

    #[test]
    fn a_picture_continues_across_the_edge_between_screens() {
        // A Retina screen next to a normal one, as winit reports them on a Mac.
        let s = if cfg!(target_os = "macos") { 2 } else { 1 };
        let place = |name: &str, position, size, scale| Place { name: name.into(), position, size, scale };
        let a = place("a", (0, 0), (1440 * s, 900 * s), s as f64);
        let b = place("b", (1440, 0), (1920, 1080), 1.0);
        let c = place("c", (3360, 0), (1920, 1080), 1.0);
        // Each screen by its own scale: with that of the main one, b would be 960 x 540.
        assert_eq!((a.rect(), b.rect()), ([0.0, 0.0, 1440.0, 900.0], [1440.0, 0.0, 1920.0, 1080.0]));
        let all = [a.clone(), b.clone(), c.clone()];
        let near = |p: [f32; 2], q: [f32; 2]| (p[0] - q[0]).abs() < 0.002 && (p[1] - q[1]).abs() < 0.002;
        let (ca, cb, cc) = (canvas(&a, &all), canvas(&b, &all), canvas(&c, &all));
        assert!(near(uv(ca, a.size.0 as f32, 500.0 * s as f32), uv(cb, 0.0, 500.0)));
        assert!(near(uv(cb, 1920.0, 700.0), uv(cc, 0.0, 700.0)));
        assert_eq!(cb.size, (5280, 1080));
        assert_eq!(canvas(&a, std::slice::from_ref(&a)), Canvas { size: a.size, offset: [0.0; 2] });
    }
}
