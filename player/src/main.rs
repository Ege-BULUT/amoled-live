mod app;
mod autostart;
mod config;
mod format;
mod gallery;
mod gpu;
mod lockscreen;
mod media;
mod pack;
mod player;
mod publish;
mod screens;
mod tray;
mod update;

use clap::{Parser, Subcommand};
use format::{Overrides, Wallpaper};
use std::path::PathBuf;

#[derive(Parser)]
#[command(name = "amoled", version, about = "Live wallpapers that keep your pixels off")]
struct Cli {
    #[command(subcommand)]
    command: Option<Command>,
}

#[derive(Subcommand)]
enum Command {
    /// Open the app (also what happens with no command)
    App {
        #[arg(long, hide = true)]
        again: bool,
    },
    /// Install the newest release over this one
    Update,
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
    /// Start a new wallpaper from a small working example
    New {
        id: String,
        #[arg(long)]
        by: String,
        /// Draw characters instead of pixels
        #[arg(long)]
        ascii: bool,
    },
    /// Copy a gallery wallpaper, or a local folder, to make your own version
    Remix {
        /// Gallery id or local folder
        from: String,
        id: String,
        /// The name shown on your remix. No account needed
        #[arg(long)]
        by: String,
    },
    /// Turn an image, GIF or video into an ASCII wallpaper
    Import {
        file: PathBuf,
        id: String,
        #[arg(long)]
        by: String,
        /// Characters along the short side: ASCII canvas size
        #[arg(long, default_value_t = 90)]
        rows: u32,
        /// Longest side of the stored frames in pixels
        #[arg(long, default_value_t = 320, value_parser = clap::value_parser!(u32).range(32..=1024))]
        size: u32,
        #[arg(long, default_value_t = 15, value_parser = clap::value_parser!(u32).range(1..=60))]
        fps: u32,
        #[arg(long, default_value_t = 12.0)]
        seconds: f32,
        /// Keep the picture as pixels
        #[arg(long)]
        pixels: bool,
    },
    /// Download a gallery wallpaper to the local library
    Get { id: String },
    /// Search the gallery
    Search {
        text: Vec<String>,
        /// Only wallpapers with this tag, category or style. Repeat for more
        #[arg(long = "with")]
        include: Vec<String>,
        /// Hide wallpapers with this tag, category or style. Repeat for more
        #[arg(long = "without")]
        exclude: Vec<String>,
        #[arg(long)]
        json: bool,
    },
    /// Send a wallpaper to the public gallery: remixes need no account, originals need GitHub
    Publish {
        dir: PathBuf,
        /// Do not ask before sending
        #[arg(long)]
        yes: bool,
    },
    /// Write a wallpaper folder as one .amoled file
    Pack { dir: PathBuf, out: PathBuf },
    /// Build the gallery: packages, posters and the signed index (used by CI)
    Index {
        #[arg(default_value = "wallpapers")]
        source: PathBuf,
        #[arg(short, long, default_value = "dist")]
        out: PathBuf,
        #[arg(long)]
        likes: Option<PathBuf>,
    },
    /// Create a signing key pair for a gallery
    Keygen {
        /// File for the private key. The public key is printed
        secret: PathBuf,
    },
    /// Freeze the desktop wallpaper
    Pause,
    /// Continue after a pause
    Resume,
    /// Show the wallpaper after every login: on or off
    Autostart {
        #[arg(value_parser = ["on", "off"])]
        state: String,
    },
    /// Play the wallpaper on the lock screen too: on or off (macOS and Windows)
    Lockscreen {
        #[arg(value_parser = ["on", "off"])]
        state: String,
    },
    /// Draw the desktop wallpaper until stopped
    Run,
    /// Fill every screen with the lock screen's wallpaper until a key or the mouse moves
    #[command(hide = true)]
    Saver,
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
    config::own(); // before anything can move it
    // Windows starts a screen saver as `amoled-live.scr /s`. /p and /c, a small preview and a settings window, show nothing.
    if config::own().extension().is_some_and(|e| e.eq_ignore_ascii_case("scr")) {
        // It lies in the settings folder. SAFETY: no other thread runs yet.
        unsafe { std::env::set_var("AMOLED_HOME", config::own().parent().unwrap()) };
        if std::env::args().nth(1).is_some_and(|a| a.to_lowercase().starts_with("/s")) {
            _ = player::run(player::Source::Saver).inspect_err(|e| eprintln!("error: {e}"));
        }
        return;
    }
    let result = match Cli::parse().command.unwrap_or(Command::App { again: false }) {
        Command::App { again } => app::run(again),
        Command::Update => update::run().map(|found| match found {
            update::Found::Current => println!("{} is the newest version", update::VERSION),
            update::Found::Installed(v) => println!("{v} is installed. It runs after the next start"),
            update::Found::Manual(v) => println!("{v} is out: https://github.com/Ege-BULUT/amoled-live/releases/latest"),
        }),
        Command::Check { dir } => check(&dir),
        Command::Render(args) => render(args),
        Command::Preview { dir } => player::run(player::Source::Preview(dir)),
        Command::Set { dir, rows, params } => set(&dir, rows, &params).and_then(|_| lockscreen::refresh()),
        Command::Tune { params } => tune(&params).and_then(|_| lockscreen::refresh()),
        Command::New { id, by, ascii } => new(&id, &by, ascii),
        Command::Remix { from, id, by } => remix(&from, &id, &by),
        Command::Import { file, id, by, rows, size, fps, seconds, pixels } => media::import(&file, size, fps, seconds)
            .and_then(|bytes| import(bytes, &file, &id, &by, (!pixels).then_some(rows), fps)),
        Command::Get { id } => gallery::install(&id).map(|dir| println!("{}", dir.display())),
        Command::Search { text, include, exclude, json } => search(&text.join(" "), &include, &exclude, json),
        Command::Publish { dir, yes } => publish::run(&dir, yes),
        Command::Pack { dir, out } => format::read_folder(&dir)
            .and_then(|f| pack::pack(&f))
            .and_then(|bytes| std::fs::write(&out, bytes).map_err(|e| format!("{}: {e}", out.display()))),
        Command::Index { source, out, likes } => {
            gallery::build(&source, &out, likes.as_deref(), std::env::var("AMOLED_SIGNING_KEY").ok())
        }
        Command::Keygen { secret } => keygen(&secret),
        Command::Pause => config::edit(|c| c.paused = true),
        Command::Resume => config::edit(|c| c.paused = false),
        Command::Autostart { state } => autostart::set(state == "on"),
        Command::Lockscreen { state } => lockscreen::set(state == "on"),
        Command::Run => player::run(player::Source::Config),
        Command::Saver => player::run(player::Source::Saver),
    };
    if let Err(e) = result {
        eprintln!("error: {e}");
        std::process::exit(1);
    }
}

