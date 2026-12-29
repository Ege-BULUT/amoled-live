import test from 'node:test';
import assert from 'node:assert/strict';
import { filter, sort, textScore } from '../site/filter.js';

const make = (id, tags, likes = {}, created = 0) => ({
  created, likes: { day: 0, week: 0, month: 0, year: 0, all: 0, ...likes },
  manifest: { id, title: id, author: 'me', description: 'a thing', categories: ['ascii-art'], styles: [], tags },
});
const all = [make('web', ['spider', 'gothic']), make('nave', ['gothic']), make('tank', ['war']), make('rose', ['colorful'])];
const ids = list => list.map(w => w.manifest.id);
const run = marks => { const r = filter(all, new Map(marks)); return [ids(r.first), ids(r.rest)]; };

test('no marks shows everything', () => assert.deepEqual(run([]), [['web', 'nave', 'tank', 'rose'], []]));
test('only excludes leave the rest', () => assert.deepEqual(run([['war', 'out']]), [['web', 'nave', 'rose'], []]));
test('only includes hide the rest', () => assert.deepEqual(run([['gothic', 'in']]), [['web', 'nave'], []]));
test('both: included first, excluded gone, others behind', () =>
  assert.deepEqual(run([['gothic', 'in'], ['war', 'out']]), [['web', 'nave'], ['rose']]));
test('exclude beats include on the same wallpaper', () =>
  assert.deepEqual(run([['gothic', 'in'], ['spider', 'out']]), [['nave'], ['tank', 'rose']]));
test('more ticked labels come first', () =>
  assert.deepEqual(run([['gothic', 'in'], ['spider', 'in']])[0], ['web', 'nave']));
test('top uses the chosen period', () => {
  const list = [make('a', [], { day: 1, all: 9 }), make('b', [], { day: 5, all: 5 })];
  assert.deepEqual(ids(sort(list, 'top', 'day')), ['b', 'a']);
  assert.deepEqual(ids(sort(list, 'top', 'all')), ['a', 'b']);
});
test('hot prefers recent likes over old fame', () => {
  const day = 86400, now = 400 * day;
  const list = [make('old', [], { all: 900 }, 0), make('fresh', [], { day: 3, week: 6, all: 6 }, now - 2 * day)];
  assert.deepEqual(ids(sort(list, 'hot', 'all', now)), ['fresh', 'old']);
});
test('text needs every word', () => {
  assert.ok(textScore(all[0], 'gothic spider') > 0);
  assert.equal(textScore(all[1], 'gothic spider'), 0);
});
