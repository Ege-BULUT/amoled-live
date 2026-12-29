// WebGL 2 player for .amoled packages. Same passes as player/src/gpu.rs.
const VERTEX = `#version 300 es
void main() { gl_Position = vec4(vec2(gl_VertexID & 1, gl_VertexID >> 1) * 4.0 - 1.0, 0.0, 1.0); }`;
const MEMORY = 64;

export async function unpack(bytes, sha256) {
  const view = new Uint8Array(bytes);
  if (new TextDecoder().decode(view.subarray(0, 8)) !== 'AMOLED1\n') throw new Error('not an .amoled package');
  if (sha256 && crypto.subtle) {
    const sum = new Uint8Array(await crypto.subtle.digest('SHA-256', view));
    if ([...sum].map(b => b.toString(16).padStart(2, '0')).join('') !== sha256) throw new Error('package does not match the index');
  }
  const raw = await inflate(view.subarray(40), 32 << 20);
  const files = {}, data = new DataView(raw.buffer);
  for (let i = 0; i < raw.length;) {
    const n = raw[i], name = new TextDecoder().decode(raw.subarray(i + 1, i + 1 + n));
    const size = data.getUint32(i + 1 + n, true);
    i += 5 + n;
    files[name] = raw.subarray(i, i + size);
    i += size;
  }
  return files;
}

async function inflate(bytes, limit) {
  const reader = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('deflate-raw')).getReader();
  const parts = [];
  let size = 0;
  for (;;) {
    const { done, value } = await reader.read();
    if (done) break;
    size += value.length;
    if (size > limit) throw new Error('package is too large');
    parts.push(value);
  }
  const out = new Uint8Array(size);
  let at = 0;
  for (const p of parts) { out.set(p, at); at += p.length; }
  return out;
}

export function pack(param, value) {
  if (param.type === 'color') return [1, 3, 5].map(i => parseInt(value.slice(i, i + 2), 16) / 255).concat(1);
  return [+value, 0, 0, 0];
}

let fontImage;
const loadFont = () => fontImage ??= new Promise((ok, fail) => {
  const image = new Image();
  image.onload = () => ok(image);
  image.onerror = () => fail(new Error('font.png'));
  image.src = 'font.png';
});

export class Engine {
  constructor(canvas) {
    this.canvas = canvas;
    const gl = this.gl = canvas.getContext('webgl2', { alpha: false, antialias: false, powerPreference: 'low-power' });
    if (!gl) throw new Error('WebGL 2 is not available');
    gl.getExtension('EXT_color_buffer_float');
    gl.pixelStorei(gl.UNPACK_ALIGNMENT, 1);
    this.pointer = [9, 9];
    this.down = 0;
    this.click = [0, 0];
    const at = e => {
      const r = canvas.getBoundingClientRect(), m = Math.min(r.width, r.height);
      return [((e.clientX - r.left) * 2 - r.width) / m, (r.height - (e.clientY - r.top) * 2) / m];
    };
    canvas.addEventListener('pointermove', e => { this.pointer = at(e); });
    canvas.addEventListener('pointerleave', () => { this.pointer = [9, 9]; this.down = 0; });
    canvas.addEventListener('pointerdown', e => { if (e.button === 0) { this.click = at(e); this.clicked = true; this.down = 1; } });
    canvas.addEventListener('pointerup', () => { this.down = 0; });
    canvas.addEventListener('webglcontextlost', () => { this.stop(); this.lost = true; this.onlost?.(); });
    new ResizeObserver(() => this.resize()).observe(canvas);
  }

  async load(manifest, files, settings = {}) {
    const turn = this.turn = (this.turn ?? 0) + 1;
    const font = await loadFont();
    const layers = await Promise.all([0, 1, 2, 3].filter(i => files[`layer${i}.png`]).map(i =>
      createImageBitmap(new Blob([files[`layer${i}.png`]]), { premultiplyAlpha: 'none' })));
    const media = files['media.bin'] && await this.decode(files['media.bin']);
    if (turn !== this.turn) return false;
    this.free();
    const gl = this.gl;
    this.manifest = manifest;
    this.files = files;
    this.uniforms = gl.createBuffer();
    this.data = new Float32Array(84);
    this.font = this.texture(font.width, font.height, gl.LINEAR, gl.R8, gl.RED, gl.UNSIGNED_BYTE, font);
    this.art = this.artTexture(files['art.txt']);
    this.layers = layers.length;
    this.media = media;
    this.picture = this.pictureTexture(layers, media);
    this.memory = files['gles/state'] && [0, 1].map(() => this.target(MEMORY, MEMORY, gl.RGBA32F, gl.RGBA, gl.FLOAT));
    this.current = 0;
    this.programs = {};
    this.time = 1; // past the fade-in, so a preview does not start black
    this.clickAge = 1e6;
    this.set(settings);
    return true;
  }