fn set(dir: &std::path::Path, rows: Option<u32>, params: &[String]) -> Result<(), String> {
    if rows.is_some_and(|r| !format::ROWS.contains(&r)) {
        return Err("rows must be 24-200".into());
    }
    let w = Wallpaper::load(dir)?;
    w.compile(w.main_pass(rows.or(w.manifest.rows)))?;
    let params = parse_params(&w, params)?;
    let dir = std::fs::canonicalize(dir).map_err(|e| e.to_string())?;
    config::edit(|c| {
        c.wallpaper = Some(dir);
        c.params = params;
        c.rows = rows;
        c.paused = false;
        c.enabled = true;
    })?;
    println!("{} is set. `amoled run` shows it if the player is not running yet.", w.manifest.title);
    Ok(())
}

fn save_new(id: &str, files: format::Files) -> Result<(), String> {
    let dir = PathBuf::from(id);
    if dir.exists() {
        return Err(format!("{id} already exists here"));
    }
    Wallpaper::from_files(&files)?;
    pack::write_folder(&files, &dir)?;
    println!("{id}/ is ready.\n  amoled preview {id}   see it, reloads on save\n  amoled check {id}     validate and measure");
    Ok(())
}

fn manifest(value: serde_json::Value) -> Vec<u8> {
    (serde_json::to_string_pretty(&value).unwrap() + "\n").into_bytes()
}

fn new(id: &str, by: &str, ascii: bool) -> Result<(), String> {
    let mut m = serde_json::json!({
        "format": 1, "id": id, "title": id.replace('-', " "), "author": by,
        "description": "Describe what moves and what it reacts to.",
        "categories": [if ascii { "ascii-art" } else { "abstract" }], "styles": ["minimal"], "tags": [],
        "license": "CC-BY-4.0", "draws": if ascii { "cells" } else { "pixels" }, "fps": 30,
        "params": [
            {"name": "tint", "label": "Tint", "type": "color", "default": "#7aa2ff"},
            {"name": "speed", "label": "Speed", "type": "float", "default": 0.4, "min": 0.0, "max": 2.0}
        ]
    });
    if ascii {
        m["rows"] = 80.into();
    }
    let shader = if ascii { include_str!("../runtime/new_cells.glsl") } else { include_str!("../runtime/new_pixels.glsl") };
    save_new(id, [("wallpaper.json".into(), manifest(m)), ("shader.glsl".into(), shader.into())].into())
}

fn remix(from: &str, id: &str, by: &str) -> Result<(), String> {
    let local = PathBuf::from(from);
    let dir = if local.join("wallpaper.json").exists() { local } else { gallery::install(from)? };
    let mut files = format::read_folder(&dir)?;
    let mut m: serde_json::Value = serde_json::from_slice(&files["wallpaper.json"]).map_err(|e| e.to_string())?;
    m["remixOf"] = m["id"].take();
    m["id"] = id.into();
    m["author"] = by.into();
    m["title"] = format!("{} remix", m["title"].as_str().unwrap_or("")).into();
    files.insert("wallpaper.json".into(), manifest(m));
    save_new(id, files)
}

