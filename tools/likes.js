// Counts thumbs-up reactions per wallpaper and period, and opens the issue people
// react on for wallpapers that do not have one yet. Run by the gallery workflow.
// usage: GITHUB_TOKEN=... GITHUB_REPOSITORY=owner/name node tools/likes.js out.json
import fs from 'node:fs';

const [owner, name] = process.env.GITHUB_REPOSITORY.split('/');
const PERIODS = { day: 1, week: 7, month: 30, year: 365, all: Infinity };

async function query(text, variables) {
  const r = await fetch('https://api.github.com/graphql', {
    method: 'POST',
    headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, 'User-Agent': 'amoled-live' },
    body: JSON.stringify({ query: text, variables }),
  });
  const { data, errors } = await r.json();
  if (errors) throw new Error(JSON.stringify(errors));
  return data;
}

const likes = {};
let repositoryId;
for (let after = null; ;) {
  const { repository } = await query(`query($owner: String!, $name: String!, $after: String) {
    repository(owner: $owner, name: $name) { id
      issues(first: 50, after: $after, labels: ["wallpaper"]) { pageInfo { hasNextPage endCursor }
        nodes { title number author { login }
          reactions(last: 100, content: THUMBS_UP) { totalCount nodes { createdAt } } } } } }`, { owner, name, after });
  repositoryId = repository.id;
  for (const issue of repository.issues.nodes) {
    // Only issues this workflow opened count. Anyone can write the same title.
    if (issue.author?.login !== 'github-actions') continue;
    // ponytail: periods look at the newest 100 likes. Page through them once a wallpaper passes that in a day.
    const ages = issue.reactions.nodes.map(r => (Date.now() - Date.parse(r.createdAt)) / 86400e3);
    likes[issue.title] = { issue: issue.number };
    for (const [period, days] of Object.entries(PERIODS)) likes[issue.title][period] = ages.filter(a => a <= days).length;
    likes[issue.title].all = issue.reactions.totalCount;
  }
  if (!repository.issues.pageInfo.hasNextPage) break;
  after = repository.issues.pageInfo.endCursor;
}
for (const id of fs.readdirSync('wallpapers').filter(id => !likes[id])) {
  const r = await fetch(`https://api.github.com/repos/${owner}/${name}/issues`, {
    method: 'POST',
    headers: { Authorization: `Bearer ${process.env.GITHUB_TOKEN}`, 'User-Agent': 'amoled-live' },
    body: JSON.stringify({ title: id, labels: ['wallpaper'], body: `Give this issue a 👍 to like the wallpaper \`${id}\`. The gallery counts them every hour. Comments are welcome too.` }),
  });
  if (!r.ok) throw new Error(`issue for ${id}: ${r.status}`);
  likes[id] = { issue: (await r.json()).number, day: 0, week: 0, month: 0, year: 0, all: 0 };
}
fs.writeFileSync(process.argv[2], JSON.stringify(likes));
console.log(Object.keys(likes).length, 'wallpapers');
