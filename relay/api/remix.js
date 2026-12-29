// Turns an anonymous remix into a pull request. This is the only server in the
// project and it stores nothing: the repository stays the single source of truth.
//
// GITHUB_TOKEN: a fine-grained token for this one repository with Contents and
// Pull requests set to read and write. `main` must be protected, so that the worst
// a leaked token can do is open pull requests.
import { createHash } from 'node:crypto';
import { inflateRawSync } from 'node:zlib';

const REPOSITORY = 'Ege-BULUT/amoled-live';
const MAX_BYTES = 4 << 20; // the host refuses bodies over 4.5 MB
const MAX_WAITING = 60; // open remixes before new ones have to wait
const PER_HOUR = 5;
const FILES = ['wallpaper.json', 'shader.glsl', 'state.glsl', 'common.glsl', 'art.txt', 'media.bin',
  'layer0.png', 'layer1.png', 'layer2.png', 'layer3.png'];
const SLUG = /^(?=.{3,48}$)[a-z0-9]+(-[a-z0-9]+)*$/;

class Refused extends Error {
  constructor(status, message) { super(message); this.status = status; }
}

export function unpack(bytes) {
  if (bytes.length > MAX_BYTES) throw new Refused(413, 'The package is over 4 MB.');
  if (bytes.length < 41 || bytes.subarray(0, 8).toString('latin1') !== 'AMOLED1\n') throw new Refused(400, 'This is not an .amoled package.');
  const body = bytes.subarray(40);
  if (!createHash('sha256').update(body).digest().equals(bytes.subarray(8, 40))) throw new Refused(400, 'The package is damaged.');
  let raw;
  try { raw = inflateRawSync(body, { maxOutputLength: 32 << 20 }); } catch { throw new Refused(400, 'The package cannot be unpacked.'); }
  const files = {};
  for (let i = 0; i < raw.length;) {
    const n = raw[i], name = raw.toString('utf8', i + 1, i + 1 + n), at = i + 5 + n;
    if (at > raw.length) throw new Refused(400, 'The package is cut short.');
    const size = raw.readUInt32LE(i + 1 + n);
    if (at + size > raw.length) throw new Refused(400, 'The package is cut short.');
    i = at + size;
    if (name.startsWith('gles/')) continue; // compiled code is rebuilt from source by the CI
    if (!FILES.includes(name) || name in files) throw new Refused(400, 'The package has an unexpected file.');
    files[name] = raw.subarray(at, i);
  }
  return files;
}

// Full validation, including every shader, happens in the pull request checks.
export function manifestOf(files) {
  let m;
  try { m = JSON.parse(files['wallpaper.json'].toString('utf8')); } catch { throw new Refused(400, 'wallpaper.json cannot be read.'); }
  const line = (v, max) => typeof v === 'string' && v.trim() && v.length <= max && !/\p{Cc}/u.test(v);
  if (!SLUG.test(m.id ?? '')) throw new Refused(400, 'The id is not valid.');
  if (!SLUG.test(m.remixOf ?? '')) throw new Refused(400, 'Only remixes come this way. An original needs a GitHub account.');
  if (!line(m.title, 60) || !line(m.author, 40)) throw new Refused(400, 'The title or the name is not valid.');
  if (!files['shader.glsl']) throw new Refused(400, 'shader.glsl is missing.');
  return m;
}

async function github(path, method = 'GET', body) {
  const r = await fetch(`https://api.github.com/repos/${REPOSITORY}/${path}`, {
    method,
    headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, Accept: 'application/vnd.github+json', 'User-Agent': 'amoled-live-relay' },
    body: body && JSON.stringify(body),
  });
  if (r.status === 404 && method === 'GET') return null;
  if (!r.ok) {
    console.error(method, path, r.status, (await r.text()).slice(0, 300));
    throw new Refused(502, 'GitHub did not accept the remix. Try again later.');
  }
  return r.json();
}

// ponytail: counts live in one server instance. MAX_WAITING is the real ceiling;
// add a firewall rule on the host if someone fills the queue.
const seen = new Map();
function allow(address, now = Date.now()) {
  const recent = (seen.get(address) ?? []).filter(t => now - t < 3600e3);
  if (recent.length >= PER_HOUR) throw new Refused(429, 'That is enough for this hour. Try again later.');
  if (seen.size > 5000) seen.clear();
  seen.set(address, [...recent, now]);
}

export async function submit(bytes, address) {
  const files = unpack(bytes), m = manifestOf(files);
  allow(address);
  const taken = await github(`contents/wallpapers/${m.id}`);
  if (taken) throw new Refused(409, `The id "${m.id}" is taken. Choose another.`);
  if (!await github(`contents/wallpapers/${m.remixOf}`)) throw new Refused(404, `There is no wallpaper "${m.remixOf}" to remix.`);
  const waiting = await github('pulls?state=open&per_page=100');
  if (waiting.filter(p => p.head.ref.startsWith('remix/')).length >= MAX_WAITING) throw new Refused(503, 'Many remixes are waiting for review. Try again tomorrow.');

  const main = await github('git/ref/heads/main');
  const parent = await github(`git/commits/${main.object.sha}`);
  const tree = await Promise.all(Object.entries(files).map(async ([name, data]) => {
    const blob = await github('git/blobs', 'POST', { content: data.toString('base64'), encoding: 'base64' });
    return { path: `wallpapers/${m.id}/${name}`, mode: '100644', type: 'blob', sha: blob.sha };
  }));
  const made = await github('git/trees', 'POST', { base_tree: parent.tree.sha, tree });
  const commit = await github('git/commits', 'POST', { message: `Add remix: ${m.id}`, tree: made.sha, parents: [main.object.sha] });
  const branch = `remix/${m.id}-${createHash('sha256').update(bytes).digest('hex').slice(0, 8)}`;
  await github('git/refs', 'POST', { ref: `refs/heads/${branch}`, sha: commit.sha });
  // A name inside a code span cannot ping anyone or add links.
  const plain = s => '`' + s.replaceAll('`', "'") + '`';
  const pull = await github('pulls', 'POST', {
    title: `Add remix: ${m.id}`, head: branch, base: 'main',
    body: `Remix of ${plain(m.remixOf)}\n\nTitle: ${plain(m.title)}\nName: ${plain(m.author)}\n\nSent without an account through the relay.`,
  });
  return pull.html_url;
}

export async function POST(request) {
  try {
    if (Number(request.headers.get('content-length')) > MAX_BYTES) throw new Refused(413, 'The package is over 4 MB.');
    const address = request.headers.get('x-forwarded-for')?.split(',')[0].trim() ?? 'unknown';
    const url = await submit(Buffer.from(await request.arrayBuffer()), address);
    return new Response(`Your remix is waiting for review: ${url}\n`, { status: 201 });
  } catch (e) {
    if (!(e instanceof Refused)) console.error(e);
    return new Response(e instanceof Refused ? e.message : 'Something went wrong.', { status: e.status ?? 500 });
  }
}
