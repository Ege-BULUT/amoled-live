// Pure search, filter and sort rules. Tested by tools/filter.test.js.
export const labelsOf = w => [...w.manifest.categories, ...w.manifest.styles, ...w.manifest.tags];

// marks: Map of label to 'in' or 'out'. Returns the matches and, when both kinds
// of mark are used, everything else that is not excluded, to show behind them.
export function filter(list, marks) {
  const pick = kind => [...marks].filter(([, v]) => v === kind).map(([k]) => k);
  const wanted = pick('in'), banned = pick('out');
  const allowed = list.filter(w => !labelsOf(w).some(l => banned.includes(l)));
  if (!wanted.length) return { first: allowed, rest: [] };
  const score = w => labelsOf(w).filter(l => wanted.includes(l)).length;
  // Stable sort: more ticked labels first, otherwise keep the chosen order.
  const first = allowed.filter(score).sort((a, b) => score(b) - score(a));
  return { first, rest: banned.length ? allowed.filter(w => !score(w)) : [] };
}

export function sort(list, by, period, now = Date.now() / 1000) {
  const age = w => Math.max(0, now - w.created) / 86400;
  const score = {
    // This week's likes, sinking as the wallpaper gets older.
    hot: w => (w.likes.week * 2 + w.likes.day * 5 + 1) / (age(w) + 2) ** 1.3,
    // Likes per day on show, so an old wallpaper does not win by age alone.
    best: w => (w.likes.all + 1) / Math.sqrt(age(w) + 7),
    top: w => w.likes[period],
    new: w => w.created,
  }[by];
  return [...list].sort((a, b) => score(b) - score(a) || b.created - a.created || a.manifest.title.localeCompare(b.manifest.title));
}

// Every word must appear somewhere. Better places give a higher score.
export function textScore(w, query) {
  const words = query.toLowerCase().split(/\s+/).filter(Boolean);
  const m = w.manifest, title = m.title.toLowerCase(), labels = labelsOf(w).join(' ');
  const rest = `${m.id} ${m.author} ${m.description}`.toLowerCase();
  let total = 0;
  for (const word of words) {
    const s = title.includes(word) ? 3 : labels.includes(word) ? 2 : rest.includes(word) ? 1 : 0;
    if (!s) return 0;
    total += s;
  }
  return total / Math.max(words.length, 1);
}
