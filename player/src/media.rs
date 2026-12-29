//! Pictures inside a wallpaper: imported frames (`media.bin`) and cut-out layers.
//!
//! media.bin: "AMED", then u16 LE width, height, frames, fps, then raw deflate of
//! RGB565 frames, each XORed with the one before it so that still areas vanish.
use crate::format::Files;
use flate2::{Compression, read::DeflateDecoder, write::DeflateEncoder};
use image::{AnimationDecoder, imageops::FilterType};
use std::{io::{Read, Write}, path::Path};

const MAX_RAW: usize = 24 << 20;
const MAX_LAYER: u32 = 2048;

pub struct Media {
    width: u32,
    height: u32,
    fps: u32,
    kind: Kind,
}
enum Kind {
    Frames(Vec<u8>),
    Layers(Vec<u8>, u32),
}

impl Media {
    pub fn from_files(files: &Files) -> Result<Option<Self>, String> {
        let layers: Vec<_> = (0..4).map_while(|i| files.get(&format!("layer{i}.png"))).collect();
        match (files.get("media.bin"), layers.is_empty()) {
            (Some(_), false) => Err("use media.bin or layers, not both".into()),
            (Some(bytes), true) => Self::decode(bytes).map(Some).map_err(|e| format!("media.bin: {e}")),
            (None, false) => Self::stack(&layers).map(Some),
            (None, true) => Ok(None),
        }
    }

    fn decode(bytes: &[u8]) -> Result<Self, String> {
        let head = bytes.get(..12).filter(|h| &h[..4] == b"AMED").ok_or("not a media file")?;
        let n = |i: usize| u16::from_le_bytes([head[i], head[i + 1]]) as u32;
        let (width, height, count, fps) = (n(4), n(6), n(8), n(10));
        let frame = (width * height * 2) as usize;
        let size = frame.checked_mul(count as usize).filter(|s| (1..=MAX_RAW).contains(s)).ok_or("bad size")?;
        if width > 1024 || height > 1024 || fps > 60 {
            return Err("at most 1024 x 1024 and 60 fps".into());
        }
        let mut raw = Vec::with_capacity(size);
        // The limit stops a small file from unpacking into gigabytes.
        DeflateDecoder::new(&bytes[12..]).take(size as u64 + 1).read_to_end(&mut raw).map_err(|e| e.to_string())?;
        if raw.len() != size {
            return Err("length does not match the header".into());
        }
        for i in frame..size {
            raw[i] ^= raw[i - frame];
        }
        Ok(Self { width, height, fps, kind: Kind::Frames(raw) })
    }

    fn encode(&self) -> Vec<u8> {
        let Kind::Frames(raw) = &self.kind else { unreachable!() };
        let frame = (self.width * self.height * 2) as usize;
        let mut out = b"AMED".to_vec();
        for n in [self.width, self.height, (raw.len() / frame) as u32, self.fps] {
            out.extend((n as u16).to_le_bytes());
        }
        let delta: Vec<u8> =
            raw.iter().enumerate().map(|(i, b)| if i < frame { *b } else { b ^ raw[i - frame] }).collect();
        let mut deflate = DeflateEncoder::new(out, Compression::best());
        deflate.write_all(&delta).unwrap();
        deflate.finish().unwrap()
    }

    fn stack(layers: &[&Vec<u8>]) -> Result<Self, String> {
        let mut raw = Vec::new();
        let mut size = None;
        for (i, bytes) in layers.iter().enumerate() {
            let fail = |e: String| format!("layer{i}.png: {e}");
            let mut reader = image::ImageReader::with_format(std::io::Cursor::new(bytes), image::ImageFormat::Png);
            let mut limits = image::Limits::default();
            limits.max_image_width = Some(MAX_LAYER);
            limits.max_image_height = Some(MAX_LAYER);
            reader.limits(limits);
            let image = reader.decode().map_err(|e| fail(e.to_string()))?.to_rgba8();
            if *size.get_or_insert(image.dimensions()) != image.dimensions() {
                return Err(fail("all layers must have the same size".into()));
            }
            raw.extend(image.into_raw());
        }
        let (width, height) = size.unwrap();
        // One texture holds them all, and phones stop at 4096.
        if height * layers.len() as u32 > 4096 {
            return Err("layers: the heights together must stay within 4096".into());
        }
        Ok(Self { width, height, fps: 0, kind: Kind::Layers(raw, layers.len() as u32) })
    }

