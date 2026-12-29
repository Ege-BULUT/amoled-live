//! Draws a wallpaper with wgpu. Used by the desktop player and by `amoled render`.
use crate::format::{Overrides, Pass, Wallpaper};
use crate::media::Media;
use wgpu::*;

const MEMORY: u32 = 64;
const VERTEX: &str = "@vertex fn vs(@builtin(vertex_index) i: u32) -> @builtin(position) vec4f {
    return vec4f(f32(i & 1u) * 4.0 - 1.0, f32(i >> 1u) * 4.0 - 1.0, 0.0, 1.0);
}";

#[derive(Clone, Copy, Debug, Default)]
pub struct Input {
    pub time: f32,
    pub day: f32,
    pub dt: f32,
    /// Same coordinates as the shader's `uv`.
    pub pointer: [f32; 2],
    pub down: bool,
    pub click: [f32; 2],
    pub click_age: f32,
}

pub struct Gpu {
    pub adapter: Adapter,
    pub device: Device,
    pub queue: Queue,
    binds: BindGroupLayout,
    layout: PipelineLayout,
    vertex: ShaderModule,
    sampler: Sampler,
    font: TextureView,
    blank: TextureView,
    lost: std::sync::Arc<std::sync::atomic::AtomicBool>,
}

impl Gpu {
    pub fn new(instance: &Instance, surface: Option<&Surface>) -> Result<Self, String> {
        let adapter = pollster::block_on(instance.request_adapter(&RequestAdapterOptions {
            power_preference: PowerPreference::LowPower,
            compatible_surface: surface,
            ..Default::default()
        }))
        .map_err(|e| format!("no usable GPU: {e}"))?;
        let (device, queue) = pollster::block_on(adapter.request_device(&DeviceDescriptor {
            required_limits: Limits::downlevel_webgl2_defaults().using_resolution(adapter.limits()),
            memory_hints: MemoryHints::MemoryUsage,
            ..Default::default()
        }))
        .map_err(|e| format!("GPU device: {e}"))?;

        // A driver update or an unplugged GPU: everything has to be made again.
        let lost = std::sync::Arc::new(std::sync::atomic::AtomicBool::new(false));
        let flag = lost.clone();
        device.set_device_lost_callback(move |_, _| flag.store(true, std::sync::atomic::Ordering::Relaxed));

        let texture = |binding, filterable| BindGroupLayoutEntry {
            binding,
            visibility: ShaderStages::FRAGMENT,
            ty: BindingType::Texture {
                sample_type: TextureSampleType::Float { filterable },
                view_dimension: TextureViewDimension::D2,
                multisampled: false,
            },
            count: None,
        };
        let entry = |binding, ty| BindGroupLayoutEntry {
            binding,
            visibility: ShaderStages::FRAGMENT,
            ty,
            count: None,
        };
        let binds = device.create_bind_group_layout(&BindGroupLayoutDescriptor {
            label: None,
            entries: &[
                entry(0, BindingType::Buffer {
                    ty: BufferBindingType::Uniform,
                    has_dynamic_offset: false,
                    min_binding_size: None,
                }),
                texture(1, false),
                texture(2, true),
                entry(3, BindingType::Sampler(SamplerBindingType::Filtering)),
                texture(4, true),
            ],
        });
        let layout = device.create_pipeline_layout(&PipelineLayoutDescriptor {
            label: None,
            bind_group_layouts: &[Some(&binds)],
            immediate_size: 0,
        });
        let vertex = device.create_shader_module(ShaderModuleDescriptor {
            label: None,
            source: ShaderSource::Wgsl(VERTEX.into()),
        });
        let sampler = device.create_sampler(&SamplerDescriptor {
            mag_filter: FilterMode::Linear,
            min_filter: FilterMode::Linear,
            ..Default::default()
        });
        let font = image::load_from_memory(include_bytes!("../runtime/font.png"))
            .map_err(|e| e.to_string())?
            .to_luma8();
        let font = upload(&device, &queue, font.width(), font.height(), TextureFormat::R8Unorm, &font);
        let blank = upload(&device, &queue, 1, 1, TextureFormat::Rgba8Unorm, &[0, 0, 0, 255]);
        Ok(Self { adapter, device, queue, binds, layout, vertex, sampler, font, blank, lost })
    }

