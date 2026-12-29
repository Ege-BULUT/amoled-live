mod config;
mod format;
mod gpu;
mod media;
mod pack;
mod player;

use clap::{Parser, Subcommand};
use format::{Overrides, Wallpaper};
use std::path::PathBuf;

#[derive(Parser)]
#[command(name = "amoled", version, about = "Live wallpapers that keep your pixels off")]
struct Cli {
    #[command(subcommand)]
    command: Command,
}

#[derive(Subcommand)]
enum Command {
    /// Validate a wallpaper folder, compile it for every platform and measure it
    Check { dir: PathBuf },
    /// Render still frames to a PNG contact sheet
    Render(Render),
    /// Open a wallpaper folder in a window and reload it on every save
    Preview { dir: PathBuf },
    /// Use a wallpaper folder as the desktop wallpaper
    Set {
        dir: PathBuf,
        /// Characters along the short side: ASCII canvas size
        #[arg(long)]
        rows: Option<u32>,
        #[arg(long = "set", value_name = "NAME=VALUE")]
        params: Vec<String>,
    },
    /// Change parameters of the wallpaper on the desktop while it runs
    Tune { params: Vec<String> },
    /// Freeze or continue the desktop wallpaper
    Pause,
    Resume,
    /// Draw the desktop wallpaper until stopped
    Run,
}

#[derive(clap::Args)]
struct Render {
    dir: PathBuf,
    #[arg(short, long, default_value = "preview.png")]
    out: PathBuf,
    /// Seconds to capture, for example 2,5,9
    #[arg(short, long, value_delimiter = ',', default_values_t = [4.0])]
    times: Vec<f32>,
    #[arg(short, long, default_value = "1920x1080", value_parser = parse_size)]
    size: (u32, u32),
    /// Characters along the short side: ASCII canvas size
    #[arg(long)]
    rows: Option<u32>,
    /// Pointer as x,y@seconds in shader coordinates. Repeat to move it along a path
    #[arg(long = "pointer", value_parser = parse_click, allow_hyphen_values = true)]
    path: Vec<([f32; 2], f32)>,
    /// Click as x,y@seconds. Repeat for more clicks
    #[arg(long = "click", value_parser = parse_click, allow_hyphen_values = true)]
    clicks: Vec<([f32; 2], f32)>,
    /// Parameter as name=value. Repeat for more
    #[arg(long = "set", value_name = "NAME=VALUE")]
    params: Vec<String>,
}

fn parse_size(s: &str) -> Result<(u32, u32), String> {
    let (w, h) = s.split_once('x').ok_or("use WIDTHxHEIGHT")?;
    let side = |v: &str| v.parse().ok().filter(|n| (16..=8192).contains(n)).ok_or("sides must be 16-8192");
    Ok((side(w)?, side(h)?))
}
fn parse_point(s: &str) -> Result<[f32; 2], String> {
    let (x, y) = s.split_once(',').ok_or("use x,y")?;
    let n = |v: &str| v.trim().parse::<f32>().map_err(|e| e.to_string());
    Ok([n(x)?, n(y)?])
}
fn parse_click(s: &str) -> Result<([f32; 2], f32), String> {
    let (point, time) = s.split_once('@').unwrap_or((s, "0"));
    Ok((parse_point(point)?, time.parse::<f32>().map_err(|e| e.to_string())?))
}
fn parse_params(w: &Wallpaper, pairs: &[String]) -> Result<Overrides, String> {
    pairs
        .iter()
        .map(|pair| {
            let (name, value) = pair.split_once('=').ok_or(format!("'{pair}': use name=value"))?;
            let param = w.manifest.params.iter().find(|p| p.name == name);
            let known = || w.manifest.params.iter().map(|p| p.name.as_str()).collect::<Vec<_>>().join(", ");
            let param = param.ok_or_else(|| format!("no parameter '{name}'. Available: {}", known()))?;
            Ok((name.to_string(), param.parse(value)?))
        })
        .collect()
}

fn main() {
    let result = match Cli::parse().command {
        Command::Check { dir } => check(&dir),
        Command::Render(args) => render(args),
        Command::Preview { dir } => player::run(player::Source::Preview(dir)),
        Command::Set { dir, rows, params } => set(&dir, rows, &params),
        Command::Tune { params } => tune(&params),
        Command::Pause => edit_config(|c| c.paused = true),
        Command::Resume => edit_config(|c| c.paused = false),
        Command::Run => player::run(player::Source::Config),
    };
    if let Err(e) = result {
        eprintln!("error: {e}");
        std::process::exit(1);
    }
}

fn edit_config(change: impl FnOnce(&mut config::Config)) -> Result<(), String> {
    let mut c = config::load();
    change(&mut c);
    config::save(&c)
}

fn set(dir: &std::path::Path, rows: Option<u32>, params: &[String]) -> Result<(), String> {
    if rows.is_some_and(|r| !format::ROWS.contains(&r)) {
        return Err("rows must be 24-200".into());
    }
    let w = Wallpaper::load(dir)?;
    w.compile(w.main_pass(rows.or(w.manifest.rows)))?;
    let params = parse_params(&w, params)?;
    let dir = std::fs::canonicalize(dir).map_err(|e| e.to_string())?;
    edit_config(|c| {
        c.wallpaper = Some(dir);
        c.params = params;
        c.rows = rows;
        c.paused = false;
    })?;
    println!("{} is set. `amoled run` shows it if the player is not running yet.", w.manifest.title);
    Ok(())
}

