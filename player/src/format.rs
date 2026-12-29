//! The wallpaper source folder. A wallpaper is data plus GPU shaders: it cannot
//! read files, open connections or run code on the CPU.
//!
//! - `wallpaper.json`  required, see `Manifest`
//! - `shader.glsl`     required, `vec3 wallpaper(vec2 uv)` or `vec4 cell(vec2 uv)`
//! - `state.glsl`      optional, `vec4 state(int x, int y)`: memory between frames
//! - `common.glsl`     optional, shared by both shaders
//! - `art.txt`         optional, printable ASCII read with `art(col, row)`
//! - `media.bin`       optional, imported image or video read with `media(uv)`
//! - `layer0.png`..3   optional, cut-outs read with `layer(i, uv)`
use serde::{Deserialize, Serialize};
use crate::media::Media;
use std::{collections::BTreeMap, fs, path::Path, sync::Arc};

/// Everything a wallpaper folder may contain. Other files are refused.
pub const FILES: &[&str] = &[
    "wallpaper.json", "shader.glsl", "state.glsl", "common.glsl", "art.txt", "media.bin",
    "layer0.png", "layer1.png", "layer2.png", "layer3.png",
];

pub const MAX_PARAMS: usize = 16;
const MAX_SHADER_BYTES: usize = 64 * 1024;
pub const ROWS: std::ops::RangeInclusive<u32> = 24..=200;
const PRELUDE: &str = include_str!("../runtime/prelude.glsl");
const AUTHOR: &str = include_str!("../runtime/author.glsl");
const RAMP: &str = include_str!("../runtime/ramp.glsl");
const LIB: &str = include_str!("../runtime/lib.glsl");

pub const CATEGORIES: &[&str] = &[
    "ascii-art", "abstract", "space", "nature", "geometric", "fluid", "retro", "typographic", "data", "organic",
];
pub const STYLES: &[&str] = &[
    "minimal", "neon", "monochrome", "cinematic", "glitch", "soft", "technical", "psychedelic",
];

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase", deny_unknown_fields)]
pub struct Manifest {
    pub format: u32,
    pub id: String,
    pub title: String,
    pub author: String,
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub remix_of: Option<String>,
    pub description: String,
    pub categories: Vec<String>,
    pub styles: Vec<String>,
    #[serde(default)]
    pub tags: Vec<String>,
    pub license: String,
    #[serde(default)]
    pub draws: Draws,
    /// Characters along the short side of the screen. Required for `cells`;
    /// on a `pixels` wallpaper it turns the ASCII conversion on.
    #[serde(default, skip_serializing_if = "Option::is_none")]
    pub rows: Option<u32>,
    /// How much of a character's colour also fills the cell behind it.
    /// Keep 0 for black wallpapers: every tinted pixel is a pixel that is on.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub paper: f32,
    /// How much light bright characters throw around them. 0 costs nothing.
    #[serde(default, skip_serializing_if = "is_zero")]
    pub glow: f32,
    #[serde(default = "default_fps")]
    pub fps: u32,
    /// Internal render resolution relative to the display.
    #[serde(default = "default_scale")]
    pub scale: f32,
    /// Second shown on the poster in the gallery.
    #[serde(default = "default_poster")]
    pub poster: f32,
    #[serde(default)]
    pub params: Vec<Param>,
}
#[derive(Clone, Copy, Debug, Default, PartialEq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum Draws {
    #[default]
    Pixels,
    Cells,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub enum Pass {
    Pixels,
    Cells,
    Convert,
    State,
    Glow,
    Glyph,
}