    pub fn lost(&self) -> bool {
        self.lost.load(std::sync::atomic::Ordering::Relaxed)
    }

    fn pipeline(&self, module: naga::Module, format: TextureFormat) -> RenderPipeline {
        let fragment = self.device.create_shader_module(ShaderModuleDescriptor {
            label: None,
            source: ShaderSource::Naga(std::borrow::Cow::Owned(module)),
        });
        self.device.create_render_pipeline(&RenderPipelineDescriptor {
            label: None,
            layout: Some(&self.layout),
            vertex: VertexState {
                module: &self.vertex,
                entry_point: None,
                compilation_options: Default::default(),
                buffers: &[],
            },
            primitive: Default::default(),
            depth_stencil: None,
            multisample: Default::default(),
            fragment: Some(FragmentState {
                module: &fragment,
                entry_point: None,
                compilation_options: Default::default(),
                targets: &[Some(format.into())],
            }),
            multiview_mask: None,
            cache: None,
        })
    }

    fn bind(&self, uniforms: &Buffer, a: &TextureView, b: &TextureView, c: &TextureView) -> BindGroup {
        let entry = |binding, resource| BindGroupEntry { binding, resource };
        self.device.create_bind_group(&BindGroupDescriptor {
            label: None,
            layout: &self.binds,
            entries: &[
                entry(0, uniforms.as_entire_binding()),
                entry(1, BindingResource::TextureView(a)),
                entry(2, BindingResource::TextureView(b)),
                entry(3, BindingResource::Sampler(&self.sampler)),
                entry(4, BindingResource::TextureView(c)),
            ],
        })
    }
}

fn target(device: &Device, w: u32, h: u32, format: TextureFormat, extra: TextureUsages) -> Texture {
    device.create_texture(&TextureDescriptor {
        label: None,
        size: Extent3d { width: w, height: h, depth_or_array_layers: 1 },
        mip_level_count: 1,
        sample_count: 1,
        dimension: TextureDimension::D2,
        format,
        usage: TextureUsages::TEXTURE_BINDING | extra,
        view_formats: &[],
        texture_binding_view_dimension: None,
    })
}

fn upload(device: &Device, queue: &Queue, w: u32, h: u32, format: TextureFormat, data: &[u8]) -> TextureView {
    let texture = target(device, w, h, format, TextureUsages::COPY_DST);
    write(queue, &texture, data);
    texture.create_view(&Default::default())
}

fn write(queue: &Queue, texture: &Texture, data: &[u8]) {
    let bytes_per_row = Some(data.len() as u32 / texture.height());
    queue.write_texture(
        texture.as_image_copy(),
        data,
        TexelCopyBufferLayout { offset: 0, bytes_per_row, rows_per_image: None },
        texture.size(),
    );
}

/// The compiled wallpaper. Screens that show the same one share it.
#[derive(Clone)]
pub struct Passes {
    main: RenderPipeline,
    state: Option<RenderPipeline>,
    glyph: Option<RenderPipeline>,
    glow: Option<RenderPipeline>,
}

impl Passes {
    pub fn new(gpu: &Gpu, w: &Wallpaper, rows: Option<u32>, format: TextureFormat) -> Result<Self, String> {
        let rows = rows.or(w.manifest.rows);
        let small = TextureFormat::Rgba8Unorm;
        let make = |pass, format| Ok::<_, String>(gpu.pipeline(w.compile(pass)?.0, format));
        Ok(Self {
            main: make(w.main_pass(rows), if rows.is_some() { small } else { format })?,
            state: w.state.as_ref().map(|_| make(Pass::State, TextureFormat::Rgba32Float)).transpose()?,
            glyph: rows.map(|_| make(Pass::Glyph, format)).transpose()?,
            glow: rows.filter(|_| w.manifest.glow > 0.0).map(|_| make(Pass::Glow, small)).transpose()?,
        })
    }
}

struct Memory {
    pipeline: RenderPipeline,
    views: [TextureView; 2],
    current: usize,
}

struct Grid {
    glyphs: RenderPipeline,
    rows: u32,
    size: (u32, u32),
    /// Rebuilt when the output size changes: cell texture and its bind group.
    cells: Option<(TextureView, BindGroup)>,
    /// The pass that spreads light, its target, and the bind group it reads the cells with.
    glow: Option<(RenderPipeline, Option<(TextureView, BindGroup)>)>,
    layout: [f32; 4],
}

