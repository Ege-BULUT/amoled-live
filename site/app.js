import { Engine, unpack } from './engine.js';
import { filter, labelsOf, sort, textScore } from './filter.js';
import { closeness, embed } from './semantic.js';
import { language, t } from './text.js';

const $ = id => document.getElementById(id);
// Names and descriptions come from strangers, so everything is set as text, never as HTML.
function h(tag, props = {}, ...children) {
  const e = document.createElement(tag);
  for (const [k, v] of Object.entries(props)) {
    if (k.startsWith('on')) e.addEventListener(k.slice(2), v);
    else if (k in e && k !== 'list') e[k] = v;
    else if (v !== false && v != null) e.setAttribute(k, v);
  }
  e.append(...children.filter(c => c != null && c !== false));
  return e;
}

const calm = matchMedia('(prefers-reduced-motion: reduce)');
const state = {
  app: false, tab: 'discover', gallery: [], installed: new Map(), favorites: new Set(), saved: {}, applied: null, enabled: false,
  marks: new Map(), sort: 'hot', period: 'week', query: '', meaning: null, selected: null, problem: null,
};

// Only the desktop app answers here. On the website everything else still works.
async function api(name, input = {}) {
  const r = await fetch(`api/${name}?d=${encodeURIComponent(JSON.stringify(input))}`);
  if (!r.ok) throw new Error(await r.text());
  return r.json();
}
async function refresh() {
  if (state.app) {
    const s = await api('state');
    state.installed = new Map(s.installed.map(w => [w.manifest.id, w]));
    state.favorites = new Set(s.favorites);
    Object.assign(state, { saved: s.saved, applied: s.applied, enabled: s.enabled, autostart: s.autostart });
    // Android starts its own wallpapers, so it reports no such setting.
    $('login').hidden = s.autostart === undefined;
  } else {
    state.favorites = new Set(JSON.parse(localStorage.favorites ?? '[]'));
  }
  $('power').querySelector('input').checked = state.enabled;
  $('login').querySelector('input').checked = state.autostart;
}

const nobody = { day: 0, week: 0, month: 0, year: 0, all: 0 };
function everything() {
  const known = new Set(state.gallery.map(w => w.manifest.id));
  const local = [...state.installed.values()].filter(w => !known.has(w.manifest.id))
    .map(w => ({ ...w, created: w.installed, likes: nobody, local: true }));
  return [...state.gallery, ...local];
}
const find = id => everything().find(w => w.manifest.id === id);
const inTab = (w, tab) => tab === 'installed' ? state.installed.has(w.manifest.id)
  : tab === 'favorites' ? state.favorites.has(w.manifest.id) : !w.local;

// --- wall

function renderTabs() {
  const all = everything();
  $('tabs').replaceChildren(...['discover', ...(state.app ? ['installed'] : []), 'favorites'].map(tab =>
    h('button', { type: 'button', role: 'tab', 'aria-selected': String(state.tab === tab), onclick: () => { state.tab = tab; render(); } },
      t(tab), h('small', {}, String(all.filter(w => inTab(w, tab)).length)))));
}

function renderFilters() {
  const list = everything().filter(w => inTab(w, state.tab)), nodes = [];
  for (const group of ['categories', 'styles', 'tags']) {
    const count = new Map();
    list.forEach(w => w.manifest[group].forEach(l => count.set(l, (count.get(l) ?? 0) + 1)));
    // A mark stays visible even when this tab has nothing under it.
    if (!count.size) continue;
    nodes.push(h('h2', {}, t(group)));
    for (const [label, n] of [...count].sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))) {
      const mark = state.marks.get(label);
      nodes.push(h('button', {
        type: 'button', className: 'mark', 'data-mark': mark ?? '', 'data-label': label, 'aria-label': `${label}: ${t(mark ?? 'none')}`,
        onclick: () => setMark(label, { undefined: 'in', in: 'out', out: undefined }[mark]),
        oncontextmenu: e => { e.preventDefault(); setMark(label, mark === 'out' ? undefined : 'out'); },
      }, h('i'), h('span', {}, label), h('small', {}, String(n))));
    }
  }
  if (state.marks.size) nodes.unshift(h('button', { type: 'button', className: 'link', onclick: () => { state.marks.clear(); render(); } }, t('clear')));
  const focused = document.activeElement?.dataset?.label;
  $('filters').replaceChildren(...nodes);
  if (focused) $('filters').querySelector(`[data-label="${CSS.escape(focused)}"]`)?.focus();
}
function setMark(label, mark) {
  if (mark) state.marks.set(label, mark); else state.marks.delete(label);
  render();
}

