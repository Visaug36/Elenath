#!/usr/bin/env python3
"""An experiment for phase 6.5, not used by CI or the app yet: runs an exported candidate (.aimodel) with
coreai-core's Python runtime and compares its vectors with sentence-transformers' for the same model folder, on
texts of the tokenizer's reference, one at a time and as a padded batch of 8. See HANDOFF.md, "The candidates'
exports".

    python3 -I scripts/embedding/check-export.py <model folder> <exported>.aimodel \
        ElenathCoreTests/Fixtures/Tokenizer/reference.json [--prefix "query: "] [--count 40] [--long 4] \
        [--shortest] [--no-batch]

Texts are cut at the model's own length (max_seq_length in sentence_bert_config.json: 512, or 256 for
all-MiniLM-L6-v2), as sentence-transformers cuts them. The reference's texts are short (64 tokens at most), so
--long adds texts made of all of them joined, which the cut brings to the model's length; two of them go into the
padded batch. --prefix is put before every text (e5's "query: " or "passage: "). --shortest takes the shortest
texts instead of the first: on Linux, float16 runs emulated, about 7 s for a text of 8 tokens and a minute for 64,
so check float16 with --count 4 --long 0 --shortest --no-batch. Needs what export-candidate.py needs, plus
sentence-transformers (5.7.0 was used). Never run by the app.
"""

import argparse, asyncio, json, time
import numpy as np
from tokenizers import Tokenizer
from coreai.authoring import AIModelAsset
from coreai.runtime import NDArray

p = argparse.ArgumentParser()
p.add_argument("model_dir"); p.add_argument("asset_path"); p.add_argument("reference_json")
p.add_argument("--prefix", default="")
p.add_argument("--count", type=int, default=40)
p.add_argument("--long", type=int, default=4)
p.add_argument("--shortest", action="store_true")
p.add_argument("--no-batch", action="store_true")
a = p.parse_args()

length = json.load(open(f"{a.model_dir}/sentence_bert_config.json")).get("max_seq_length", 512)
tok = Tokenizer.from_file(f"{a.model_dir}/tokenizer.json"); tok.no_padding(); tok.enable_truncation(length)
base = [c["text"] for c in json.load(open(a.reference_json))["cases"] if c["text"].strip()]
texts = [a.prefix + t for t in base]
if a.shortest:
    texts = sorted(texts, key=lambda t: (len(tok.encode(t).ids), t))
# Each long text starts at a different reference text, so their cuts differ.
long_texts = [a.prefix + " ".join(base[7 * k % len(base):] + base[:7 * k % len(base)]) for k in range(a.long)]
texts = texts[:a.count] + long_texts

from sentence_transformers import SentenceTransformer
ref = SentenceTransformer(a.model_dir, device="cpu").encode(texts, normalize_embeddings=True, batch_size=8)

async def run():
    asset = AIModelAsset.load(a.asset_path)
    async with asset.executable() as model:
        fn = model.load_function("main")
        d = fn.desc
        print("inputs", d.input_names, "outputs", d.output_names, "length", length, flush=True)
        out = []
        t = time.time()
        for text in texts:
            ids = np.array([tok.encode(text).ids], dtype=np.int32)
            mask = np.ones_like(ids)
            r = await fn({"input_ids": NDArray(ids), "attention_mask": NDArray(mask)})
            out.append(r["embedding"].numpy()[0].astype(np.float64))
        one = time.time() - t
        if a.no_batch:
            return np.array(out), None, one
        # A padded batch of 8 must give the same vectors: six short texts, and up to two long ones.
        chosen = list(range(min(6, a.count))) + list(range(a.count, a.count + min(2, a.long)))
        enc = [tok.encode(texts[i]).ids for i in chosen]
        width = max(len(e) for e in enc)
        ids = np.array([e + [0] * (width - len(e)) for e in enc], dtype=np.int32)
        mask = np.array([[1] * len(e) + [0] * (width - len(e)) for e in enc], dtype=np.int32)
        r = await fn({"input_ids": NDArray(ids), "attention_mask": NDArray(mask)})
        batch = r["embedding"].numpy().astype(np.float64)
        return np.array(out), (batch, chosen), one

vecs, batch, seconds = asyncio.run(run())
cos = (vecs * ref).sum(1)
tokens = [len(tok.encode(t).ids) for t in texts]
print(f"{len(texts)} texts ({min(tokens)} to {max(tokens)} tokens) one at a time in {seconds:.1f} s; "
      f"cosine with the reference: min {cos.min():.6f}, mean {cos.mean():.6f}")
print("norms", np.linalg.norm(vecs, axis=1).min(), np.linalg.norm(vecs, axis=1).max())
if a.long:
    print(f"the {a.long} long texts ({min(tokens[-a.long:])} to {max(tokens[-a.long:])} tokens): min cosine "
          f"{cos[-a.long:].min():.6f}")
if batch is not None:
    vectors, chosen = batch
    cosb = (vectors * vecs[chosen]).sum(1)
    print(f"padded batch of {len(chosen)} ({max(tokens[i] for i in chosen)} tokens wide) against one at a time: "
          f"min cosine {cosb.min():.6f}")