pub struct Scene {
    main: RenderPipeline,
    memory: Option<Memory>,
    grid: Option<Grid>,
    uniforms: Buffer,
    params: [[f32; 4]; crate::format::MAX_PARAMS],
    binds: [BindGroup; 2],
    media: Option<Playing>,
    paper: f32,
}

struct Playing {
    media: std::sync::Arc<Media>,
    texture: Texture,
    shown: usize,
}

impl Scene {
    pub fn new(
        gpu: &Gpu,
        w: &Wallpaper,
        rows: Option<u32>,
        overrides: &Overrides,
        format: TextureFormat,
    ) -> Result<Self, String> {
        Self::with(gpu, w, rows, overrides, Passes::new(gpu, w, rows, format)?)
    }

    pub fn with(
        gpu: &Gpu,
        w: &Wallpaper,
        rows: Option<u32>,
        overrides: &Overrides,
        passes: Passes,
    ) -> Result<Self, String> {
        let rows = rows.or(w.manifest.rows);
        let uniforms = gpu.device.create_buffer(&BufferDescriptor {
            label: None,
            size: 16 * (5 + crate::format::MAX_PARAMS as u64),
            usage: BufferUsages::UNIFORM | BufferUsages::COPY_DST,
            mapped_at_creation: false,
        });
        let (aw, ah, art) = w.art_grid();
        let art = upload(&gpu.device, &gpu.queue, aw, ah, TextureFormat::R8Unorm, &art);
        let views = [0, 1].map(|_| {
            target(&gpu.device, MEMORY, MEMORY, TextureFormat::Rgba32Float, TextureUsages::RENDER_ATTACHMENT)
                .create_view(&Default::default())
        });
        let media = w.media.as_ref().map(|media| {
            let (width, height) = media.texture_size();
            let texture = target(&gpu.device, width, height, TextureFormat::Rgba8Unorm, TextureUsages::COPY_DST);
            write(&gpu.queue, &texture, &media.frame(0));
            Playing { media: media.clone(), texture, shown: 0 }
        });
        let picture = media.as_ref().map(|m| m.texture.create_view(&Default::default()));
        let picture = picture.as_ref().unwrap_or(&gpu.blank);
        let binds = [0, 1].map(|i| gpu.bind(&uniforms, &views[i], &art, picture));
        let memory = passes.state.map(|pipeline| Memory { pipeline, views, current: 0 });
        let grid = passes.glyph.zip(rows).map(|(glyphs, rows)| Grid {
            glyphs,
            rows,
            size: (0, 0),
            cells: None,
            glow: passes.glow.map(|g| (g, None)),
            layout: [0.0; 4],
        });
        Ok(Self {
            main: passes.main,
            memory,
            grid,
            params: w.uniforms(overrides)?,
            uniforms,
            binds,
            media,
            paper: w.manifest.paper,
        })
    }

    pub fn set_params(&mut self, w: &Wallpaper, overrides: &Overrides) -> Result<(), String> {
        self.params = w.uniforms(overrides)?;
        Ok(())
    }

    pub fn has_memory(&self) -> bool {
        self.memory.is_some()
    }

