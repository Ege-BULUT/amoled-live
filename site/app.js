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
  screens: [], target: null, span: false, backup: null, fresh: new Set(),
  marks: new Map(), sort: 'hot', period: 'week', query: '', meaning: null, selected: null, problem: null, loading: true,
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
    // Sliders moved on a wallpaper that is not installed exist only here.
    const tried = Object.entries(state.saved).filter(([id]) => !state.installed.has(id));
    Object.assign(state, { saved: { ...s.saved, ...Object.fromEntries(tried) }, applied: s.applied, enabled: s.enabled, autostart: s.autostart });
    Object.assign(state, { screens: s.screens ?? [], span: !!s.span, backup: s.backup ?? null });
    if (!state.screens.some(x => x.name === state.target)) state.target = null;
    Object.assign(state, { autoUpdate: s.auto_update, welcomed: s.welcomed, version: s.version, lock: s.lock });
  } else {
    state.favorites = new Set(JSON.parse(localStorage.favorites ?? '[]'));
  }
  $('power').querySelector('input').checked = state.enabled;
}

const nobody = { day: 0, week: 0, month: 0, year: 0, all: 0 };
function everything() {
  const known = new Set(state.gallery.map(w => w.manifest.id));
  const local = [...state.installed.values()].filter(w => !known.has(w.manifest.id))
    .map(w => ({ ...w, created: w.installed, likes: nobody, local: true }));
  // What is on this computer wins: its sliders are the ones that work here.
  return [...state.gallery.map(w => {
    const own = state.installed.get(w.manifest.id);
    return own ? { ...w, manifest: own.manifest, update: !!own.sha256 && own.sha256 !== w.sha256 } : w;
  }), ...local];
}
const find = id => everything().find(w => w.manifest.id === id);
// Somewhere on a screen right now.
const showing = id => state.enabled && (state.screens.some(s => s.own === id)
  || state.applied === id && (!state.screens.length || state.screens.some(s => !s.own)));
// Nothing left to do for "apply" on the chosen screen.
const settled = id => state.enabled && (state.target
  ? (state.screens.find(s => s.name === state.target).own ?? state.applied) === id
  : state.applied === id && !state.screens.some(s => s.own));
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

// The gallery makes two small pictures of every wallpaper: s/ stands still, t/ moves. The version
// in the address lets the apps keep them on disk, so a start downloads only what is new.
const touch = matchMedia('(hover: none)');
const small = (w, folder) => `${folder}/${w.manifest.id}.avif?v=${w.sha256.slice(0, 16)}`;

// Moving pictures cost memory, about 4 MB each. A mouse gets one at a time, a phone has few in view.
function picture(w) {
  const poster = `t/${w.manifest.id}.jpg`;
  const img = h('img', { src: w.local ? poster : small(w, touch.matches && !calm.matches ? 't' : 's'), alt: '', loading: 'lazy', decoding: 'async' });
  img.onerror = () => { if (!img.src.endsWith(poster)) img.src = poster; };
  return img;
}

function tile(w) {
  const m = w.manifest, id = m.id, owned = state.installed.has(id);
  const screen = h('span', { className: 'screen' }, picture(w),
    showing(id) ? h('em', {}, t('applied')) : state.fresh.has(id) && h('em', { className: 'fresh' }, t('fresh')));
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
      : state.tab === 'discover' && state.loading ? t('loading')
        : state.tab === 'discover' && state.problem ? t('offline', state.problem) : t('emptySearch');
  wall.replaceChildren(
    ...(state.screens.length > 1 ? [screensBar()] : []),
    first.length ? h('ul', { className: 'tiles' }, ...first.map(tile)) : h('p', { className: 'empty' }, empty),
    ...(rest.length ? [h('h2', {}, t('others')), h('ul', { className: 'tiles' }, ...rest.map(tile))] : []));
}