    pub fn layers(&self) -> u32 {
        if let Kind::Layers(_, n) = self.kind { n } else { 0 }
    }
    pub fn texture_size(&self) -> (u32, u32) {
        (self.width, self.height * self.layers().max(1))
    }
    pub fn index_at(&self, time: f32) -> usize {
        match &self.kind {
            Kind::Frames(raw) => {
                let count = raw.len() / (self.width * self.height * 2) as usize;
                (time * self.fps as f32) as usize % count
            }
            Kind::Layers(..) => 0,
        }
    }
    /// RGBA pixels of one frame, or all layers stacked.
    pub fn frame(&self, index: usize) -> Vec<u8> {
        match &self.kind {
            Kind::Layers(raw, _) => raw.clone(),
            Kind::Frames(raw) => {
                let size = (self.width * self.height * 2) as usize;
                let pixels = raw[index * size..][..size].chunks_exact(2);
                pixels
                    .flat_map(|p| {
                        let v = u16::from_le_bytes([p[0], p[1]]) as u32;
                        let (r, g, b) = (v >> 11, v >> 5 & 63, v & 31);
                        [(r * 255 / 31) as u8, (g * 255 / 63) as u8, (b * 255 / 31) as u8, 255]
                    })
                    .collect()
            }
        }
    }
}

/// Turns an image, GIF, animated WebP or video into `media.bin`.
pub fn import(path: &Path, max_side: u32, fps: u32, max_seconds: f32) -> Result<Vec<u8>, String> {
    let limit = ((max_seconds * fps as f32) as usize).max(1);
    let extension = path.extension().map(|e| e.to_string_lossy().to_lowercase()).unwrap_or_default();
    let open = || std::fs::File::open(path).map(std::io::BufReader::new).map_err(|e| format!("{}: {e}", path.display()));
    let bad = |e: image::ImageError| format!("{}: {e}", path.display());
    // Many files have the wrong extension, and phones store photos sideways with a note.
    let still = || -> Result<Vec<image::RgbaImage>, String> {
        use image::ImageDecoder;
        let reader = image::ImageReader::new(open()?).with_guessed_format().map_err(|e| e.to_string())?;
        let mut decoder = reader.into_decoder().map_err(bad)?;
        let turned = decoder.orientation().map_err(bad)?;
        let mut picture = image::DynamicImage::from_decoder(decoder).map_err(bad)?;
        picture.apply_orientation(turned);
        Ok(vec![picture.to_rgba8()])
    };
    let frames: Vec<image::RgbaImage> = match extension.as_str() {
        "gif" => sample(image::codecs::gif::GifDecoder::new(open()?).map_err(bad)?.into_frames(), fps, limit)?,
        "webp" => {
            let decoder = image::codecs::webp::WebPDecoder::new(open()?).map_err(bad)?;
            if decoder.has_animation() {
                sample(decoder.into_frames(), fps, limit)?
            } else {
                still()?
            }
        }
        "mp4" | "mov" | "webm" | "mkv" | "avi" | "m4v" => return video(path, max_side, fps, limit),
        _ => still()?,
    };
    let (w, h) = frames.first().ok_or("no frames found")?.dimensions();
    let scale = (max_side as f32 / w.max(h) as f32).min(1.0);
    let size = |n: u32| ((n as f32 * scale) as u32).max(2);
    let (width, height) = (size(w), size(h));
    let mut raw = Vec::new();
    // A long animation is cut where the format ends, as the app does for video.
    let frames = &frames[..frames.len().min((MAX_RAW / (width * height * 2) as usize).max(1))];
    for frame in frames {
        for p in image::imageops::resize(frame, width, height, FilterType::Triangle).pixels() {
            // Transparent areas become black: on an AMOLED screen that is "off".
            let c = |i: usize| p.0[i] as u32 * p.0[3] as u32 / 255;
            raw.extend((((c(0) >> 3) << 11 | (c(1) >> 2) << 5 | c(2) >> 3) as u16).to_le_bytes());
        }
    }
    finish(raw, width, height, if frames.len() > 1 { fps } else { 0 })
}

