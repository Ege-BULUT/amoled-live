// The page is the product: each section is lit by one real wallpaper from the gallery,
// drawn by the same engine as the previews there.
import { Engine, unpack } from './engine.js';
import text from './landing-text.js';

const $ = s => document.querySelector(s), calm = matchMedia('(prefers-reduced-motion: reduce)');
const clamp = x => Math.min(1, Math.max(0, x)), ease = x => x * x * (3 - 2 * x);
const RELEASES = 'https://api.github.com/repos/Ege-BULUT/amoled-live/releases/latest';

// ---- language
const store = { get: k => { try { return localStorage[k]; } catch { return null; } }, set: (k, v) => { try { localStorage[k] = v; } catch {} } };
let lang = store.get('language') ?? (navigator.language.startsWith('tr') ? 'tr' : 'en');
const t = key => text[lang][key] ?? text.en[key];
const touch = matchMedia('(hover: none)').matches;
function speak() {
  document.documentElement.lang = lang;
  document.title = t('title');
  for (const e of document.querySelectorAll('[data-t]')) e.textContent = (touch && t(e.dataset.t + 'Touch')) || t(e.dataset.t);
  const other = $('#language');
  other.textContent = lang === 'tr' ? 'English' : 'Türkçe';
  other.lang = lang === 'tr' ? 'en' : 'tr';
  downloads();
}
$('#language').onclick = () => { lang = lang === 'tr' ? 'en' : 'tr'; store.set('language', lang); speak(); };

// ---- downloads
const agent = navigator.userAgent;
const system = /Android/.test(agent) ? 'android.apk' : /Windows/.test(agent) ? 'windows-setup.exe' : /Mac/.test(agent) && !navigator.maxTouchPoints ? 'mac.dmg' : /Linux/.test(agent) ? 'linux.deb' : null;
let assets = [];
function downloads() {
  for (const li of document.querySelectorAll('#downloads li')) {
    const file = assets.find(a => a.name.endsWith(li.dataset.file)), link = li.querySelector('a');
    li.classList.toggle('yours', li.dataset.file === system);
    if (!file) continue;
    link.href = file.browser_download_url;
    li.querySelector('span').textContent = `${t(li.querySelector('span').dataset.t)}, ${Math.max(1, Math.round(file.size / 1e6))} MB`;
  }
  const mine = $('#downloads li.yours a');
  if (!mine) return;
  $('#get').textContent = t('getFor').replace('%', mine.textContent);
  if (assets.length) $('#get').href = mine.href;
}

// ---- wallpapers
const scenes = [...document.querySelectorAll('section[data-wallpaper]')].map(section => ({ section, id: section.dataset.wallpaper, on: 0, words: section.firstElementChild }));
const index = fetch('index.json').then(r => r.json()).then(i => new Map(i.wallpapers.map(w => [w.manifest.id, w])));
const pointer = { at: null, till: Infinity };

function load(scene) {
  return scene.loading ??= (async () => {
    const wallpaper = (await index).get(scene.id), canvas = document.createElement('canvas');
    canvas.style.visibility = 'hidden';
    $('#stage').append(canvas);
    const engine = new Engine(canvas);
    engine.onlost = () => { canvas.remove(); scene.engine = scene.loading = null; };
    const bytes = await fetch(`p/${scene.id}.amoled`).then(r => { if (!r.ok) throw new Error(r.status); return r.arrayBuffer(); });
    const files = await unpack(bytes, wallpaper.sha256);
    // The players do not draw more than a 1080p screen of pixels either.
    const ratio = Math.min(devicePixelRatio || 1, 2), manifest = { ...wallpaper.manifest };
    manifest.scale = (manifest.scale ?? 1) * Math.min(1, Math.max(Math.sqrt(1920 * 1080 / (innerWidth * innerHeight * ratio * ratio)), 1 / ratio));
    await engine.load(manifest, files, settings(scene));
    Object.assign(scene, { engine, canvas, title: manifest.title, fps: manifest.fps, born: performance.now(), due: 0, last: performance.now(), drawn: false });
  })().catch(e => { // no WebGL, or no network: a still picture says it too
    console.warn(scene.id, e);
    const still = new Image();
    still.src = `t/${scene.id}.jpg`;
    still.style.visibility = 'hidden';
    $('#stage').append(still);
    Object.assign(scene, { canvas: still, born: performance.now() });
  });
}
const tall = () => innerWidth < innerHeight;
const settings = scene => ({
  // Letters cover less than paint does, so they get more light.
  params: scene.id === 'still-warm' && letters() ? { dusk: 0.6, reach: 1.5 } : JSON.parse((tall() && scene.section.dataset.setTall) || scene.section.dataset.set || '{}'),
  rows: scene.id === 'still-warm' ? letters() : null,
});
// 0 is the painting itself, then from very small letters to large ones.
const letters = () => +$('#rows').value < 2 ? null : Math.round(200 * (28 / 200) ** ((+$('#rows').value - 2) / 98));
$('#rows').oninput = () => { const s = scenes.find(s => s.id === 'still-warm'); if (s.engine) { s.engine.set(settings(s)); s.drawn = false; } };
addEventListener('resize', () => scenes.forEach(s => { if (s.engine) { s.engine.set(settings(s)); s.drawn = false; } }));

