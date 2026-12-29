// Drives the page in a real browser against a stand-in for the desktop app.
// Needs dist/ (amoled index) and Playwright:
//   PLAYWRIGHT=/path/to/playwright/index.js CHROMIUM=/path/to/chromium node tools/drive-page.js [screenshot folder]
import fs from 'node:fs';
import path from 'node:path';

const { chromium } = (await import(process.env.PLAYWRIGHT ?? 'playwright')).default;
const shots = process.argv[2];
const read = p => ['dist', 'site'].map(root => path.join(root, p)).find(f => fs.existsSync(f));
const types = { html: 'text/html', js: 'text/javascript', css: 'text/css', json: 'application/json', jpg: 'image/jpeg', avif: 'image/avif', png: 'image/png', woff2: 'font/woff2' };
(async () => {
  const b = await chromium.launch({ executablePath: process.env.CHROMIUM, args: process.platform === 'darwin' ? ['--use-angle=metal'] : [] });
  const ctx = await b.newContext({ viewport: { width: 1440, height: 860 }, locale: 'tr-TR' });
  const page = await ctx.newPage(), log = [];
  page.on('console', m => ['error', 'warning'].includes(m.type()) && log.push(m.text()));
  page.on('pageerror', e => log.push('PAGE ' + e.message));
  const index = JSON.parse(fs.readFileSync('dist/index.json'));
  const store = { installed: [], favorites: [], saved: {}, applied: null, enabled: false, autostart: false, auto_update: true, welcomed: false, version: '1.0.0', lock: { on: false, choose: true }, span: false, screens: [] }, calls = [];
  const own = (screen, id) => { store.screens.find(x => x.name === screen).own = id; };
  let delay = 0;
  await page.route('**/*', async r => {
    const u = new URL(r.request().url()), p = u.pathname.slice(1) || 'index.html';
    if (p.startsWith('api/')) {
      const name = p.slice(4), d = JSON.parse(u.searchParams.get('d')); if (name !== 'state') calls.push([name, d]);
      if (name === 'state') return r.fulfill({ json: store });
      if (name === 'install') store.installed.push({ manifest: index.wallpapers.find(w => w.manifest.id === d.id).manifest, installed: 1 });
      if (name === 'apply') { store.enabled = true; store.screens.forEach(x => { x.on = true; }); if (d.screen) own(d.screen, d.id); else { store.applied = d.id; store.screens.forEach(x => { x.own = null; }); } }
      if (name === 'auto_update') Object.assign(store, { auto_update: d.on, welcomed: true });
      if (name === 'autostart') store.autostart = d.on;
      if (name === 'lockscreen') {
        store.lock.on = d.on;
        store.screens = d.on ? [{ name: 'One', rect: [0, 0, 1440, 900], size: [2880, 1800], own: null }, { name: 'lock', rect: [1656, 0, 1440, 900], size: [2880, 1800], own: null }] : [];
      }
      if (name === 'update') return r.fulfill({ json: { state: 'ready', version: '1.1.0' } });
      if (name === 'follow') own(d.screen, null);
      if (name === 'backup') Object.assign(store.backup, { saved: true, fresh: true, home: true });
      if (name === 'putback') { store.enabled = false; store.screens.forEach(x => { x.on = false; }); }
      if (name === 'span') store.span = d.on;
      if (name === 'remix') return r.fulfill({ status: 400, body: 'that name is taken' });
      if (name === 'favorite') store.favorites = store.favorites.filter(f => f !== d.id).concat(d.on ? [d.id] : []);
      if (name === 'delete') { store.gone = store.installed.find(w => w.manifest.id === d.id); store.installed = store.installed.filter(w => w !== store.gone); if (store.applied === d.id) store.applied = null; store.screens.forEach(x => { if (x.own === d.id) x.own = null; }); }
      if (name === 'restore') { store.installed.push(store.gone); if (d.all) store.applied = d.id; d.screens.forEach(x => own(x, d.id)); }
      if (name === 'tune') store.saved[d.id] = { params: d.params, rows: d.rows };
      return r.fulfill({ json: { ok: true } });
    }
    if (p.startsWith('b/')) return r.fulfill({ path: 'dist/t/perigee.jpg' });
    if (p === 'index.json' && delay) await new Promise(r => setTimeout(r, delay));
    const f = read(p);
    return f ? r.fulfill({ body: fs.readFileSync(f), contentType: types[p.split('.').pop()] ?? 'application/octet-stream' }) : r.fulfill({ status: 404, body: 'nope' });
  });
  let failed = 0;
  const check = (name, ok) => { if (!ok) failed++; console.log(ok ? 'ok  ' : 'FAIL', name); };
  const shot = name => shots && page.screenshot({ path: `${shots}/${name}.png` });
  const count = s => page.locator(s).count();
  await page.goto('http://amoled.localhost/');
  await page.waitForSelector('.tile'); await page.waitForTimeout(1500);
  const { wallpapers } = JSON.parse(fs.readFileSync('dist/index.json', 'utf8'));
  check('a tile for every wallpaper', await count('.tile') === wallpapers.length);
  // every wallpaper must compile and draw in WebGL
  const drawn = await page.evaluate(async list => {
    const { Engine, unpack } = await import('./engine.js'); const out = [];
    const c = document.createElement('canvas'); c.style.cssText = 'position:fixed;width:640px;height:360px;left:0;top:0'; document.body.append(c);
    const e = new Engine(c);
    for (const w of list) {
      try {
        await e.load(w.manifest, await unpack(await (await fetch(`p/${w.manifest.id}.amoled`)).arrayBuffer(), w.sha256));
        for (let i = 0; i < 90; i++) e.draw(1 / 30);
        const px = new Uint8Array(c.width * c.height * 4); e.gl.readPixels(0, 0, c.width, c.height, e.gl.RGBA, e.gl.UNSIGNED_BYTE, px);
        const lit = px.filter((v, i) => i % 4 < 3 && v > 40).length, err = e.gl.getError();
        out.push([w.manifest.id, lit, err]);
      } catch (x) { out.push([w.manifest.id, 'ERR ' + x.message.slice(0, 200)]); }
    }
    c.remove(); return out;
  }, index.wallpapers);
  for (const d of drawn) if (typeof d[1] === 'string' || d[1] < 200 || d[2]) console.log('FAIL webgl', d.join(' '));
  check('all draw in WebGL', drawn.every(d => d[1] > 200 && !d[2]));
  const tile = id => page.locator(`.tile[data-id="${id}"]`);
  check('the first window asks before anything updates itself', await page.locator('dialog .option').count() === 2 && !calls.length); await shot('welcome');
  await page.locator('dialog .main').click(); await page.waitForTimeout(400);
  check('its answers are kept', store.autostart && store.auto_update && store.welcomed);
  check('a new version offers a restart', (await page.locator('#toast').textContent()).includes('1.1.0'));
  await page.locator('#toast button').click(); await page.waitForTimeout(200);
  check('and restarts', calls.at(-1)[0] === 'restart');
  await shot('update'); calls.length = 0;
  await page.locator('#update').click(); await page.waitForTimeout(200);
  check('a button for it stays after the notice', !await page.locator('#toast').isVisible() && calls.at(-1)?.[0] === 'restart');
  await page.locator('#settings').click(); await page.locator('dialog [name=updates]').uncheck(); await shot('settings');
  await page.locator('dialog .main').click(); await page.waitForTimeout(300);
  check('updates can be switched off', store.auto_update === false);
  await page.locator('#settings').click(); await page.locator('dialog [name=lock]').check(); await page.locator('dialog .main').click(); await page.waitForTimeout(400);
  check('the lock screen stands on the map, and a Mac says where to choose it', store.lock.on && await page.locator('.map button').count() === 2 && !await page.locator('.screens .switch').count() && (await page.locator('#toast').textContent()).includes('amoled-live'));
  await page.locator('.map button').nth(1).click(); await shot('lockscreen');
  check('and can have a wallpaper of its own', (await page.locator('.screens').textContent()).includes('kilit ekranına'));
  await page.locator('#settings').click(); await page.locator('dialog [name=lock]').uncheck(); await page.locator('dialog .main').click(); await page.waitForTimeout(400);
  check('switched off, it leaves the map', !store.lock.on && !await page.locator('.map').count());
  calls.length = 0;
  await tile('widow-walk').click(); await page.waitForTimeout(300);
  check('click on not installed does not apply', !calls.length);
  await page.locator('#panel .main').click(); await page.waitForTimeout(500);
  check('installed has green frame', await count('.tile.owned') === 1);
  await tile('widow-walk').click(); await page.waitForTimeout(400);
  check('click on installed applies', store.applied === 'widow-walk');
  await tile('visor').click({ button: 'right' }); await page.waitForTimeout(150);
  await shot('menu');
  check('menu for not installed', (await page.locator('#menu button').allTextContents()).join('|') === 'Yükle|Favorilere ekle|Remix yap');
  await page.locator('#menu button', { hasText: 'Favorilere' }).click(); await page.waitForTimeout(300);
  await page.locator('#tabs button', { hasText: 'Favoriler' }).click();
  check('favorites tab', await count('.tile') === 1);
  await tile('visor').click({ button: 'right' }); await page.locator('#menu button', { hasText: 'Yükle' }).click(); await page.waitForTimeout(400);
  await page.locator('#tabs button', { hasText: 'Yüklü' }).click();
  check('installed from favorites', await count('.tile') === 2);
  await tile('visor').click({ button: 'right' }); await page.locator('#menu .danger').click(); await page.waitForTimeout(400);
  check('delete from menu', await count('.tile') === 1);
  await page.locator('#toast button').click(); await page.waitForTimeout(400);
  check('undo delete', await count('.tile') === 2);
  await tile('visor').click(); await page.waitForTimeout(300);
  await page.locator('#panel input[type=range]').first().fill('60'); await page.waitForTimeout(300);
  check('canvas size slider saves', store.saved.visor?.rows === 60);
  await page.locator('#tabs button', { hasText: 'Keşfet' }).click();
  await page.locator('.mark[data-label=gothic]').click(); check('include', await count('.tile') === 4);
  await page.locator('.mark[data-label=cathedral]').click({ button: 'right' }); await page.waitForTimeout(200);
  check('include + exclude shows the rest behind', await count('#wall h2') === 1);
  await shot('filters');
  await page.locator('#filters .link').click();
  await page.fill('#query', 'arachnid'); await page.waitForTimeout(1500);
  console.log('arachnid ->', await page.locator('.tile').evaluateAll(l => l.map(e => e.dataset.id)));
  await page.fill('#query', 'soldier in armor'); await page.waitForTimeout(800);
  console.log('soldier in armor ->', await page.locator('.tile').evaluateAll(l => l.map(e => e.dataset.id)));
  await page.fill('#query', ''); await page.waitForTimeout(200);

  // --- three monitors
  store.screens = [[0, 1440, 900], [1440, 1920, 1080], [3360, 1920, 1080]].map(([x, w, h], i) => ({ name: `M${i}`, rect: [x, 0, w, h], size: [w, h], own: null }));
  store.applied = 'widow-walk'; store.enabled = true;
  const reopen = async () => { await page.reload(); await page.waitForSelector('.tile'); await page.waitForTimeout(700); };
  await reopen();
  check('a map with three screens', await count('.map button') === 3);
  await page.locator('.map button').nth(1).click();
  await tile('visor').click(); await page.waitForTimeout(400);
  check('a wallpaper for one screen only', store.screens[1].own === 'visor' && store.applied === 'widow-walk');
  check('both are marked as in use', await count('.tile em') === 2);
  await shot('screens');
  await tile('visor').click({ button: 'right' }); await page.locator('#menu .danger').click(); await page.waitForTimeout(400);
  await page.locator('#toast button').click(); await page.waitForTimeout(400);
  check('undo puts it back on its screen', store.screens[1].own === 'visor' && store.applied === 'widow-walk');
  await page.locator('.screens .link', { hasText: 'Diğerleriyle' }).click(); await page.waitForTimeout(300);
  check('a screen follows the others again', store.screens[1].own === null);
  await page.locator('.map button').nth(1).click();
  await page.locator('.screens .switch').click(); await page.waitForTimeout(300);
  check('spread over all screens', store.span === true);
  await shot('spread');

  // --- things that broke before
  await tile('moth-lamp').click(); await page.waitForTimeout(300);
  await page.locator('#panel input[type=range]').first().fill('61');
  await page.locator('#panel .actions button').last().click(); await page.waitForTimeout(400);
  check('sliders survive on a wallpaper that is not installed', await page.locator('#panel input[type=range]').first().inputValue() === '61');
  await page.locator('#panel .foot .link').first().click();
  await page.locator('dialog input').nth(1).fill('Ayşe'); await page.locator('dialog .main').click(); await page.waitForTimeout(300);
  check('an error shows inside the open dialog', await page.locator('dialog #toast').isVisible());
  await page.keyboard.press('Escape');
  check('previews recover from a lost GPU context', await page.evaluate(async () => {
    const old = document.querySelector('.stage canvas');
    old.getContext('webgl2').getExtension('WEBGL_lose_context').loseContext();
    await new Promise(r => setTimeout(r, 1500));
    const now = document.querySelector('.stage canvas');
    return now !== old && !now.getContext('webgl2').isContextLost();
  }));
  check('state.glsl sees a new click', await page.evaluate(async () => {
    const { Engine } = await import('./engine.js'), ages = [];
    const e = new Engine(document.createElement('canvas'));
    Object.assign(e, { manifest: { params: [], fps: 30, scale: 1 }, data: { set: v => v.length === 12 && ages.push([v[10], v[11]]) }, uniforms: null, clickAge: 1e6, time: 0, pass() {}, rows: null });
    e.gl.bufferData = () => {};
    e.canvas.dispatchEvent(new PointerEvent('pointerdown', { button: 0 }));
    e.draw(1 / 30); e.draw(1 / 30);
    return ages[0][0] < ages[0][1] && ages[1][0] >= ages[1][1];
  }));
  delay = 3000;
  await page.reload(); await page.waitForTimeout(1200);
  check('installed wallpapers show before a slow gallery answers', await count('.tile.owned') === store.installed.length);
  delay = 0;
  store.installed[0].sha256 = 'older'; await reopen();
  await tile(store.installed[0].manifest.id).click(); await page.waitForTimeout(300);
  check('an update is offered', await page.locator('#panel .actions button', { hasText: 'Güncelle' }).count() === 1);

  // --- what is new in the gallery
  await page.evaluate(() => { localStorage.known = JSON.stringify(JSON.parse(localStorage.known).filter(id => id !== 'perigee')); });
  await reopen();
  check('a new wallpaper is announced', await page.locator('#toast').isVisible() && await tile('perigee').locator('em').textContent() === 'Yeni');
  await reopen();
  check('and only once', !await page.locator('#toast').isVisible());
  if (fs.existsSync('dist/s/perigee.avif')) {
    const shown = () => tile('perigee').locator('img').evaluate(i => new URL(i.currentSrc).pathname + ' ' + i.naturalWidth);
    const packages = []; page.on('request', r => r.url().includes('/p/') && packages.push(r.url()));
    check('the wall shows small still pictures', await shown() === '/s/perigee.avif 480');
    await tile('perigee').hover(); await page.waitForTimeout(500);
    check('the pointer makes one move, without the wallpaper itself', await shown() === '/t/perigee.avif 480' && !packages.length);
    await page.mouse.move(700, 5); await page.waitForTimeout(300);
    check('and it rests again', await shown() === '/s/perigee.avif 480');
  }

  // --- phone
  await page.setViewportSize({ width: 390, height: 844 }); store.screens = [];
  await reopen();
  check('a phone starts with the wall, not the panel', !await page.locator('#panel').isVisible());
  check('no file button without a way to send files', !await page.locator('#make').isVisible());
  await tile('visor').click(); await page.waitForTimeout(400); await shot('phone');
  await page.locator('.close').click();
  check('the panel closes on a phone', !await page.locator('#panel').isVisible());
  await page.locator('#settings').click(); await page.locator('dialog .link').click(); await page.locator('dialog [value=cancel]').click(); await shot('phone-update');
  const row = await page.$$eval('h1, #update, #settings', all => all.map(e => e.getBoundingClientRect()).map(r => [r.left, r.right, (r.top + r.bottom) / 2]));
  check('the button for a new version fits beside the name', row.length === 3 && row.every((r, i) => !i || r[0] >= row[i - 1][1] && Math.abs(r[2] - row[0][2]) < 8) && row[2][1] <= 390);

  // --- the phone's own two screens, and a copy of the old wallpaper before it is replaced
  store.screens = ['home', 'lock'].map((name, i) => ({ name, rect: [i * 600, 0, 400, 860], size: [400, 860], own: null, on: false }));
  store.backup = { allowed: true, saved: false, fresh: false, home: false, lock: false, live: '' };
  Object.assign(store, { applied: null, enabled: false });
  const kept = store.installed; store.installed = [];
  await reopen();
  const flip = async () => { await page.locator('#power input').click(); await page.waitForTimeout(400); };
  await flip();
  check('the switch says why it cannot turn on', await page.locator('#toast').isVisible() && !await page.locator('#power input').isChecked());
  store.installed = kept; await reopen(); calls.length = 0;
  await flip();
  check('a backup is offered before anything changes', await page.locator('dialog h2').isVisible() && !calls.length);
  await page.locator('dialog button', { hasText: 'Vazgeç' }).click(); await page.waitForTimeout(300);
  check('cancelling changes nothing', !calls.length && !await page.locator('#power input').isChecked());
  await flip();
  await page.locator('dialog .main').click(); await page.waitForTimeout(400);
  check('the saved pictures are shown', await count('.kept img') === 1); await shot('phone-backup');
  await page.locator('dialog .main').click(); await page.waitForTimeout(400);
  check('the switch turns on with the newest wallpaper', calls.map(c => c[0]).join() === 'backup,apply' && await page.locator('#power input').isChecked());
  await page.locator('.map button').nth(1).click();
  await tile('visor').click(); await page.waitForTimeout(300);
  check('a wallpaper for the lock screen only', store.screens[1].own === 'visor' && !store.screens[0].own);
  await page.locator('.close').click(); await shot('phone-lock');
  await flip();
  check('switching off brings the old wallpaper back', calls.at(-1)[0] === 'putback' && !await page.locator('#power input').isChecked());

  check('no errors in the console', !log.filter(l => !/context|WebGL|400/i.test(l)).length);
  if (log.length) console.log(log);
  await b.close();
  process.exit(failed ? 1 : 0);
})();