fn finish(raw: Vec<u8>, width: u32, height: u32, fps: u32) -> Result<Vec<u8>, String> {
    if raw.len() > MAX_RAW {
        return Err(format!("{} MB of frames, the limit is {} MB: lower --size, --fps or --seconds", raw.len() >> 20, MAX_RAW >> 20));
    }
    Ok(Media { width, height, fps, kind: Kind::Frames(raw) }.encode())
}

/// Animations carry their own delays; pick the frame visible at each step of `fps`.
fn sample(frames: image::Frames, fps: u32, limit: usize) -> Result<Vec<image::RgbaImage>, String> {
    let mut out = Vec::new();
    let mut end = 0.0;
    for frame in frames {
        let frame = frame.map_err(|e| e.to_string())?;
        let (n, d) = frame.delay().numer_denom_ms();
        end += (n as f32 / d.max(1) as f32).max(10.0) / 1000.0;
        let buffer = frame.into_buffer();
        while (out.len() as f32) / (fps as f32) < end && out.len() < limit {
            out.push(buffer.clone());
        }
        if out.len() >= limit {
            break;
        }
    }
    Ok(out)
}

fn video(path: &Path, side: u32, fps: u32, limit: usize) -> Result<Vec<u8>, String> {
    let run = |program: &str, args: &[&str]| {
        let out = std::process::Command::new(program).args(args).arg(path).args(["-y"].iter().take(0)).output();
        out.map_err(|_| "video needs ffmpeg on your PATH (https://ffmpeg.org)".to_string())
    };
    let probe = run("ffprobe", &["-v", "error", "-select_streams", "v:0", "-show_entries", "stream=width,height", "-of", "csv=p=0"])?;
    let text = String::from_utf8_lossy(&probe.stdout).into_owned();
    let mut sides = text.trim().split(',').filter_map(|n| n.parse::<f32>().ok());
    let (Some(w), Some(h)) = (sides.next(), sides.next()) else { return Err("ffprobe found no video".into()) };
    let scale = (side as f32 / w.max(h)).min(1.0);
    let even = |n: f32| ((n * scale / 2.0) as u32 * 2).max(2);
    let (width, height) = (even(w), even(h));
    let out = std::process::Command::new("ffmpeg")
        .args(["-v", "error", "-i"])
        .arg(path)
        .args(["-vf", &format!("fps={fps},scale={width}:{height}"), "-frames:v", &limit.to_string()])
        .args(["-f", "rawvideo", "-pix_fmt", "rgb565le", "-"])
        .output()
        .map_err(|_| "video needs ffmpeg on your PATH (https://ffmpeg.org)".to_string())?;
    if out.stdout.is_empty() {
        return Err(String::from_utf8_lossy(&out.stderr).into_owned());
    }
    finish(out.stdout, width, height, fps)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn frames_survive_the_round_trip() {
        let raw: Vec<u8> = (0..4 * 4 * 2 * 3).map(|i| (i * 7 % 251) as u8).collect();
        let bytes = finish(raw.clone(), 4, 4, 10).unwrap();
        let media = Media::decode(&bytes).unwrap();
        let Kind::Frames(back) = &media.kind else { panic!() };
        assert_eq!(*back, raw);
        assert_eq!(media.index_at(0.25), 2);
        assert_eq!(media.frame(0).len(), 64);
    }

    #[test]
    fn refuses_a_deflate_bomb() {
        let mut deflate = DeflateEncoder::new(b"AMED\x02\0\x02\0\x01\0\0\0".to_vec(), Compression::best());
        deflate.write_all(&vec![0; 10 << 20]).unwrap();
        assert!(Media::decode(&deflate.finish().unwrap()).is_err());
    }
}