function results() {
  let list = sort(everything().filter(w => inTab(w, state.tab)), state.sort, state.period);
  if (state.query) {
    const score = w => {
      const text = textScore(w, state.query);
      return text ? 1 + text : state.meaning?.get(w.manifest.id) ?? 0;
    };
    // Meaning alone counts only when it is clear and close to the best guess.
    const bar = Math.max(0.3, 0.65 * Math.max(0, ...(state.meaning?.values() ?? [])));
    list = list.map(w => [w, score(w)]).filter(([, s]) => s >= bar).sort((a, b) => b[1] - a[1]).map(([w]) => w);
  }
  return filter(list, state.marks);
}

function tile(w) {
  const m = w.manifest, id = m.id, owned = state.installed.has(id);
  const screen = h('span', { className: 'screen' }, h('img', { src: `t/${id}.jpg`, alt: '', loading: 'lazy', decoding: 'async' }),
    state.applied === id && state.enabled && h('em', {}, t('applied')));
  return h('li', {}, h('button', {
    type: 'button', className: `tile${owned ? ' owned' : ''}`, 'data-id': id, 'aria-current': String(state.selected === id),
    onclick: () => { select(id); if (owned) apply(id); },
    oncontextmenu: e => { e.preventDefault(); openMenu(id, e); },
    onpointerenter: () => hover(id, screen), onpointerleave: () => hover(null),
  }, screen, h('b', {}, m.title, state.favorites.has(id) && h('i', { title: t('favorites') }, '★')),
  h('small', {}, w.local ? `${m.author}, ${t('local')}` : m.author)));
}

function renderWall() {
  const { first, rest } = results(), wall = $('wall');
  hover(null);
  const empty = state.tab === 'installed' && !state.installed.size ? t('emptyInstalled')
    : state.tab === 'favorites' && !state.favorites.size ? t('emptyFavorites')
      : state.tab === 'discover' && state.problem ? t('offline', state.problem) : t('emptySearch');
  wall.replaceChildren(
    first.length ? h('ul', { className: 'tiles' }, ...first.map(tile)) : h('p', { className: 'empty' }, empty),
    ...(rest.length ? [h('h2', {}, t('others')), h('ul', { className: 'tiles' }, ...rest.map(tile))] : []));
}

function render() {
  const wall = $('wall'), top = wall.scrollTop;
  renderTabs(); renderFilters(); renderWall();
  wall.scrollTop = top;
}

// --- live previews: one engine follows the mouse over the wall, one belongs to the panel

const packages = new Map();
const files = w => {
  const id = w.manifest.id;
  if (!packages.has(id)) {
    packages.set(id, fetch(`p/${id}.amoled`).then(async r => {
      if (!r.ok) throw new Error(await r.text());
      return unpack(await r.arrayBuffer(), state.installed.has(id) ? null : w.sha256);
    }));
    packages.get(id).catch(() => packages.delete(id));
  }
  return packages.get(id);
};
const settings = id => state.saved[id] ?? { params: {}, rows: null };

let roaming, timer;
function hover(id, screen) {
  clearTimeout(timer);
  roaming?.stop();
  roaming?.canvas.remove();
  if (!id || calm.matches) return;
  timer = setTimeout(async () => {
    try {
      const w = find(id), data = await files(w);
      roaming ??= new Engine(h('canvas'));
      if (!screen.matches(':hover')) return;
      if (!await roaming.load(w.manifest, data, settings(id)) || !screen.matches(':hover')) return;
      screen.querySelector('img').after(roaming.canvas);
      roaming.resize();
      roaming.start();
    } catch (e) { console.warn(e); }
  }, 160);
}

// --- properties panel

