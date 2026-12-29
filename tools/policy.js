// Who may change which wallpaper folder. Run on pull requests.
// usage: git diff --name-status base...head | PR_AUTHOR=login PR_BRANCH=ref FROM_FORK=true|false BASE=dir HEAD=dir node tools/policy.js
import fs from 'node:fs';
import { pathToFileURL } from 'node:url';

// read(side, id): the manifest on 'base' or 'head', or null.
export function problems(changes, { author, relayed, owner }, read) {
  const out = [], ids = new Set();
  for (const { path } of changes) {
    const match = path.match(/^wallpapers\/([^/]+)\/[^/]+$/);
    if (match) ids.add(match[1]);
    else if (author !== owner || relayed) out.push(`${path}: a wallpaper pull request only touches wallpapers/<id>/`);
  }
  const same = (a, b) => a?.toLowerCase() === b?.toLowerCase();
  for (const id of ids) {
    const before = read('base', id), after = read('head', id);
    if (author === owner && !relayed) continue;
    if (relayed) {
      if (before) out.push(`${id}: an anonymous remix cannot change an existing wallpaper`);
      else if (!after?.remixOf) out.push(`${id}: only remixes can be sent without an account`);
    } else if (before && (before.remixOf || !same(before.author, author))) {
      out.push(`${id}: only ${before.author} can change this. Make a remix instead`);
    } else if (after && !after.remixOf && !same(after.author, author)) {
      out.push(`${id}: the author of an original must be the account that sends it (${author})`);
    }
  }
  if (relayed && ids.size !== 1) out.push('a remix adds exactly one wallpaper');
  return out;
}

if (import.meta.url === pathToFileURL(process.argv[1]).href) {
  const { PR_AUTHOR, PR_BRANCH, FROM_FORK, BASE, HEAD } = process.env;
  const changes = fs.readFileSync(0, 'utf8').split('\n').filter(Boolean)
    .flatMap(l => l.split('\t').slice(1).filter(Boolean).map(path => ({ path })));
  const read = (side, id) => {
    try { return JSON.parse(fs.readFileSync(`${side === 'base' ? BASE : HEAD}/wallpapers/${id}/wallpaper.json`, 'utf8')); } catch { return null; }
  };
  const relayed = FROM_FORK === 'false' && PR_BRANCH.startsWith('remix/');
  const found = problems(changes, { author: PR_AUTHOR, relayed, owner: 'Ege-BULUT' }, read);
  found.forEach(p => console.error(p));
  process.exit(found.length ? 1 : 0);
}