fn is_zero(v: &f32) -> bool {
    *v == 0.0
}
fn default_fps() -> u32 {
    30
}
fn default_poster() -> f32 {
    6.0
}
fn default_scale() -> f32 {
    0.75
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct Param {
    pub name: String,
    pub label: String,
    #[serde(flatten)]
    pub kind: Kind,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
#[serde(tag = "type", rename_all = "lowercase")]
pub enum Kind {
    Float { default: f32, min: f32, max: f32 },
    Color { default: String },
    Bool { default: bool },
}

pub type Overrides = BTreeMap<String, serde_json::Value>;

impl Param {
    pub fn default_value(&self) -> serde_json::Value {
        match &self.kind {
            Kind::Float { default, .. } => serde_json::json!(default),
            Kind::Color { default } => serde_json::json!(default),
            Kind::Bool { default } => serde_json::json!(default),
        }
    }

    /// Parse command-line text such as `0.4`, `#ff0044` or `true`.
    pub fn parse(&self, text: &str) -> Result<serde_json::Value, String> {
        let value = match self.kind {
            Kind::Color { .. } => serde_json::json!(text),
            _ => serde_json::from_str(text).map_err(|_| format!("{}: cannot read '{text}'", self.name))?,
        };
        self.pack(&value).map(|_| value)
    }

    fn pack(&self, value: &serde_json::Value) -> Result<[f32; 4], String> {
        let bad = |want: &str| format!("{}: expected {want}, got {value}", self.name);
        match &self.kind {
            Kind::Float { min, max, .. } => {
                let v = value.as_f64().ok_or_else(|| bad("a number"))? as f32;
                if v < *min || v > *max {
                    return Err(bad(&format!("{min}..{max}")));
                }
                Ok([v, 0.0, 0.0, 0.0])
            }
            Kind::Bool { .. } => {
                let v = value.as_bool().ok_or_else(|| bad("true or false"))?;
                Ok([v as u8 as f32, 0.0, 0.0, 0.0])
            }
            Kind::Color { .. } => {
                let hex = value.as_str().and_then(|s| s.strip_prefix('#'));
                let hex = hex.filter(|h| h.len() == 6 && h.bytes().all(|b| b.is_ascii_hexdigit()));
                let n = u32::from_str_radix(hex.ok_or_else(|| bad("#rrggbb"))?, 16).unwrap();
                let channel = |shift: u32| ((n >> shift) & 255) as f32 / 255.0;
                Ok([channel(16), channel(8), channel(0), 1.0])
            }
        }
    }
}

#[derive(Clone)]
pub struct Wallpaper {
    pub manifest: Manifest,
    pub shader: String,
    pub state: Option<String>,
    pub common: String,
    pub art: String,
    pub media: Option<Arc<Media>>,
}

impl Wallpaper {
    pub fn load(dir: &Path) -> Result<Self, String> {
        Self::from_files(&read_folder(dir)?)
    }

    pub fn from_files(files: &Files) -> Result<Self, String> {
        let optional = |name: &str| match files.get(name) {
            Some(bytes) => String::from_utf8(bytes.clone()).map(Some).map_err(|_| format!("{name}: not UTF-8")),
            None => Ok(None),
        };
        let read = |name: &str| optional(name)?.ok_or(format!("{name} is missing"));
        let manifest = serde_json::from_str(&read("wallpaper.json")?)
            .map_err(|e| format!("wallpaper.json: {e}"))?;
        let wallpaper = Self {
            manifest,
            shader: read("shader.glsl")?,
            state: optional("state.glsl")?,
            common: optional("common.glsl")?.unwrap_or_default(),
            art: optional("art.txt")?.unwrap_or_default(),
            media: Media::from_files(files)?.map(Arc::new),
        };
        wallpaper.validate()?;
        Ok(wallpaper)
    }

    /// `art.txt` as a rectangle of character codes: width, height, bytes.
    pub fn art_grid(&self) -> (u32, u32, Vec<u8>) {
        let lines: Vec<&str> = self.art.lines().collect();
        let width = lines.iter().map(|l| l.len()).max().unwrap_or(0).max(1);
        let mut out = Vec::with_capacity(width * lines.len().max(1));
        for line in &lines {
            out.extend(line.bytes());
            out.resize(out.len() + width - line.len(), b' ');
        }
        if out.is_empty() {
            out.push(b' ');
        }
        (width as u32, lines.len().max(1) as u32, out)
    }

    /// The pass that turns `shader.glsl` into an image.
    pub fn main_pass(&self, rows: Option<u32>) -> Pass {
        match (self.manifest.draws, rows) {
            (Draws::Cells, _) => Pass::Cells,
            (Draws::Pixels, Some(_)) => Pass::Convert,
            (Draws::Pixels, None) => Pass::Pixels,
        }
    }

    pub fn validate(&self) -> Result<(), String> {
        let m = &self.manifest;
        let mut errors = Vec::new();
        let mut need = |ok: bool, message: String| {
            if !ok {
                errors.push(message)
            }
        };
        let text = |s: &str, max: usize| {
            !s.trim().is_empty() && s.chars().count() <= max && !s.chars().any(char::is_control)
        };
        need(m.format == 1, "format must be 1".into());
        need(is_slug(&m.id), "id must be 3-48 characters of a-z, 0-9 and single hyphens".into());
        need(text(&m.title, 60), "title must be 1-60 characters on one line".into());
        need(text(&m.author, 40), "author must be 1-40 characters on one line".into());
        need(text(&m.description, 280), "description must be 1-280 characters on one line".into());
        if let Some(parent) = &m.remix_of {
            need(is_slug(parent) && *parent != m.id, "remixOf must be another wallpaper's id".into());
        }
        for (field, values, allowed) in
            [("categories", &m.categories, CATEGORIES), ("styles", &m.styles, STYLES)]
        {
            need((1..=3).contains(&values.len()), format!("{field}: pick 1 to 3"));
            for v in values {
                need(allowed.contains(&v.as_str()), format!("{field}: '{v}' is not one of {}", allowed.join(", ")));
            }
        }
        need(m.tags.len() <= 12 && m.tags.iter().all(|t| t.len() <= 24 && is_word(t)),
            "tags: at most 12, each a-z, 0-9 and hyphens, up to 24 characters".into());
        need(["CC0-1.0", "CC-BY-4.0", "CC-BY-SA-4.0"].contains(&m.license.as_str()),
            "license must be CC0-1.0, CC-BY-4.0 or CC-BY-SA-4.0, so that remixes stay legal".into());
        need((1..=60).contains(&m.fps), "fps must be 1-60".into());
        need((1.0..=120.0).contains(&m.poster), "poster must be 1-120 seconds".into());
        need((0.25..=1.0).contains(&m.scale), "scale must be 0.25-1.0".into());
        need(m.params.len() <= MAX_PARAMS, format!("at most {MAX_PARAMS} params"));
        for (i, p) in m.params.iter().enumerate() {
            let ident = p.name.starts_with(|c: char| c.is_ascii_lowercase())
                && p.name.len() <= 24
                && p.name.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit() || b == b'_')
                && !p.name.contains("__");
            need(ident, format!("param '{}': use lower_snake_case", p.name));
            need(m.params[..i].iter().all(|q| q.name != p.name), format!("param '{}' appears twice", p.name));
            need(text(&p.label, 32), format!("param '{}': label must be 1-32 characters", p.name));
            if let Err(e) = p.pack(&p.default_value()) {
                need(false, format!("param default {e}"));
            }
        }
        need((0.0..=0.6).contains(&m.paper), "paper must be 0-0.6".into());
        need((0.0..=1.5).contains(&m.glow), "glow must be 0-1.5".into());
        need(m.rows.is_none_or(|r| ROWS.contains(&r)), "rows must be 24-200".into());
        need(m.draws == Draws::Pixels || m.rows.is_some(), "a wallpaper that draws cells needs rows".into());
        for (name, code) in [
            ("shader.glsl", self.shader.as_str()),
            ("state.glsl", self.state.as_deref().unwrap_or("")),
            ("common.glsl", self.common.as_str()),
        ] {
            need(code.len() <= MAX_SHADER_BYTES, format!("{name} is over 64 KiB"));
            need(!reserved(code) && !code.contains('#'),
                format!("{name}: names starting with al_ and # directives are reserved, use const instead"));
        }
        let art_ok = self.art.lines().count() <= 512
            && self.art.lines().all(|l| l.len() <= 512 && l.bytes().all(|b| (32..127).contains(&b)));
        need(art_ok, "art.txt: printable ASCII only, at most 512 x 512 characters, no tabs".into());
        if errors.is_empty() { Ok(()) } else { Err(errors.join("\n")) }
    }

    /// Values for the `P` uniform array.
    pub fn uniforms(&self, overrides: &Overrides) -> Result<[[f32; 4]; MAX_PARAMS], String> {
        let mut out = [[0.0; 4]; MAX_PARAMS];
        for (slot, p) in out.iter_mut().zip(&self.manifest.params) {
            *slot = p.pack(overrides.get(&p.name).unwrap_or(&p.default_value()))?;
        }
        Ok(out)
    }

    /// Assembled source, plus the first line of each part for error messages.
    fn source(&self, pass: Pass) -> (String, Vec<(usize, &'static str)>) {
        let mut out = PRELUDE.to_string();
        let mut parts = vec![(1, "runtime")];
        let mut add = |out: &mut String, name, text: &str| {
            parts.push((out.matches('\n').count() + 1, name));
            out.push_str(text);
            out.push('\n');
        };
        if let Pass::Glyph | Pass::Glow = pass {
            out += &format!("#define al_glow {:?}\n", self.manifest.glow);
            out += if pass == Pass::Glow { include_str!("../runtime/glow.glsl") } else { include_str!("../runtime/glyph.glsl") };
            return (out, parts);
        }
        out += AUTHOR;
        out += RAMP;
        out += LIB;
        for (i, p) in self.manifest.params.iter().enumerate() {
            let access = match p.kind {
                Kind::Float { .. } => format!("(P[{i}].x)"),
                Kind::Color { .. } => format!("(P[{i}].rgb)"),
                Kind::Bool { .. } => format!("(P[{i}].x > 0.5)"),
            };
            out += &format!("#define p_{} {access}\n", p.name);
        }
        add(&mut out, "common.glsl", &self.common);
        match pass {
            Pass::State => add(&mut out, "state.glsl", self.state.as_deref().unwrap_or("")),
            _ => add(&mut out, "shader.glsl", &self.shader),
        }
        add(&mut out, "runtime", match pass {
            Pass::Pixels => include_str!("../runtime/epilogue_pixel.glsl"),
            Pass::Cells => include_str!("../runtime/epilogue_cell.glsl"),
            Pass::Convert => include_str!("../runtime/epilogue_convert.glsl"),
            Pass::State => include_str!("../runtime/epilogue_state.glsl"),
            Pass::Glyph | Pass::Glow => unreachable!(),
        });
        (out, parts)
    }

    /// Parse and validate one pass. Errors carry the author's file and line.
    pub fn compile(&self, pass: Pass) -> Result<(naga::Module, naga::valid::ModuleInfo), String> {
        let (source, parts) = self.source(pass);
        let at = |span: naga::Span| {
            let line = span.location(&source).line_number as usize;
            let (first, name) = parts.iter().rev().find(|(first, _)| *first <= line).unwrap_or(&parts[0]);
            format!("{name}:{}", line + 1 - first)
        };
        let module = naga::front::glsl::Frontend::default()
            .parse(&naga::front::glsl::Options::from(naga::ShaderStage::Fragment), &source)
            .map_err(|e| {
                let lines: Vec<_> = e.errors.iter().map(|e| format!("{}: {}", at(e.meta), e.kind)).collect();
                lines.join("\n")
            })?;
        let info = naga::valid::Validator::new(
            naga::valid::ValidationFlags::all(),
            naga::valid::Capabilities::empty(),
        )
        .validate(&module)
        .map_err(|e| {
            let place = e.spans().next().map(|(s, _)| at(*s)).unwrap_or("shader".into());
            let mut message = format!("{place}: {e}");
            let mut cause = std::error::Error::source(e.as_inner());
            while let Some(c) = cause {
                message += &format!("\n  {c}");
                cause = c.source();
            }
            message
        })?;
        Ok((module, info))
    }

    /// GLSL ES 3.00 for WebGL 2 and Android.
    pub fn to_gles(&self, pass: Pass) -> Result<String, String> {
        use naga::back::glsl;
        let (module, info) = self.compile(pass)?;
        let options = glsl::Options {
            version: glsl::Version::Embedded { version: 300, is_webgl: true },
            writer_flags: glsl::WriterFlags::empty(),
            ..Default::default()
        };
        let pipeline = glsl::PipelineOptions {
            shader_stage: naga::ShaderStage::Fragment,
            entry_point: "main".into(),
            multiview: None,
        };
        let mut out = String::new();
        glsl::Writer::new(&mut out, &module, &info, &options, &pipeline, Default::default())
            .and_then(|mut w| w.write())
            .map_err(|e| format!("GLSL ES output: {e}"))?;
        Ok(out)
    }
}

/// True when an identifier starts with the runtime's own prefix.
fn reserved(code: &str) -> bool {
    code.match_indices("al_").any(|(i, _)| {
        !code[..i].ends_with(|c: char| c.is_ascii_alphanumeric() || c == '_')
    })
}

pub type Files = BTreeMap<String, Vec<u8>>;

pub fn read_folder(dir: &Path) -> Result<Files, String> {
    let mut files = Files::new();
    for entry in fs::read_dir(dir).map_err(|e| format!("{}: {e}", dir.display()))?.flatten() {
        let name = entry.file_name().to_string_lossy().into_owned();
        // Notes and editor leftovers are fine locally, they just never enter a package.
        if FILES.contains(&name.as_str()) {
            // A link could pull a private file of this machine into a public package.
            if !entry.file_type().is_ok_and(|t| t.is_file()) {
                return Err(format!("{name}: must be a plain file"));
            }
            let bytes = fs::read(entry.path()).map_err(|e| format!("{name}: {e}"))?;
            files.insert(name, bytes);
        }
    }
    Ok(files)
}

fn is_word(s: &str) -> bool {
    !s.is_empty()
        && s.split('-').all(|part| {
            !part.is_empty() && part.bytes().all(|b| b.is_ascii_lowercase() || b.is_ascii_digit())
        })
}
pub fn is_slug(s: &str) -> bool {
    (3..=48).contains(&s.len()) && is_word(s)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sample(shader: &str) -> Wallpaper {
        let manifest = serde_json::from_value(serde_json::json!({
            "format": 1, "id": "test-one", "title": "Test", "author": "me", "description": "d",
            "categories": ["abstract"], "styles": ["minimal"], "license": "CC0-1.0",
            "params": [
                {"name": "speed", "label": "Speed", "type": "float", "default": 0.5, "min": 0.0, "max": 1.0},
                {"name": "tint", "label": "Tint", "type": "color", "default": "#ff8000"}
            ]
        }))
        .unwrap();
        Wallpaper { manifest, shader: shader.into(), state: None, common: String::new(), art: String::new(), media: None }
    }

    #[test]
    fn compiles_and_transpiles() {
        let w = sample("vec3 wallpaper(vec2 uv) {\n  return p_tint * length(uv) * sin(u_time * p_speed);\n}\n");
        w.validate().unwrap();
        for pass in [Pass::Pixels, Pass::Convert, Pass::Glyph] {
            let es = w.to_gles(pass).unwrap_or_else(|e| panic!("{pass:?}: {e}"));
            assert!(es.starts_with("#version 300 es"), "{es}");
        }
        assert_eq!(w.uniforms(&Overrides::new()).unwrap()[1][0], 1.0);
    }

    #[test]
    fn reports_the_authors_line() {
        let e = sample("vec3 wallpaper(vec2 uv) {\n  return nope;\n}\n").compile(Pass::Pixels).unwrap_err();
        assert!(e.starts_with("shader.glsl:2:"), "{e}");
    }

    #[test]
    fn state_and_art_compile() {
        let mut w = sample("vec4 cell(vec2 uv) { return vec4(mem(0, 0).rgb, art(int(uv.x), 1)); }\n");
        w.state = Some("vec4 state(int x, int y) { return mem(x, y) + u_dt; }\n".into());
        w.manifest.draws = Draws::Cells;
        assert!(w.validate().unwrap_err().contains("needs rows"));
        w.manifest.rows = Some(60);
        w.art = "ab\nabcd".into();
        w.validate().unwrap();
        w.to_gles(Pass::Cells).unwrap();
        w.to_gles(Pass::State).unwrap();
        assert_eq!(w.art_grid(), (4, 2, b"ab  abcd".to_vec()));
    }

    #[test]
    fn rejects_bad_input() {
        let mut w = sample("");
        w.manifest.id = "../etc".into();
        assert!(w.validate().unwrap_err().contains("id must be"));
        let over = Overrides::from([("speed".into(), serde_json::json!(9))]);
        assert!(w.uniforms(&over).is_err());
    }
}