let stage;
async function select(id) {
  state.selected = id;
  document.querySelectorAll('.tile').forEach(e => e.setAttribute('aria-current', String(e.dataset.id === id)));
  const w = find(id);
  renderPanel();
  if (!w) return;
  try {
    const data = await files(w);
    stage ??= new Engine(h('canvas', { 'aria-hidden': 'true' }));
    if (state.selected !== id) return;
    $('panel').querySelector('.stage').replaceChildren(stage.canvas);
    if (!await stage.load(w.manifest, data, settings(id))) return;
    if (calm.matches) { for (let i = 0; i < 180; i++) stage.draw(1 / 30); } else stage.start();
  } catch (e) {
    $('panel').querySelector('.stage')?.replaceChildren(h('p', { className: 'soft' }, t('previewFailed', e.message)));
  }
}

let saving;
function change(id, edit) {
  const s = state.saved[id] = structuredClone(settings(id));
  edit(s);
  stage?.set(s);
  if (!state.installed.has(id)) return;
  clearTimeout(saving);
  saving = setTimeout(() => attempt(() => api('tune', { id, ...s })), 50);
}

function control(id, p) {
  const value = settings(id).params[p.name] ?? p.default;
  const put = v => change(id, s => { s.params[p.name] = v; });
  if (p.type === 'color') return h('label', { className: 'set' }, p.label, h('input', { type: 'color', value, oninput: e => put(e.target.value) }));
  if (p.type === 'bool') return h('label', { className: 'set' }, p.label, h('input', { type: 'checkbox', checked: value, onchange: e => put(e.target.checked) }));
  return range(p.label, value, p.min, p.max, (p.max - p.min) / 200, v => v.toFixed(2), put);
}
function range(label, value, min, max, step, show, put) {
  const out = h('output', {}, show(value));
  return h('label', { className: 'set' }, label, out,
    h('input', { type: 'range', min, max, step, value, oninput: e => { out.value = show(+e.target.value); put(+e.target.value); } }));
}

function renderPanel() {
  const panel = $('panel'), w = find(state.selected);
  panel.hidden = !w;
  if (!w) { stage?.stop(); return; }
  const m = w.manifest, id = m.id, owned = state.installed.has(id), live = state.applied === id && state.enabled;
  const rows = settings(id).rows ?? m.rows ?? null, parent = m.remixOf && find(m.remixOf);
  const size = value => range(t('canvas'), value, 24, 200, 1, v => t('characters', v), v => change(id, s => { s.rows = v; }));
  const remixes = everything().filter(r => r.manifest.remixOf === id);
  const old = panel.querySelector('.stage');
  panel.setAttribute('aria-label', t('details'));
  panel.replaceChildren(...[
    old?.dataset.id === id ? old : h('div', { className: 'stage', 'data-id': id }),
    h('h2', {}, m.title),
    h('p', { className: 'soft' }, t('by', m.author)),
    m.remixOf && h('p', {}, parent ? h('button', { type: 'button', className: 'link', onclick: () => select(m.remixOf) }, t('remixOf', parent.manifest.title)) : t('remixOf', m.remixOf)),
    h('p', {}, m.description),
    h('div', { className: 'actions' },
      state.app && (owned
        ? h('button', { type: 'button', className: 'main', disabled: live, onclick: () => apply(id) }, t(live ? 'applied' : 'apply'))
        : h('button', { type: 'button', className: 'main', onclick: e => { e.target.disabled = true; e.target.textContent = t('installing'); install(id); } }, t('install'))),
      h('button', { type: 'button', 'aria-pressed': String(state.favorites.has(id)), title: t(state.favorites.has(id) ? 'removeFavorite' : 'addFavorite'), 'aria-label': t(state.favorites.has(id) ? 'removeFavorite' : 'addFavorite'), onclick: () => favorite(id) }, state.favorites.has(id) ? '★' : '☆')),
    m.draws === 'cells' ? size(rows) : null,
    ...(m.draws === 'cells' ? [] : [
      h('label', { className: 'set' }, t('toAscii'), h('input', { type: 'checkbox', checked: !!rows, disabled: !!m.rows, onchange: e => { change(id, s => { s.rows = e.target.checked ? 90 : null; }); renderPanel(); } })),
      rows ? size(rows) : null]),
    ...m.params.map(p => control(id, p)),
    h('button', { type: 'button', className: 'link soft', onclick: () => { change(id, s => { s.params = {}; s.rows = null; }); renderPanel(); } }, t('reset')),
    h('div', { className: 'labels' }, ...labelsOf(w).map(l => h('button', { type: 'button', className: 'link soft', onclick: () => setMark(l, 'in') }, l))),
    w.issue && h('p', {}, h('a', { href: `https://github.com/Ege-BULUT/amoled-live/issues/${w.issue}`, target: '_blank', rel: 'noopener' }, `${t('like')} ${w.likes.all}`)),
    h('p', { className: 'soft' }, [w.off != null && t('off', Math.round(w.off * 100)), w.bytes && t('size', Math.ceil(w.bytes / 1024))].filter(Boolean).join(', ')),
    ...(remixes.length ? [h('h3', {}, t('remixes')), ...remixes.map(r => h('p', {}, h('button', { type: 'button', className: 'link', onclick: () => select(r.manifest.id) }, r.manifest.title), ` ${t('by', r.manifest.author)}`))] : []),
    state.app && h('div', { className: 'foot' },
      h('button', { type: 'button', className: 'link', onclick: () => remix(id) }, t('remix')),
      owned && h('button', { type: 'button', className: 'link danger', onclick: () => remove(id) }, t('remove'))),
  ].filter(Boolean));
}