  // params: overrides by name. rows: ASCII canvas size, null keeps the author's choice.
  set({ params = {}, rows = null }) {
    this.manifest.params.forEach((p, i) => this.data.set(pack(p, params[p.name] ?? p.default), 20 + i * 4));
    this.rows = rows ?? this.manifest.rows ?? null;
    this.resize();
  }

  start() {
    if (this.running) return;
    this.running = true;
    let last = performance.now(), due = 0;
    const tick = now => {
      if (!this.running) return;
      requestAnimationFrame(tick);
      if (now < due - 2 || !this.manifest) return;
      due = Math.max(due + 1000 / this.manifest.fps, now);
      const dt = Math.min((now - last) / 1000, 0.1);
      last = now;
      this.draw(dt);
    };
    requestAnimationFrame(tick);
  }
  stop() { this.running = false; }

  resize() {
    if (!this.manifest) return;
    const ratio = Math.min(devicePixelRatio || 1, 2) * (this.rows ? 1 : this.manifest.scale);
    const w = Math.max(2, Math.round(this.canvas.clientWidth * ratio)), h = Math.max(2, Math.round(this.canvas.clientHeight * ratio));
    if (this.canvas.width !== w || this.canvas.height !== h) { this.canvas.width = w; this.canvas.height = h; }
    if (!this.rows) return;
    const height = Math.max(Math.round(Math.min(w, h) / this.rows / 2) * 2, 4), width = height / 2;
    const cols = Math.ceil(w / width), rows = Math.ceil(h / height);
    this.data.set([(w - cols * width) / 2, (h - rows * height) / 2, width, height], 12);
    if (this.grid?.w !== cols || this.grid?.h !== rows) {
      const { gl } = this, make = w => this.target(w, rows, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, gl.LINEAR);
      this.drop(this.grid);
      this.drop(this.glow);
      this.grid = make(cols);
      this.glow = this.files['gles/glow'] ? make(Math.ceil(cols / 2)) : null;
    }
  }

  draw(dt) {
    const { gl, canvas, data } = this;
    this.time = (this.time + dt) % 4096;
    // The frame of the click itself sees an age of 0: state.glsl recognises a new click by it.
    this.clickAge = this.clicked ? 0 : Math.min(this.clickAge + dt, 1e6);
    this.clicked = false;
    const now = new Date();
    data.set([canvas.width, canvas.height, this.time, (now.getHours() * 60 + now.getMinutes()) / 1440,
      ...this.pointer, this.down, 1, ...this.click, this.clickAge, dt]);
    data.set([this.layers, this.manifest.paper ?? 0], 16);
    gl.bindBuffer(gl.UNIFORM_BUFFER, this.uniforms);
    gl.bufferData(gl.UNIFORM_BUFFER, data, gl.DYNAMIC_DRAW);
    gl.bindBufferBase(gl.UNIFORM_BUFFER, 0, this.uniforms);
    if (this.media) this.showFrame(Math.floor(this.time * this.media.fps) % this.media.count);
    if (this.memory) {
      this.pass('state', this.memory[1 - this.current], this.memory[this.current].texture, this.art);
      this.current = 1 - this.current;
    }
    const memory = this.memory ? this.memory[this.current].texture : null;
    if (this.rows) {
      this.pass(this.manifest.draws === 'cells' ? 'cells' : 'convert', this.grid, memory, this.art);
      if (this.glow) this.pass('glow', this.glow, null, this.font, this.grid.texture);
      this.pass('glyph', null, this.grid.texture, this.font, this.glow?.texture);
    } else {
      this.pass('pixels', null, memory, this.art);
    }
  }

  pass(name, target, a, b, c = this.picture) {
    const { gl } = this, program = this.programs[name] ??= this.program(name);
    gl.bindFramebuffer(gl.FRAMEBUFFER, target?.frame ?? null);
    gl.viewport(0, 0, target?.w ?? this.canvas.width, target?.h ?? this.canvas.height);
    gl.useProgram(program);
    [a, b, null, c].forEach((t, i) => { gl.activeTexture(gl.TEXTURE0 + i); gl.bindTexture(gl.TEXTURE_2D, t); });
    gl.drawArrays(gl.TRIANGLES, 0, 3);
  }

