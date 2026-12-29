// Needs dist/ (amoled index). GitHub is replaced by a stub: nothing leaves the machine.
import test from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import { createHash } from 'node:crypto';
import { deflateRawSync } from 'node:zlib';
import { POST } from '../relay/api/remix.js';

const pack = files => {
  const body = deflateRawSync(Buffer.concat(Object.entries(files).flatMap(([name, data]) => {
    const size = Buffer.alloc(4);
    size.writeUInt32LE(Buffer.byteLength(data));
    return [Buffer.from([name.length]), Buffer.from(name), size, Buffer.from(data)];
  })));
  return Buffer.concat([Buffer.from('AMOLED1\n'), createHash('sha256').update(body).digest(), body]);
};
const remix = extra => ({ 'wallpaper.json': JSON.stringify({ id: 'my-visor', remixOf: 'visor', title: 'Mine', author: '`@everyone`', ...extra }), 'shader.glsl': 'x' });

let calls;
globalThis.fetch = async (url, { method, body }) => {
  const path = url.split('/amoled-live/')[1];
  calls.push([method, path, body && JSON.parse(body)]);
  const json = (value, status = 200) => new Response(JSON.stringify(value), { status });
  if (path === 'contents/wallpapers/visor') return json([]);
  if (path.startsWith('contents/')) return json({}, 404);
  if (path.startsWith('pulls?')) return json([]);
  if (path === 'git/ref/heads/main') return json({ object: { sha: 'm' } });
  if (path === 'git/commits/m') return json({ tree: { sha: 't' } });
  return json({ sha: 's', html_url: 'https://example.test/pull/1' }, 201);
};
let caller = 0;
const send = async (bytes, address = `10.0.0.${caller++}`) => {
  calls = [];
  const r = await POST(new Request('https://relay.test/', { method: 'POST', body: bytes, headers: { 'x-forwarded-for': address } }));
  return [r.status, await r.text()];
};

test('a remix becomes a pull request that only adds its own folder', async () => {
  const [status, text] = await send(pack(remix()));
  assert.equal(status, 201, text);
  const tree = calls.find(c => c[1] === 'git/trees')[2].tree;
  assert.ok(tree.every(f => f.path.startsWith('wallpapers/my-visor/')));
  const pull = calls.find(c => c[1] === 'pulls')[2];
  assert.ok(pull.body.includes("Name: `'@everyone'`"));
  assert.equal(pull.base, 'main');
});
test('refusals happen before GitHub is asked for anything', async () => {
  for (const bad of [Buffer.from('hello'), pack({ ...remix(), '../x': 'y' }), pack(remix({ id: '../../x' })), pack(remix({ remixOf: undefined })), pack(remix({ title: 'a\nb' }))]) {
    const [status] = await send(bad);
    assert.equal(status, 400);
    assert.equal(calls.length, 0);
  }
  const damaged = pack(remix());
  damaged[damaged.length - 1] ^= 1;
  assert.equal((await send(damaged))[0], 400);
});
test('an unknown parent is refused', async () => assert.equal((await send(pack(remix({ remixOf: 'nothing-here' }))))[0], 404));
test('one address cannot flood', async () => {
  const codes = [];
  for (let i = 0; i < 7; i++) codes.push((await send(pack(remix()), '9.9.9.9'))[0]);
  assert.deepEqual(codes, [201, 201, 201, 201, 201, 429, 429]);
});
test('packages written by the player are understood', async () => {
  const [status, text] = await send(fs.readFileSync('dist/p/visor.amoled'));
  assert.equal(status, 400);
  assert.match(text, /Only remixes/);
});