// --- actions

async function attempt(work) {
  try { return await work(); } catch (e) { toast(t('failed', e.message)); return null; }
}
async function update(work) {
  const done = await attempt(work);
  await refresh();
  render();
  renderPanel();
  return done !== null;
}
const apply = id => update(() => api('apply', { id }));
const install = id => update(async () => {
  await api('install', { id });
  if (state.saved[id]) await api('tune', { id, ...state.saved[id] });
  return true;
});
function favorite(id) {
  const on = !state.favorites.has(id);
  return update(() => {
    if (state.app) return api('favorite', { id, on });
    if (on) state.favorites.add(id); else state.favorites.delete(id);
    localStorage.favorites = JSON.stringify([...state.favorites]);
    return true;
  });
}
async function remove(id) {
  const title = find(id).manifest.title;
  if (!await update(() => api('delete', { id }))) return;
  if (!find(id)) { state.selected = null; renderPanel(); }
  toast(t('removed', title), t('undo'), () => update(() => api('restore', { id })));
}
function remix(id) {
  const m = find(id).manifest, dialog = $('dialog');
  const title = h('input', { type: 'text', required: true, maxLength: 60, value: `${m.title} remix` });
  const author = h('input', { type: 'text', required: true, maxLength: 40, value: localStorage.name ?? '' });
  dialog.replaceChildren(h('form', { method: 'dialog', onsubmit: async e => {
    if (e.submitter?.value === 'cancel') return;
    e.preventDefault();
    localStorage.name = author.value;
    const name = slugOf(title.value);
    const made = await update(() => api('remix', { from: id, id: name, title: title.value, author: author.value, ...settings(id) }));
    if (made) show(name, t('remixDone', title.value));
  } }, h('p', { className: 'soft' }, t('remixHint')), h('label', {}, t('remixTitle'), title), h('label', {}, t('yourName'), author),
  h('div', { className: 'actions' }, h('button', { className: 'main' }, t('create')), h('button', { value: 'cancel', formNoValidate: true }, t('cancel')))));
  dialog.showModal();
  title.select();
}

// "Gece Şatosu 2" -> "gece-satosu-2"
function slugOf(title) {
  const slug = title.toLowerCase().replaceAll('ı', 'i').normalize('NFD').replace(/\p{M}/gu, '').replace(/[^a-z0-9]+/g, '-').slice(0, 40).replace(/^-+|-+$/g, '');
  return slug.length < 3 ? `my-${Date.now().toString(36)}` : slug;
}
async function show(id, message) {
  $('dialog').close();
  state.tab = 'installed';
  render();
  select(id);
  toast(message);
}

