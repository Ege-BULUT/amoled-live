"""Shrinks the potion-base-2M word vectors (MIT, minishlab) to site/semantic.bin.

usage: python3 tools/semantic.py <folder with model.safetensors and tokenizer.json>

Layout: u32 LE word count, u32 LE dimensions, u32 LE byte length of the word list,
the words joined by newlines, then one f32 LE scale per word, then int8 vectors.
"""
import json, struct, sys
from array import array

folder = sys.argv[1]
blob = open(f"{folder}/model.safetensors", "rb").read()
size = struct.unpack("<Q", blob[:8])[0]
header = json.loads(blob[8 : 8 + size])
name = next(k for k in header if k != "__metadata__" and len(header[k]["shape"]) == 2)
rows, dims = header[name]["shape"]
assert header[name]["dtype"] == "F32", header[name]
start, end = (8 + size + o for o in header[name]["data_offsets"])
values = array("f", blob[start:end])
vocab = json.load(open(f"{folder}/tokenizer.json"))["model"]["vocab"]
words = [""] * rows
for word, index in vocab.items():
    if index < rows:
        words[index] = word.replace("\n", "")
scales, vectors = array("f"), array("b")
for r in range(rows):
    row = values[r * dims : (r + 1) * dims]
    top = max(max(row), -min(row)) or 1.0
    scales.append(top / 127)
    vectors.extend(round(v / top * 127) for v in row)
text = "\n".join(words).encode()
text += b" " * (-len(text) % 4)  # keep the floats aligned
with open("site/semantic.bin", "wb") as f:
    f.write(struct.pack("<III", rows, dims, len(text)) + text + scales.tobytes() + vectors.tobytes())
print(rows, dims)