    /// Advance the wallpaper's memory by `input.dt` and, with a view, draw a frame.
    /// `size` is the whole picture; `window` is the part the view shows: x, y, width, height.
    pub fn frame(&mut self, gpu: &Gpu, view: Option<&TextureView>, size: (u32, u32), window: [f32; 4], input: &Input) {
        if let Some(grid) = &mut self.grid
            && (grid.size != size || grid.cells.is_none())
        {
            grid.resize(gpu, &self.uniforms, size);
        }
        let i = input;
        let layout = self.grid.as_ref().map_or([0.0; 4], |g| g.layout);
        let mut values = [[0.0; 4]; 5 + crate::format::MAX_PARAMS];
        values[5..].copy_from_slice(&self.params);
        values[..5].copy_from_slice(&[
            [size.0 as f32, size.1 as f32, i.time, i.day],
            [i.pointer[0], i.pointer[1], i.down as u8 as f32, 0.0],
            [i.click[0], i.click[1], i.click_age, i.dt],
            layout,
            [self.media.as_ref().map_or(0, |m| m.media.layers()) as f32, self.paper, window[0], window[1]],
        ]);
        gpu.queue.write_buffer(&self.uniforms, 0, bytemuck::cast_slice(&values));

        if let Some(m) = &mut self.media {
            let now = m.media.index_at(i.time);
            if now != m.shown && view.is_some() {
                write(&gpu.queue, &m.texture, &m.media.frame(now));
                m.shown = now;
            }
        }

        let mut encoder = gpu.device.create_command_encoder(&Default::default());
        let mut current = 0;
        if let Some(m) = &mut self.memory {
            pass(&mut encoder, &m.views[1 - m.current], &m.pipeline, &self.binds[m.current], None);
            m.current = 1 - m.current;
            current = m.current;
        }
        if let Some(view) = view {
            match &self.grid {
                Some(Grid { cells: Some((cells, bind)), glyphs, glow, layout: [x, y, w, h], .. }) => {
                    // Only the characters this window shows, also when the picture is wider.
                    // Light reaches a little further, in from the screen next door.
                    let reach = if glow.is_some() { 7.0 * h } else { 0.0 };
                    let window = [window[0] - reach, window[1] - reach, window[2] + 2.0 * reach, window[3] + 2.0 * reach];
                    let first = |start: f32, origin: f32, cell: f32| ((start - origin) / cell).floor().max(0.0) as u32;
                    let last = |end: f32, origin: f32, cell: f32| ((end - origin) / cell).ceil().max(1.0) as u32;
                    let (left, top) = (first(window[0], *x, *w), first(window[1], *y, *h));
                    let (right, bottom) = (last(window[0] + window[2], *x, *w), last(window[1] + window[3], *y, *h));
                    let all = cells.texture().size();
                    let (right, bottom) = (right.min(all.width), bottom.min(all.height));
                    let part = (right > left && bottom > top).then(|| [left, top, right - left, bottom - top]);
                    pass(&mut encoder, cells, &self.main, &self.binds[current], part);
                    if let Some((blur, Some((light, cells)))) = glow {
                        pass(&mut encoder, light, blur, cells, None);
                    }
                    pass(&mut encoder, view, glyphs, bind, None);
                }
                _ => pass(&mut encoder, view, &self.main, &self.binds[current], None),
            }
        }
        gpu.queue.submit([encoder.finish()]);
    }
}

impl Grid {
    fn resize(&mut self, gpu: &Gpu, uniforms: &Buffer, (w, h): (u32, u32)) {
        // Whole, even cell heights keep every character identical.
        let height = ((w.min(h) as f32 / self.rows as f32 / 2.0).round() * 2.0).max(4.0);
        let width = height / 2.0;
        let (cols, rows) = ((w as f32 / width).ceil(), (h as f32 / height).ceil());
        self.layout = [
            (w as f32 - cols * width) / 2.0,
            (h as f32 - rows * height) / 2.0,
            width,
            height,
        ];
        let usage = TextureUsages::RENDER_ATTACHMENT;
        let view = target(&gpu.device, cols as u32, rows as u32, TextureFormat::Rgba8Unorm, usage)
            .create_view(&Default::default());
        let mut bind = gpu.bind(uniforms, &view, &gpu.font, &gpu.blank);
        if let Some((_, made)) = &mut self.glow {
            let light = target(&gpu.device, (cols as u32).div_ceil(2), rows as u32, TextureFormat::Rgba8Unorm, usage)
                .create_view(&Default::default());
            bind = gpu.bind(uniforms, &view, &gpu.font, &light);
            // Binding 4, because binding 1 is for memory, which no sampler may filter.
            *made = Some((light, gpu.bind(uniforms, &gpu.blank, &gpu.font, &view)));
        }
        self.cells = Some((view, bind));
        self.size = (w, h);
    }
}

fn pass(encoder: &mut CommandEncoder, view: &TextureView, pipeline: &RenderPipeline, bind: &BindGroup, part: Option<[u32; 4]>) {
    let mut pass = encoder.begin_render_pass(&RenderPassDescriptor {
        color_attachments: &[Some(RenderPassColorAttachment {
            view,
            depth_slice: None,
            resolve_target: None,
            ops: Operations { load: LoadOp::Clear(Color::BLACK), store: StoreOp::Store },
        })],
        ..Default::default()
    });
    if let Some([x, y, w, h]) = part {
        pass.set_scissor_rect(x, y, w, h);
    }
    pass.set_pipeline(pipeline);
    pass.set_bind_group(0, bind, &[]);
    pass.draw(0..3, 0..1);
}