function makeFromPicture() {
  const file = h('input', { type: 'file', required: true, accept: 'image/*,video/*' });
  const title = h('input', { type: 'text', required: true, maxLength: 60 });
  const author = h('input', { type: 'text', required: true, maxLength: 40, value: localStorage.name ?? '' });
  const go = h('button', { className: 'main' }, t('create'));
  file.onchange = () => { title.value ||= file.files[0]?.name.replace(/\.[^.]+$/, '').slice(0, 60) ?? ''; };
  $('dialog').replaceChildren(h('form', { method: 'dialog', onsubmit: async e => {
    if (e.submitter?.value === 'cancel') return;
    e.preventDefault();
    localStorage.name = author.value;
    go.disabled = true;
    go.textContent = t('working');
    const picked = file.files[0], id = slugOf(title.value);
    const made = await update(async () => {
      const video = picked.type.startsWith('video/');
      await send(video ? await framesOf(picked) : new Uint8Array(await picked.arrayBuffer()));
      return api('import', { id, title: title.value, author: author.value, kind: picked.name.split('.').pop().toLowerCase() });
    });
    go.disabled = false;
    go.textContent = t('create');
    if (made) show(id, t('remixDone', title.value));
  } }, h('h2', {}, t('makeTitle')), h('p', { className: 'soft' }, t('makeHint')),
  h('label', {}, t('file'), file), h('label', {}, t('wallpaperName'), title), h('label', {}, t('yourName'), author),
  h('div', { className: 'actions' }, go, h('button', { value: 'cancel', formNoValidate: true }, t('cancel')))));
  $('dialog').showModal();
}
async function send(bytes) {
  const url = await new Promise(done => { const r = new FileReader(); r.onload = () => done(r.result); r.readAsDataURL(new Blob([bytes])); });
  window.ipc.postMessage(url.slice(url.indexOf(',') + 1));
}
// The webview already knows how to decode video, so no ffmpeg is needed here.
async function framesOf(file, fps = 12, seconds = 12, side = 320) {
  const video = h('video', { muted: true, playsInline: true, preload: 'auto', src: URL.createObjectURL(file) });
  const on = name => new Promise((ok, fail) => { video.addEventListener(name, ok, { once: true }); video.addEventListener('error', () => fail(new Error(video.error?.message || 'video')), { once: true }); });
  await on('loadeddata');
  const scale = Math.min(1, side / Math.max(video.videoWidth, video.videoHeight));
  const [w, height] = [video.videoWidth, video.videoHeight].map(n => Math.max(2, Math.floor(n * scale)));
  const count = Math.max(1, Math.min(Math.floor(video.duration * fps), fps * seconds, Math.floor((24 << 20) / (w * height * 2))));
  const ink = new OffscreenCanvas(w, height).getContext('2d', { willReadFrequently: true });
  const raw = new Uint16Array(w * height * count);
  for (let i = 0; i < count; i++) {
    const ready = on('seeked');
    video.currentTime = (i + 0.5) / fps;
    await ready;
    ink.drawImage(video, 0, 0, w, height);
    const px = ink.getImageData(0, 0, w, height).data;
    for (let p = 0, o = i * w * height; p < px.length; p += 4) raw[o++] = px[p] >> 3 << 11 | px[p + 1] >> 2 << 5 | px[p + 2] >> 3;
  }
  URL.revokeObjectURL(video.src);
  for (let i = raw.length - 1; i >= w * height; i--) raw[i] ^= raw[i - w * height];
  const body = await new Response(new Blob([raw]).stream().pipeThrough(new CompressionStream('deflate-raw'))).arrayBuffer();
  const head = new DataView(new ArrayBuffer(12));
  [...'AMED'].forEach((c, i) => head.setUint8(i, c.charCodeAt(0)));
  [w, height, count, fps].forEach((n, i) => head.setUint16(4 + i * 2, n, true));
  return new Uint8Array(await new Blob([head.buffer, body]).arrayBuffer());
}

let hide;
function toast(text, action, run) {
  clearTimeout(hide);
  const box = $('toast');
  box.replaceChildren(text, ...(action ? [h('button', { type: 'button', onclick: () => { box.hidden = true; run(); } }, action)] : []));
  box.hidden = false;
  hide = setTimeout(() => { box.hidden = true; }, action ? 9000 : 5000);
}

// --- context menu