  program(name) {
    const { gl } = this, program = gl.createProgram();
    const add = (type, source) => {
      const s = gl.createShader(type);
      gl.shaderSource(s, source);
      gl.compileShader(s);
      gl.attachShader(program, s);
      gl.deleteShader(s);
      return s;
    };
    add(gl.VERTEX_SHADER, VERTEX);
    const fragment = add(gl.FRAGMENT_SHADER, new TextDecoder().decode(this.files['gles/' + name]));
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program, gl.LINK_STATUS)) {
      throw new Error(`${name}: ${gl.getShaderInfoLog(fragment) || gl.getProgramInfoLog(program)}`);
    }
    if (gl.getProgramParameter(program, gl.ACTIVE_UNIFORM_BLOCKS)) gl.uniformBlockBinding(program, 0, 0);
    gl.useProgram(program);
    for (const [binding, unit] of [[1, 0], [2, 1], [4, 3]]) {
      const at = gl.getUniformLocation(program, `_group_0_binding_${binding}_fs`);
      if (at) gl.uniform1i(at, unit);
    }
    return program;
  }

  texture(w, h, filter, internal, format, type, source) {
    const { gl } = this, t = gl.createTexture();
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D, t);
    gl.texImage2D(gl.TEXTURE_2D, 0, internal, w, h, 0, format, type, source);
    for (const [k, v] of [['MIN_FILTER', filter], ['MAG_FILTER', filter], ['WRAP_S', gl.CLAMP_TO_EDGE], ['WRAP_T', gl.CLAMP_TO_EDGE]]) {
      gl.texParameteri(gl.TEXTURE_2D, gl['TEXTURE_' + k], v);
    }
    return t;
  }
  target(w, h, internal, format, type, filter = this.gl.NEAREST) {
    const { gl } = this, texture = this.texture(w, h, filter, internal, format, type, null), frame = gl.createFramebuffer();
    gl.bindFramebuffer(gl.FRAMEBUFFER, frame);
    gl.framebufferTexture2D(gl.FRAMEBUFFER, gl.COLOR_ATTACHMENT0, gl.TEXTURE_2D, texture, 0);
    gl.clearColor(0, 0, 0, 0);
    gl.clear(gl.COLOR_BUFFER_BIT);
    return { w, h, texture, frame };
  }
  artTexture(bytes) {
    const lines = bytes ? new TextDecoder().decode(bytes).split(/\r?\n/) : [' '];
    if (lines.length > 1 && !lines.at(-1)) lines.pop();
    const w = Math.max(1, ...lines.map(l => l.length)), data = new Uint8Array(w * lines.length).fill(32);
    lines.forEach((l, y) => [...l].forEach((c, x) => { data[y * w + x] = c.charCodeAt(0); }));
    const { gl } = this;
    return this.texture(w, lines.length, gl.NEAREST, gl.R8, gl.RED, gl.UNSIGNED_BYTE, data);
  }
  pictureTexture(layers, media) {
    const { gl } = this;
    if (layers.length) {
      const { width, height } = layers[0];
      const t = this.texture(width, height * layers.length, gl.LINEAR, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, null);
      layers.forEach((l, i) => gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, i * height, gl.RGBA, gl.UNSIGNED_BYTE, l));
      return t;
    }
    if (media) {
      media.shown = 0;
      return this.texture(media.w, media.h, gl.LINEAR, gl.RGB565, gl.RGB, gl.UNSIGNED_SHORT_5_6_5, media.frame(0));
    }
    return this.texture(1, 1, gl.LINEAR, gl.RGBA8, gl.RGBA, gl.UNSIGNED_BYTE, new Uint8Array([0, 0, 0, 255]));
  }
  async decode(bytes) {
    const head = new DataView(bytes.buffer, bytes.byteOffset, 12);
    const [w, h, count, fps] = [4, 6, 8, 10].map(i => head.getUint16(i, true));
    const raw = await inflate(bytes.subarray(12), 24 << 20), size = w * h * 2;
    for (let i = size; i < raw.length; i++) raw[i] ^= raw[i - size];
    const frames = new Uint16Array(raw.buffer);
    return { w, h, count, fps, frame: i => frames.subarray(i * w * h, (i + 1) * w * h) };
  }
  showFrame(i) {
    const { gl, media } = this;
    if (i === media.shown) return;
    media.shown = i;
    gl.activeTexture(gl.TEXTURE3);
    gl.bindTexture(gl.TEXTURE_2D, this.picture);
    gl.texSubImage2D(gl.TEXTURE_2D, 0, 0, 0, media.w, media.h, gl.RGB, gl.UNSIGNED_SHORT_5_6_5, media.frame(i));
  }

  drop(target) {
    if (!target) return;
    this.gl.deleteTexture(target.texture);
    this.gl.deleteFramebuffer(target.frame);
  }
  free() {
    const { gl } = this;
    Object.values(this.programs ?? {}).forEach(p => gl.deleteProgram(p));
    [this.font, this.art, this.picture].forEach(t => t && gl.deleteTexture(t));
    (this.memory || []).forEach(m => this.drop(m));
    this.drop(this.grid);
    this.drop(this.glow);
    if (this.uniforms) gl.deleteBuffer(this.uniforms);
    this.grid = this.glow = this.memory = null;
  }
}