/// Renders without a window. Memory is simulated from zero at the wallpaper's own fps.
pub struct Offscreen {
    pub gpu: Gpu,
    texture: Texture,
    size: (u32, u32),
}

impl Offscreen {
    pub const FORMAT: TextureFormat = TextureFormat::Rgba8Unorm;

    pub fn new(size: (u32, u32)) -> Result<Self, String> {
        let gpu = Gpu::new(&Instance::new(InstanceDescriptor::new_without_display_handle()), None)?;
        let usage = TextureUsages::RENDER_ATTACHMENT | TextureUsages::COPY_SRC;
        let texture = target(&gpu.device, size.0, size.1, Self::FORMAT, usage);
        Ok(Self { gpu, texture, size })
    }

    pub fn draw(&self, scene: &mut Scene, input: &Input, visible: bool) {
        let view = visible.then(|| self.texture.create_view(&Default::default()));
        let window = [0.0, 0.0, self.size.0 as f32, self.size.1 as f32];
        scene.frame(&self.gpu, view.as_ref(), self.size, window, input);
    }

    pub fn wait(&self) {
        let _ = self.gpu.device.poll(PollType::wait_indefinitely());
    }

    pub fn read(&self) -> Result<image::RgbaImage, String> {
        let (w, h) = self.size;
        let stride = (w * 4).next_multiple_of(COPY_BYTES_PER_ROW_ALIGNMENT);
        let buffer = self.gpu.device.create_buffer(&BufferDescriptor {
            label: None,
            size: (stride * h) as u64,
            usage: BufferUsages::COPY_DST | BufferUsages::MAP_READ,
            mapped_at_creation: false,
        });
        let mut encoder = self.gpu.device.create_command_encoder(&Default::default());
        encoder.copy_texture_to_buffer(
            self.texture.as_image_copy(),
            TexelCopyBufferInfo {
                buffer: &buffer,
                layout: TexelCopyBufferLayout { offset: 0, bytes_per_row: Some(stride), rows_per_image: None },
            },
            self.texture.size(),
        );
        self.gpu.queue.submit([encoder.finish()]);
        buffer.map_async(MapMode::Read, .., |_| {});
        self.wait();
        let data = buffer.get_mapped_range(..).map_err(|e| e.to_string())?;
        let pixels = data.chunks(stride as usize).flat_map(|row| &row[..w as usize * 4]).copied().collect();
        Ok(image::RgbaImage::from_raw(w, h, pixels).unwrap())
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Two screens side by side have to show exactly the two halves of one picture.
    #[test]
    #[ignore = "needs a GPU: see tools/app-test.sh"]
    fn parts_of_a_spread_picture_match_the_whole() {
        for (id, rows) in [("widow-walk", None), ("tilt-yard", Some(70)), ("candle-nave", None)] {
            let w = Wallpaper::load(std::path::Path::new(&format!("../wallpapers/{id}"))).unwrap();
            let shoot = |part: [f32; 4]| {
                let screen = Offscreen::new((part[2] as u32, part[3] as u32)).unwrap();
                let mut scene = Scene::new(&screen.gpu, &w, rows, &Overrides::new(), Offscreen::FORMAT).unwrap();
                let view = screen.texture.create_view(&Default::default());
                for i in 0..40 {
                    let input = Input { time: i as f32 * 0.05, dt: 0.05, pointer: [1.2, 0.1], click_age: 1e6, ..Default::default() };
                    scene.frame(&screen.gpu, Some(&view), (1600, 450), part, &input);
                }
                screen.read().unwrap()
            };
            let whole = shoot([0.0, 0.0, 1600.0, 450.0]);
            assert!(whole.pixels().any(|p| p.0[0] > 60), "{id} is empty");
            for left in [0, 800] {
                let part = shoot([left as f32, 0.0, 800.0, 450.0]);
                let same = image::imageops::crop_imm(&whole, left, 0, 800, 450).to_image();
                let off = part.pixels().zip(same.pixels()).filter(|(a, b)| a.0.iter().zip(b.0).any(|(a, b)| a.abs_diff(b) > 2)).count();
                assert!(off < 40, "{id}: {off} pixels differ in the part at {left}");
            }
        }
    }
}