// A small map of the monitors. Pick one, and the next wallpaper goes there.
function screensBar() {
  const edge = (i, pick) => pick(...state.screens.map(s => s.rect[i] + (i > 1 ? s.rect[i - 2] : 0)));
  const [left, top, right, bottom] = [edge(0, Math.min), edge(1, Math.min), edge(2, Math.max), edge(3, Math.max)];
  const zoom = Math.min((state.backup ? 128 : 84) / (bottom - top), 380 / (right - left));
  const [width, height] = [(right - left) * zoom, (bottom - top) * zoom];
  const cover = Math.max(width / 16, height / 9);
  const map = h('div', { className: 'map', style: `width:${width}px;height:${height}px` }, ...state.screens.map((s, i) => {
    const [x, y, w, hh] = [(s.rect[0] - left) * zoom, (s.rect[1] - top) * zoom, s.rect[2] * zoom, s.rect[3] * zoom];
    // A phone screen without a wallpaper from here shows the person's own picture.
    const lock = s.name === 'lock', label = state.backup || lock ? t(s.name) : '';
    const own = state.backup && (!s.on || !state.enabled || (s.own ?? state.applied ?? '*') === '*');
    const shown = state.enabled && (s.own ?? state.applied), wide = state.span && !s.own && !lock;
    const picture = own ? (state.backup.home ? `background-image:url("b/${s.name === 'lock' && state.backup.lock ? 'lock' : 'home'}");` : '')
      : shown ? `background-image:url("t/${shown}.jpg");` + (wide
      ? `background-size:${16 * cover}px ${9 * cover}px;background-position:${(width - 16 * cover) / 2 - x}px ${(height - 9 * cover) / 2 - y}px;` : '') : '';
    return h('button', {
      type: 'button', 'aria-pressed': String(state.target === s.name), 'aria-label': label || `${t('screen', i + 1)}, ${s.size.join(' × ')}`, title: s.size.join(' × '),
      style: `left:${x}px;top:${y}px;width:${w}px;height:${hh}px;${picture}`,
      onclick: () => { state.target = state.target === s.name ? null : s.name; render(); renderPanel(); },
    }, h('b', { className: lock ? 'lock' : '' }, label || String(i + 1)));
  }));
  const target = state.screens.find(s => s.name === state.target);
  if (state.backup) return phoneBar(map, target);
  return h('div', { className: 'screens' }, map, h('div', {},
    h('p', {}, target ? t(target.name === 'lock' ? 'toLockOnly' : 'toScreen', state.screens.indexOf(target) + 1) : t('toAll')),
    target ? h('p', {},
      h('button', { type: 'button', className: 'link soft', onclick: () => { state.target = null; render(); renderPanel(); } }, t('allScreens')),
      target.own && h('button', { type: 'button', className: 'link soft', onclick: () => update(() => api('follow', { screen: target.name })) }, t('follow')))
      : state.screens.filter(s => s.name !== 'lock').length > 1 && h('label', { className: 'switch' }, h('input', { type: 'checkbox', role: 'switch', checked: state.span, onchange: e => update(() => api('span', { on: e.target.checked })) }), t('span'))));
}

// The phone's two screens, and the way back to the person's own wallpaper.
function phoneBar(map, target) {
  const link = (label, onclick) => h('button', { type: 'button', className: 'link soft', onclick }, t(label));
  const { saved } = state.backup, ours = state.screens.some(s => s.on);
  return h('div', { className: 'screens phone' }, map, h('div', {},
    h('p', {}, t(target ? (target.name === 'home' ? 'toHome' : 'toLock') : 'toBoth')),
    h('p', {},
      target && link('bothScreens', () => { state.target = null; render(); renderPanel(); }),
      target?.on && state.backup.home && target.own !== '*' && link('ownPicture', () => update(() => api('follow', { screen: target.name, picture: true }))),
      target?.own && state.applied && link('follow', () => update(() => api('follow', { screen: target.name }))),
      saved && ours ? link('putBack', putBack) : !saved && !ours && link('backUp', () => keepOld(false)))));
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
      // The apps check a package against the signed index themselves, before the page gets it.
      return unpack(await r.arrayBuffer(), state.app || state.installed.has(id) ? null : w.sha256);
    }));
    packages.get(id).catch(() => packages.delete(id));
  }
  return packages.get(id);
};
const settings = id => state.saved[id] ?? { params: {}, rows: null };