// ---- the pointer belongs to whichever wallpaper is lit
const place = e => { const m = Math.min(innerWidth, innerHeight); return [(e.clientX * 2 - innerWidth) / m, (innerHeight - e.clientY * 2) / m]; };
// The spider's web hangs to the right of the words, or above them on a phone.
const shift = scene => tall() ? 0 : +(scene.section.dataset.shift ?? 0);
const seen = (scene, at) => [at[0] - shift(scene) * 2 * innerWidth / Math.min(innerWidth, innerHeight), at[1]];
addEventListener('pointermove', e => { pointer.at = place(e); pointer.till = Infinity; pointer.moved = true; }, { passive: true });
addEventListener('pointerdown', e => { pointer.at = place(e); pointer.moved = true; }, { passive: true });
for (const end of ['pointerup', 'pointercancel']) addEventListener(end, e => { if (e.pointerType !== 'mouse') pointer.till = performance.now() + 2500; });
document.documentElement.addEventListener('pointerleave', () => { pointer.at = null; });
addEventListener('click', e => {
  if (e.target.closest('a, button, label')) return;
  const lit = scenes.find(s => s.on > 0.5 && s.engine);
  if (lit) Object.assign(lit.engine, { click: seen(lit, place(e)), clicked: true });
});

// ---- light
function light(now) {
  const h = innerHeight, middle = h / 2;
  let nearest = 0, best = Infinity;
  scenes.forEach((s, i) => {
    const r = s.section.getBoundingClientRect(), top = i ? r.top : -Infinity;
    // Each wallpaper goes out before the next comes on, and in between the whole screen is off.
    const way = Math.min((middle - top) / (h * 0.42), (r.bottom - middle) / (h * 0.42));
    const on = ease(clamp(way - 0.06)), lit = s.canvas ? on * (calm.matches ? 1 : ease(clamp((now - s.born) / 1600))) : 0;
    s.words.style.setProperty('--on', on);
    if (!calm.matches) s.words.style.setProperty('--weight', Math.round(100 + 460 * on));
    s.on = lit;
    const away = r.top > middle ? r.top - middle : middle > r.bottom ? middle - r.bottom : 0;
    if (away < best) { best = away; nearest = i; }
    if (!s.canvas) return;
    const aside = shift(s);
    s.canvas.style.transform = aside ? `translateX(${aside * 100}%)` : '';
    s.canvas.style.maskImage = aside ? 'linear-gradient(90deg, transparent, #000 25%)' : '';
    s.canvas.style.visibility = lit > 0.002 ? 'visible' : 'hidden';
    // Take the same amount from every pixel: the darkest switch off first, the brightest last.
    const k = 1 + 2 * (1 - lit);
    s.canvas.style.filter = lit < 0.998 ? `brightness(${1 / k}) contrast(${k})` : '';
  });
  return nearest;
}

// Odd sizes, so that the samples do not all fall into the gaps between letters.
const W = 257, H = 151;
const probe = Object.assign(document.createElement('canvas'), { width: W, height: H }).getContext('2d', { willReadFrequently: false });
probe.imageSmoothingEnabled = false;
function count(scene) {
  probe.drawImage(scene.canvas, 0, 0, W, H);
  const d = probe.getImageData(0, 0, W, H).data, gone = (1 - scene.on) * 255;
  let off = 0;
  for (let i = 0; i < d.length; i += 4) off += Math.max(d[i], d[i + 1], d[i + 2]) - gone < 2;
  $('#off').textContent = t('off').replace('%', scene.title).replace('#', Math.round(off / (d.length / 4) * 100));
}

let counted = 0;
function frame(now) {
  requestAnimationFrame(frame);
  const nearest = light(now), scene = scenes[nearest];
  if (now > pointer.till) pointer.at = null;
  load(scene);
  // The next one gets ready while you look at this one.
  if (scene.canvas && now - scene.born > 1200 && scenes[nearest + 1]) load(scenes[nearest + 1]);
  $('#off').hidden = !(scene.engine && scene.on > 0.02);
  if (!scene.engine || scene.on <= 0.002 || now < scene.due - 2) return;
  if (calm.matches && scene.drawn && !pointer.moved && !scene.engine.clicked) return;
  scene.due = Math.max(scene.due + 1000 / scene.fps, now);
  scene.engine.pointer = pointer.at ? seen(scene, pointer.at) : [9, 9];
  // Without motion a scene starts at its best second and moves only with the pointer.
  scene.engine.draw(calm.matches && !scene.drawn ? 6 : Math.min((now - scene.last) / 1000, 0.1));
  scene.last = now;
  scene.drawn = true;
  pointer.moved = false;
  if (now - counted > 700) { counted = now; count(scene); }
}

speak();
requestAnimationFrame(frame);
fetch(RELEASES).then(r => r.ok ? r.json() : Promise.reject(r.status)).then(r => { assets = r.assets; downloads(); }).catch(() => {}); // the links lead to the release page then
