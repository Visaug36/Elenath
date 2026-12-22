#!/usr/bin/env python3
"""An experiment for phase 6.5, not used by CI or the app yet: runs an exported candidate (.aimodel) with
coreai-core's Python runtime and compares its vectors with sentence-transformers' for the same model folder, on the
first 40 texts of the tokenizer's reference, one at a time and as a padded batch of 8. See HANDOFF.md, "The
bge-small export".

    python3 -I scripts/embedding/check-export.py <model folder> <exported>.aimodel \
        ElenathCoreTests/Fixtures/Tokenizer/reference.json ["prefix put before every text"]

Written for bge-small-en-v1.5: it truncates at 512 tokens, as bge does (all-MiniLM-L6-v2 reads 256). Needs what
export-candidate.py needs, plus sentence-transformers (5.7.0 was used). Never run by the app.
"""

import asyncio, json, sys, time
import numpy as np
from tokenizers import Tokenizer
from coreai.authoring import AIModelAsset
from coreai.runtime import NDArray

model_dir, asset_path, reference_json, prefix = sys.argv[1], sys.argv[2], sys.argv[3], sys.argv[4] if len(sys.argv) > 4 else ""
texts = [c["text"] for c in json.load(open(reference_json))["cases"]]
texts = [prefix + t for t in texts if t.strip()][:40]
tok = Tokenizer.from_file(f"{model_dir}/tokenizer.json"); tok.no_padding(); tok.enable_truncation(512)

from sentence_transformers import SentenceTransformer
ref = SentenceTransformer(model_dir, device="cpu").encode(texts, normalize_embeddings=True, batch_size=8)

async def run():
    asset = AIModelAsset.load(asset_path)
    async with asset.executable() as model:
        fn = model.load_function("main")
        d = fn.desc
        print("inputs", d.input_names, "outputs", d.output_names, flush=True)
        out = []
        t = time.time()
        for text in texts:
            ids = np.array([tok.encode(text).ids], dtype=np.int32)
            mask = np.ones_like(ids)
            r = await fn({"input_ids": NDArray(ids), "attention_mask": NDArray(mask)})
            out.append(r["embedding"].numpy()[0].astype(np.float64))
        one = time.time() - t
        # A padded batch of 8 must give the same vectors.
        enc = [tok.encode(t).ids for t in texts[:8]]
        width = max(len(e) for e in enc)
        ids = np.array([e + [0] * (width - len(e)) for e in enc], dtype=np.int32)
        mask = np.array([[1] * len(e) + [0] * (width - len(e)) for e in enc], dtype=np.int32)
        r = await fn({"input_ids": NDArray(ids), "attention_mask": NDArray(mask)})
        batch = r["embedding"].numpy().astype(np.float64)
        return np.array(out), batch, one

vecs, batch, seconds = asyncio.run(run())
cos = (vecs * ref).sum(1)
print(f"{len(texts)} texts one at a time in {seconds:.1f} s; cosine with the reference: min {cos.min():.6f}, mean {cos.mean():.6f}")
print("norms", np.linalg.norm(vecs, axis=1).min(), np.linalg.norm(vecs, axis=1).max())
cosb = (batch * vecs[:8]).sum(1)
print(f"padded batch of 8 against one at a time: min cosine {cosb.min():.6f}")