fn import(media: Vec<u8>, file: &std::path::Path, id: &str, by: &str, rows: Option<u32>, fps: u32) -> Result<(), String> {
    let name = file.file_stem().map(|s| s.to_string_lossy().into_owned()).unwrap_or_default();
    println!("Only publish pictures you made or have the rights to.");
    save_new(id, imported(media, id, &name, by, rows, fps))
}

/// The files of a wallpaper that shows `media`, with sliders for its look.
fn imported(media: Vec<u8>, id: &str, title: &str, by: &str, rows: Option<u32>, fps: u32) -> format::Files {
    let title: String = title.chars().filter(|c| !c.is_control()).take(60).collect();
    let slider = |name: &str, label: &str, default: f32, max: f32| {
        serde_json::json!({"name": name, "label": label, "type": "float", "default": default, "min": 0.0, "max": max})
    };
    let mut m = serde_json::json!({
        "format": 1, "id": id, "title": title, "author": by, "description": "Made from a picture.",
        "categories": ["ascii-art"], "styles": ["minimal"], "tags": ["imported"], "license": "CC-BY-4.0",
        "draws": "pixels", "fps": fps.clamp(1, 30), "scale": 1.0,
        "params": [
            slider("gain", "Brightness", 1.0, 3.0), slider("contrast", "Contrast", 1.15, 3.0),
            slider("color", "Colour", 1.0, 2.0), slider("black", "Black point", 0.08, 0.6)
        ]
    });
    if let Some(rows) = rows {
        m["rows"] = rows.into();
    }
    [
        ("wallpaper.json".into(), manifest(m)),
        ("shader.glsl".into(), include_str!("../runtime/new_media.glsl").into()),
        ("media.bin".into(), media),
    ]
    .into()
}

fn search(text: &str, include: &[String], exclude: &[String], json: bool) -> Result<(), String> {
    let words: Vec<String> = text.to_lowercase().split_whitespace().map(String::from).collect();
    let (index, ..) = gallery::index()?;
    let labels = |w: &gallery::Entry| -> Vec<String> {
        ["categories", "styles", "tags"]
            .iter()
            .flat_map(|f| w.manifest[f].as_array().into_iter().flatten())
            .filter_map(|v| v.as_str().map(String::from))
            .collect()
    };
    let mut found: Vec<_> = index
        .wallpapers
        .iter()
        .filter(|w| {
            let labels = labels(w);
            let hay = format!("{} {} {} {} {}", w.text("id"), w.text("title"), w.text("author"), w.text("description"), labels.join(" ")).to_lowercase();
            words.iter().all(|word| hay.contains(word))
                && include.iter().all(|l| labels.contains(l))
                && !exclude.iter().any(|l| labels.contains(l))
        })
        .collect();
    found.sort_by_key(|w| std::cmp::Reverse((w.likes.all, w.created)));
    if json {
        println!("{}", serde_json::to_string_pretty(&found).unwrap());
    } else {
        for w in &found {
            println!("{:<24} {:<28} {}  [{}]", w.text("id"), w.text("title"), w.text("author"), labels(w).join(", "));
        }
    }
    Ok(())
}

fn keygen(path: &std::path::Path) -> Result<(), String> {
    use std::io::Write;
    let (secret, public) = pack::generate_key()?;
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    std::os::unix::fs::OpenOptionsExt::mode(&mut options, 0o600);
    let mut file = options.open(path).map_err(|e| format!("{}: {e}", path.display()))?;
    file.write_all(secret.as_bytes()).map_err(|e| e.to_string())?;
    println!("{public}");
    Ok(())
}

fn tune(params: &[String]) -> Result<(), String> {
    let dir = config::load().wallpaper.ok_or("no wallpaper is set")?;
    let new = parse_params(&Wallpaper::load(&dir)?, params)?;
    config::edit(|c| c.params.extend(new))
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
    passes.extend((w.manifest.glow > 0.0).then_some(format::Pass::Glow));
    passes.extend(w.state.as_ref().map(|_| format::Pass::State));
    for pass in passes {
        w.to_gles(pass)?;
    }
    let screen = gpu::Offscreen::new((1920, 1080))?;
    let mut scene = gpu::Scene::new(&screen.gpu, &w, None, &Overrides::new(), gpu::Offscreen::FORMAT)?;
    let dt = 1.0 / w.manifest.fps as f32;
    let mut input = gpu::Input { dt, pointer: [9.0; 2], click_age: 1e6, ..Default::default() };
    let warm = (6.0 / dt) as u32;
    // The fastest batch: the slower ones measure what else this computer is doing.
    let (mut ms, mut start) = (f32::MAX, std::time::Instant::now());
    for i in 0..warm {
        input.time = i as f32 * dt;
        screen.draw(&mut scene, &input, true);
        if i % 8 == 7 {
            screen.wait();
            ms = ms.min(start.elapsed().as_secs_f32() * 1000.0 / 8.0);
            start = std::time::Instant::now();
        }
    }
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