fn tune(params: &[String]) -> Result<(), String> {
    let dir = config::load().wallpaper.ok_or("no wallpaper is set")?;
    let new = parse_params(&Wallpaper::load(&dir)?, params)?;
    edit_config(|c| c.params.extend(new))
}

/// Seconds east of UTC.
fn local_offset() -> i64 {
    // ponytail: read once at start, so a daylight-saving change shows after a restart.
    #[cfg(unix)]
    if let Ok(out) = std::process::Command::new("date").arg("+%z").output()
        && let Ok(n) = String::from_utf8_lossy(&out.stdout).trim().parse::<i64>()
    {
        return n.signum() * (n.abs() / 100 * 3600 + n.abs() % 100 * 60);
    }
    #[cfg(windows)]
    unsafe {
        use windows_sys::Win32::System::Time::*;
        let mut z: TIME_ZONE_INFORMATION = std::mem::zeroed();
        let mode = GetTimeZoneInformation(&mut z);
        let extra = if mode == 2 /* TIME_ZONE_ID_DAYLIGHT */ { z.DaylightBias } else { z.StandardBias };
        return -((z.Bias + extra) as i64) * 60;
    }
    #[allow(unreachable_code)]
    0
}

fn check(dir: &std::path::Path) -> Result<(), String> {
    let w = Wallpaper::load(dir)?;
    let mut passes = vec![w.main_pass(w.manifest.rows), format::Pass::Glyph];
    passes.extend(w.state.as_ref().map(|_| format::Pass::State));
    for pass in passes {
        w.to_gles(pass)?;
    }
    let screen = gpu::Offscreen::new((1920, 1080))?;
    let mut scene = gpu::Scene::new(&screen.gpu, &w, None, &Overrides::new(), gpu::Offscreen::FORMAT)?;
    let dt = 1.0 / w.manifest.fps as f32;
    let mut input = gpu::Input { dt, pointer: [9.0; 2], click_age: 1e6, ..Default::default() };
    let warm = (6.0 / dt) as u32;
    let start = std::time::Instant::now();
    for i in 0..warm {
        input.time = i as f32 * dt;
        screen.draw(&mut scene, &input, true);
        if i % 8 == 7 {
            screen.wait();
        }
    }
    screen.wait();
    let ms = start.elapsed().as_secs_f32() * 1000.0 / warm as f32;
    let image = screen.read()?;
    let off = image.pixels().filter(|p| p.0[..3] == [0, 0, 0]).count() as f32 / image.pixels().len() as f32;
    println!("ok  {}  {ms:.2} ms/frame at 1080p  {:.0}% of pixels off", w.manifest.id, off * 100.0);
    Ok(())
}

/// Position on a timed path. Far off screen while there is none.
fn along(path: &[([f32; 2], f32)], time: f32) -> [f32; 2] {
    let next = path.partition_point(|p| p.1 <= time);
    match (next.checked_sub(1).map(|i| path[i]), path.get(next)) {
        (Some((a, t0)), Some((b, t1))) => {
            let k = (time - t0) / (t1 - t0);
            [a[0] + (b[0] - a[0]) * k, a[1] + (b[1] - a[1]) * k]
        }
        (Some((a, _)), None) => a,
        _ => [9.0; 2],
    }
}

fn render(mut args: Render) -> Result<(), String> {
    let w = Wallpaper::load(&args.dir)?;
    let overrides = parse_params(&w, &args.params)?;
    let screen = gpu::Offscreen::new(args.size)?;
    let mut scene = gpu::Scene::new(&screen.gpu, &w, args.rows, &overrides, gpu::Offscreen::FORMAT)?;
    let dt = 1.0 / w.manifest.fps as f32;
    let mut times = std::mem::take(&mut args.times);
    times.sort_by(f32::total_cmp);
    args.path.sort_by(|a, b| a.1.total_cmp(&b.1));
    let at = |time: f32| {
        let click = args.clicks.iter().filter(|c| c.1 <= time).max_by(|a, b| a.1.total_cmp(&b.1));
        gpu::Input {
            time,
            day: 0.5,
            dt,
            pointer: along(&args.path, time),
            down: click.is_some_and(|c| time - c.1 < 0.15),
            click: click.map_or([0.0; 2], |c| c.0),
            click_age: click.map_or(1e6, |c| time - c.1),
        }
    };
    let columns = (times.len() as f32).sqrt().ceil() as u32;
    let lines = (times.len() as u32).div_ceil(columns);
    let mut sheet = image::RgbaImage::new(columns * args.size.0, lines * args.size.1);
    let mut step = 0u32;
    for (i, time) in times.iter().enumerate() {
        while scene.has_memory() && (step as f32) * dt < *time {
            screen.draw(&mut scene, &at(step as f32 * dt), false);
            step += 1;
            if step % 64 == 0 {
                screen.wait();
            }
        }
        screen.draw(&mut scene, &at(*time), true);
        let (x, y) = (i as u32 % columns * args.size.0, i as u32 / columns * args.size.1);
        image::imageops::replace(&mut sheet, &screen.read()?, x as i64, y as i64);
    }
    image::DynamicImage::ImageRgba8(sheet).to_rgb8().save(&args.out).map_err(|e| e.to_string())?;
    println!("{}", args.out.display());
    Ok(())
}
