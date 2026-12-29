import test from 'node:test';
import assert from 'node:assert/strict';
import { problems } from './policy.js';

const owner = 'Ege-BULUT';
const world = { base: { visor: { author: 'ayse' }, mix: { author: 'ayse', remixOf: 'visor' } }, head: {} };
const run = (paths, who, head) => problems(paths.map(path => ({ path })), { owner, relayed: false, ...who }, (side, id) => ({ ...world, head })[side][id] ?? null);
const file = id => [`wallpapers/${id}/shader.glsl`];

test('your own new original', () => assert.deepEqual(run(file('sun'), { author: 'can' }, { sun: { author: 'Can' } }), []));
test('an original under another name', () => assert.equal(run(file('sun'), { author: 'can' }, { sun: { author: 'ayse' } }).length, 1));
test('your own update', () => assert.deepEqual(run(file('visor'), { author: 'ayse' }, { visor: { author: 'ayse' } }), []));
test('someone else’s wallpaper', () => assert.equal(run(file('visor'), { author: 'can' }, { visor: { author: 'can' } }).length, 1));
// Names on remixes are free text, so a matching name proves nothing.
test('a remix cannot be taken over by its name', () => assert.equal(run(file('mix'), { author: 'ayse' }, { mix: { author: 'ayse', remixOf: 'visor' } }).length, 1));
test('a new remix from an account, under any name', () => assert.deepEqual(run(file('mix2'), { author: 'can' }, { mix2: { author: 'Zed', remixOf: 'visor' } }), []));
test('files outside wallpapers', () => assert.equal(run(['.github/workflows/x.yml'], { author: 'can' }, {}).length, 1));
test('deeper folders are refused', () => assert.equal(run(['wallpapers/sun/a/b'], { author: 'can' }, {}).length, 1));
test('a relayed remix', () => {
  const relay = { author: owner, relayed: true };
  assert.deepEqual(run(file('new'), relay, { new: { author: 'x', remixOf: 'visor' } }), []);
  assert.equal(run(file('new'), relay, { new: { author: 'x' } }).length, 1);
  assert.equal(run(file('visor'), relay, { visor: { author: 'x', remixOf: 'mix' } }).length, 1);
  assert.ok(run([...file('new'), 'README.md'], relay, { new: { author: 'x', remixOf: 'visor' } }).length);
});