let opener;
function openMenu(id, event) {
  const owned = state.installed.has(id), menu = $('menu');
  const item = (text, run, extra = '') => h('button', { type: 'button', role: 'menuitem', className: extra, onclick: () => { closeMenu(); run(); } }, text);
  opener = event.currentTarget;
  menu.replaceChildren(...[
    state.app && (owned ? item(t('apply'), () => { select(id); apply(id); }) : item(t('install'), () => { select(id); install(id); })),
    item(t(state.favorites.has(id) ? 'removeFavorite' : 'addFavorite'), () => favorite(id)),
    state.app && item(t('remix'), () => { select(id); remix(id); }),
    owned && h('hr'),
    owned && item(t('remove'), () => remove(id), 'danger'),
  ].filter(Boolean));
  menu.hidden = false;
  // From the keyboard there is no mouse position, so open on the tile itself.
  const box = opener.getBoundingClientRect();
  const x = event.clientX || box.left + 24, y = event.clientY || box.top + 24;
  menu.style.left = `${Math.min(x, innerWidth - menu.offsetWidth - 8)}px`;
  menu.style.top = `${Math.min(y, innerHeight - menu.offsetHeight - 8)}px`;
  menu.querySelector('button').focus();
}
function closeMenu(back) {
  $('menu').hidden = true;
  if (back) opener?.focus();
}
$('menu').addEventListener('keydown', e => {
  const items = [...e.currentTarget.querySelectorAll('button')], at = items.indexOf(document.activeElement);
  const to = { ArrowDown: at + 1, ArrowUp: at - 1, Home: 0, End: -1 }[e.key];
  if (e.key === 'Escape' || e.key === 'Tab') { e.preventDefault(); closeMenu(true); }
  if (to !== undefined) { e.preventDefault(); items.at(to % items.length).focus(); }
});
$('menu').addEventListener('contextmenu', e => e.preventDefault());
addEventListener('pointerdown', e => {
  if (!$('menu').contains(e.target)) closeMenu();
  if (!$('filters').contains(e.target) && e.target !== $('show-filters')) $('filters').classList.remove('open');
});

// --- start

document.documentElement.lang = language;
$('query').placeholder = t('search');
$('query').ariaLabel = t('search');
$('show-filters').textContent = t('filters');
$('show-filters').onclick = () => $('filters').classList.toggle('open');
$('power').querySelector('span').textContent = t('power');
$('login').querySelector('span').textContent = t('login');
$('login').querySelector('input').onchange = e => update(() => api('autostart', { on: e.target.checked }));
$('power').querySelector('input').onchange = e => update(() => api('enabled', { on: e.target.checked }));
const options = (box, label, names, value, pick) => {
  box.ariaLabel = label;
  box.replaceChildren(...names.map(n => h('option', { value: n, selected: n === value }, t(n))));
  box.onchange = () => pick(box.value);
};
options($('sort'), t('sortBy'), ['hot', 'best', 'top', 'new'], state.sort, v => { state.sort = v; $('period').hidden = v !== 'top'; renderWall(); });
options($('period'), t('period'), ['day', 'week', 'month', 'year', 'all'], state.period, v => { state.period = v; renderWall(); });

let typing;
$('query').addEventListener('input', e => {
  state.query = e.target.value.trim();
  state.meaning = null;
  renderWall();
  clearTimeout(typing);
  if (state.query.length > 2) typing = setTimeout(async () => {
    const query = state.query, wanted = await embed(query), found = new Map();
    for (const w of everything()) {
      const m = w.manifest;
      w.vectors ??= await Promise.all([`${m.title} ${labelsOf(w).join(' ')} ${m.description}`, ...m.tags].map(embed));
      const [whole, ...tags] = w.vectors.map(v => closeness(wanted, v));
      found.set(m.id, (whole + Math.max(0, ...tags)) / 2);
    }
    if (query === state.query) { state.meaning = found; renderWall(); }
  }, 180);
});
document.addEventListener('visibilitychange', () => {
  if (document.hidden) { stage?.stop(); roaming?.stop(); } else if (state.selected && !calm.matches) stage?.start();
});

state.app = location.protocol === 'amoled:' || location.hostname === 'amoled.localhost';
$('power').hidden = $('make').hidden = !state.app;
$('make').textContent = t('make');
$('make').onclick = makeFromPicture;
try {
  const r = await fetch('index.json');
  if (!r.ok) throw new Error(await r.text());
  state.gallery = (await r.json()).wallpapers;
} catch (e) { state.problem = e.message; }
await attempt(refresh);
if (state.problem && state.installed.size) state.tab = 'installed';
render();
const start = state.applied ?? results().first[0]?.manifest.id;
if (start) select(start);
