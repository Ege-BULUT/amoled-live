import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import text from '../landing/landing-text.js';

const page = fs.readFileSync('landing/index.html', 'utf8');
test('both languages say the same things', () => {
  assert.deepEqual(Object.keys(text.tr).sort(), Object.keys(text.en).sort());
  for (const [, key, words] of page.matchAll(/data-t="(\w+)"[^>]*>([^<]*)/g)) assert.equal(words.replaceAll('&amp;', '&'), text.en[key], key);
});
test('the landing page only shows wallpapers and settings that exist', () => {
  for (const [, id, rest] of page.matchAll(/data-wallpaper="([\w-]+)"([^>]*)/g)) {
    const { params } = JSON.parse(fs.readFileSync(`wallpapers/${id}/wallpaper.json`, 'utf8'));
    for (const [, set] of rest.matchAll(/data-set(?:-tall)?='([^']+)'/g))
      for (const name of Object.keys(JSON.parse(set))) assert.ok(params.some(p => p.name === name), `${id}: ${name}`);
  }
});
