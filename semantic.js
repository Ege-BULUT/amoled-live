// Search by meaning with static word vectors: no server, no model runtime.
// "arachnid" finds the spider. Data: tools/semantic.py.
let ready;
const load = () => ready ??= (async () => {
  const buffer = await (await fetch('semantic.bin')).arrayBuffer();
  const [rows, dims, length] = new Uint32Array(buffer, 0, 3);
  const words = new Map(new TextDecoder().decode(new Uint8Array(buffer, 12, length)).trimEnd().split('\n').map((w, i) => [w, i]));
  return { dims, words, scales: new Float32Array(buffer, 12 + length, rows), vectors: new Int8Array(buffer, 12 + length + rows * 4) };
})();

// WordPiece, as the vectors were trained with: longest known piece first.
function pieces(text, words) {
  const out = [];
  for (const word of text.toLowerCase().normalize('NFD').replace(/\p{M}/gu, '').match(/[\p{L}\p{N}]+/gu) ?? []) {
    for (let start = 0; start < word.length;) {
      let end = word.length, id;
      while (end > start && (id = words.get((start ? '##' : '') + word.slice(start, end))) === undefined) end--;
      if (id === undefined) break;
      out.push(id);
      start = end;
    }
  }
  return out;
}

export async function embed(text) {
  const { dims, words, scales, vectors } = await load(), sum = new Float32Array(dims);
  for (const id of pieces(text, words)) {
    for (let d = 0; d < dims; d++) sum[d] += vectors[id * dims + d] * scales[id];
  }
  const size = Math.hypot(...sum) || 1;
  return sum.map(v => v / size);
}
export const closeness = (a, b) => a.reduce((s, v, i) => s + v * b[i], 0);