let roaming, timer, settle;
function hover(id, screen) {
  clearTimeout(timer);
  roaming?.stop();
  roaming?.canvas.remove();
  settle?.();
  settle = null;
  if (!id || calm.matches) return;
  // In the apps a look downloads no package: only what is installed runs live.
  if (state.app && !state.installed.has(id)) {
    const img = screen.querySelector('img'), still = img.src;
    settle = () => { img.src = still; };
    img.src = small(find(id), 't');
    return;
  }
  timer = setTimeout(async () => {
    try {
      const w = find(id), data = await files(w);
      if (!roaming || roaming.lost) roaming = new Engine(h('canvas'));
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
    if (!stage || stage.lost) {
      stage = new Engine(h('canvas', { 'aria-hidden': 'true' }));
      stage.onlost = () => setTimeout(() => select(state.selected), 500);
    }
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
  const m = w.manifest, id = m.id, owned = state.installed.has(id), live = settled(id);
  const rows = settings(id).rows ?? m.rows ?? null, parent = m.remixOf && find(m.remixOf);
  const size = value => range(t('canvas'), value, 24, 200, 1, v => t('characters', v), v => change(id, s => { s.rows = v; }));
  const remixes = everything().filter(r => r.manifest.remixOf === id);
  const old = panel.querySelector('.stage');
  panel.setAttribute('aria-label', t('details'));
  panel.replaceChildren(...[
    h('button', { type: 'button', className: 'close', 'aria-label': t('close'), onclick: () => { state.selected = null; render(); renderPanel(); } }, '×'),
    old?.dataset.id === id ? old : h('div', { className: 'stage', 'data-id': id }),
    h('h2', {}, m.title),
    h('p', { className: 'soft' }, t('by', m.author)),
    m.remixOf && h('p', {}, parent ? h('button', { type: 'button', className: 'link', onclick: () => select(m.remixOf) }, t('remixOf', parent.manifest.title)) : t('remixOf', m.remixOf)),
    h('p', {}, m.description),
    h('div', { className: 'actions' },
      state.app && (owned
        ? h('button', { type: 'button', className: 'main', disabled: live, onclick: () => apply(id) }, t(live ? 'applied' : 'apply'))
        : h('button', { type: 'button', className: 'main', onclick: e => { e.target.disabled = true; e.target.textContent = t('installing'); install(id); } }, t('install'))),
      w.update && h('button', { type: 'button', onclick: () => install(id) }, t('update')),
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
async function apply(id) {
  if (state.backup && !state.backup.fresh && !await keepOld(true)) return refresh();
  return update(() => api('apply', { id, ...(state.target && { screen: state.target }) }));
}
async function power(on) {
  const newest = () => [...state.installed.values()].sort((a, b) => b.installed - a.installed)[0]?.manifest.id;
  if (on && !state.applied && !state.screens.some(s => s.own)) {
    const id = state.installed.has(state.selected) ? state.selected : newest();
    if (id) return apply(id);
    toast(t('pickFirst'));
    return refresh();
  }
  if (!on && state.backup?.saved) return putBack();
  if (on && state.backup && !state.backup.fresh && !await keepOld(true)) return refresh();
  return update(() => api('enabled', { on }));
}
async function putBack() {
  if (await update(() => api('putback'))) toast(t('isBack'));
}

// Android forgets the old wallpaper, so offer a copy first. True: go on, false: the person changed their mind.
let looksAgain; // runs when the person comes back from Android's own screens
function keepOld(next) {
  const dialog = $('dialog');
  return new Promise(done => {
    const end = answer => { looksAgain = null; dialog.onclose = null; dialog.close(); done(answer); };
    const button = (label, onclick, className = '') => h('button', { type: 'button', className, onclick }, t(label));
    const ready = () => {
      const { home, lock, live } = state.backup;
      dialog.replaceChildren(h('form', {}, h('h2', {}, t('backupDone')),
        home || lock ? h('div', { className: 'kept' }, ...['home', 'lock'].filter(s => state.backup[s]).map(s =>
          h('figure', {}, h('img', { src: `b/${s}?${Date.now()}`, alt: '' }), h('figcaption', {}, t(s))))) : null,
        live ? h('p', {}, t('backupLive', live)) : h('p', { className: 'soft' }, t(home ? 'backupLook' : 'backupNone')),
        home && !lock ? h('p', { className: 'soft' }, t('sameAsHome')) : null,
        h('div', { className: 'actions' }, button(next ? 'goOn' : 'close', () => end(true), 'main'), button('backupPick', pick))));
    };
    const took = async () => { await refresh(); if (state.backup.fresh) { looksAgain = null; render(); ready(); } };
    const take = async () => { looksAgain = async () => { if (state.backup.allowed) await take(); }; if (await attempt(() => api('backup'))) await took(); };
    const pick = () => { looksAgain = took; attempt(() => api('pick')); };
    dialog.replaceChildren(h('form', {}, h('h2', {}, t('backupTitle')), h('p', {}, t('backupWhy')),
      state.backup.allowed ? null : h('p', { className: 'soft' }, t('backupAccess')),
      h('div', { className: 'choices' }, button('backupDo', take, 'main'), button('backupPick', pick),
        next && button('backupSkip', () => end(true)), button('cancel', () => end(false)))));
    dialog.onclose = () => { looksAgain = null; done(false); };
    dialog.showModal();
  });
}
const install = id => update(async () => {
  await api('install', { id });
  packages.delete(id);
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
  const was = { all: state.applied === id, screens: state.screens.filter(s => s.own === id).map(s => s.name) };
  if (!await update(() => api('delete', { id }))) return;
  packages.delete(id);
  if (!find(id)) { state.selected = null; renderPanel(); }
  toast(t('removed', title), t('undo'), () => update(() => api('restore', { id, ...was })));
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
  packages.delete(id);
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
      const moving = /gif|webp/.test(picked.type);
      const still = !video && !moving && await pictureOf(picked).catch(() => null);
      await send(video ? await framesOf(picked) : still || new Uint8Array(await picked.arrayBuffer()));
      return api('import', { id, title: title.value, author: author.value, kind: still ? 'png' : picked.name.split('.').pop().toLowerCase() });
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
// Phone photos come sideways or as HEIC. The webview can read both.
async function pictureOf(file) {
  const bitmap = await createImageBitmap(file), scale = Math.min(1, 1024 / Math.max(bitmap.width, bitmap.height));
  const canvas = new OffscreenCanvas(Math.max(2, bitmap.width * scale), Math.max(2, bitmap.height * scale));
  canvas.getContext('2d').drawImage(bitmap, 0, 0, canvas.width, canvas.height);
  return new Uint8Array(await (await canvas.convertToBlob({ type: 'image/png' })).arrayBuffer());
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
const box = $('toast');
function toast(text, action, run) {
  clearTimeout(hide);
  // An open dialog covers the rest of the page, so the message goes inside it.
  ($('dialog').open ? $('dialog') : document.body).append(box);
  box.replaceChildren(text, ...(action ? [h('button', { type: 'button', onclick: () => { box.hidden = true; run(); } }, action)] : []));
  box.hidden = false;
  hide = setTimeout(() => { box.hidden = true; }, action ? 9000 : 5000);
}

// --- settings, also the first thing a new person sees

function preferences(first = false) {
  const dialog = $('dialog');
  const option = (name, label, hint, on) => h('label', { className: 'option' },
    h('input', { type: 'checkbox', role: 'switch', name, checked: on }), h('span', {}, t(label), h('small', {}, t(hint))));
  dialog.replaceChildren(h('form', { method: 'dialog', onsubmit: e => {
    if (e.submitter?.value === 'cancel') return;
    const { login, updates, lock } = e.target.elements, moved = login && login.checked !== state.autostart;
    const locks = lock && lock.checked !== state.lock.on;
    update(async () => {
      if (moved) await api('autostart', { on: login.checked });
      if (locks) {
        await api('lockscreen', { on: lock.checked });
        if (lock.checked && state.lock.choose) toast(t('lockChoose'));
      }
      await api('auto_update', { on: updates.checked });
      return true;
    }).then(done => done && first && updates.checked && selfUpdate());
  } }, h('h2', {}, t(first ? 'welcome' : 'settings')), first && h('p', {}, t(state.backup ? 'welcomePhone' : 'welcomeDesktop')),
  // Android starts its own wallpapers, so it reports no such setting.
  state.autostart !== undefined && option('login', 'login', 'loginHint', first || state.autostart),
  !first && state.lock && option('lock', 'lockOption', state.lock.choose ? 'lockMac' : 'lockWindows', state.lock.on),
  option('updates', 'updates', state.backup ? 'updatesPhone' : 'updatesHint', state.autoUpdate),
  !first && h('p', { className: 'soft' }, t('version', state.version), ' ', h('button', { type: 'button', className: 'link soft', onclick: () => selfUpdate(true) }, t('checkNow'))),
  h('div', { className: 'actions' }, h('button', { className: 'main' }, t(first ? 'start' : 'save')), !first && h('button', { value: 'cancel' }, t('cancel')))));
  dialog.showModal();
}

// Looks for a newer program. Unasked, it speaks up only when there is one.
async function selfUpdate(asked = false) {
  if (asked) toast(t('checking'));
  let found;
  try { found = await api('update'); } catch (e) { return asked ? toast(t('failed', e.message)) : console.warn(e); }
  const offer = {
    ready: [state.backup ? 'updateReadyPhone' : 'updateReady', state.backup ? 'installNow' : 'restart', () => attempt(() => api('restart'))],
    manual: ['updateManual', 'download', () => open('https://github.com/Ege-BULUT/amoled-live/releases/latest')],
  }[found.state];
  if (!offer) return asked && toast(t('upToDate', found.version));
  const [text, action, run] = offer;
  toast(t(text, found.version), t(action), run);
  // The notice goes away after a few seconds. This button stays.
  Object.assign($('update'), { hidden: false, textContent: t('updateNow'), onclick: run });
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
$('settings').textContent = t('settings');
$('settings').onclick = () => preferences();
$('power').querySelector('input').onchange = e => power(e.target.checked);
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
$('power').hidden = !state.app;
$('make').hidden = !state.app || !window.ipc; // the Android app has no way to receive a file yet
$('make').textContent = t('make');
$('make').onclick = makeFromPicture;
// What is on this computer shows at once, however slow the network is.
await attempt(refresh);
$('settings').hidden = !state.app;
if (state.app && state.welcomed === false) preferences(true);
else if (state.app && state.autoUpdate) selfUpdate();
if (state.installed.size) state.tab = 'installed';
render();
const narrow = matchMedia('(max-width: 760px)'); // there the panel covers the wall
if (state.applied && !narrow.matches) select(state.applied);
const early = state.tab;
// Asks the gallery for its list, a few KB, and notices what was not there the last time.
let asked, list = '';
async function look() {
  asked = Date.now();
  const r = await fetch('index.json');
  if (!r.ok) throw new Error(await r.text());
  const text = await r.text();
  if (text === list) return false;
  list = text;
  state.gallery = JSON.parse(text).wallpapers;
  const ids = state.gallery.map(w => w.manifest.id), known = localStorage.known && new Set(JSON.parse(localStorage.known));
  localStorage.known = JSON.stringify(ids);
  const fresh = known ? ids.filter(id => !known.has(id)) : [];
  fresh.forEach(id => state.fresh.add(id));
  if (state.app && fresh.length) toast(t('freshCount', fresh.length), t('see'), () => { state.tab = 'discover'; $('sort').value = state.sort = 'new'; $('period').hidden = true; render(); });
  return true;
}
try { await look(); } catch (e) { state.problem = e.message; }
state.loading = false;
if (!state.problem && state.tab === early) state.tab = 'discover';
render();
const start = state.selected ?? results().first[0]?.manifest.id;
if (start && !narrow.matches) select(start);
// Monitors come and go while the window is in the background.
async function again() {
  if (!state.app) return;
  const before = JSON.stringify([state.screens, state.applied, state.enabled]);
  await refresh().catch(() => {});
  if (JSON.stringify([state.screens, state.applied, state.enabled]) !== before) { render(); renderPanel(); }
  await looksAgain?.();
  if (Date.now() - asked > 10 * 60_000 && await look().catch(() => false)) { state.problem = null; render(); }
}
addEventListener('focus', again);
// Android needs a moment before it reports the wallpaper that was just set.
document.addEventListener('visibilitychange', () => { if (!document.hidden) { again(); setTimeout(again, 1500); } });
