#!/usr/bin/env python3
"""An experiment for phase 6.5, not used by CI or the app yet: exports one candidate sentence-embedding model to a
Core AI model (.aimodel) with Apple's coreai-torch. The model is wrapped so that it pools and normalizes by itself:
token ids and their mask in, one unit vector per text out. See HANDOFF.md, "The candidates' exports".

    python3 -I scripts/embedding/export-candidate.py <model folder> <new path>.aimodel --pooling cls|mean \
        [--dtype float32|float16]

<model folder> holds the candidate's Hugging Face files at a pinned revision (config.json, model.safetensors and
the rest; HANDOFF.md lists them). The export has one function, `main`: inputs `input_ids` and `attention_mask`
(int32, batch 1 to 64, length 2 to 512), output `embedding` (float32, L2-normalized). Run on Linux with Python
3.13, torch 2.13.0 (CPU), coreai-torch 0.4.4, coreai-core 1.0.0 and transformers 4.57.3. coreai-core deletes
whatever is at the output path first (it must end in .aimodel). Two exports of one model have the same weights but
not the same bytes (HANDOFF.md). Never run by the app.
"""

import argparse, asyncio, time, json, sys
from pathlib import Path
import numpy as np
import torch
import transformers
from coreai_torch import TorchConverter, get_decomp_table
from coreai.runtime import AIModelAssetMetadata

class Embedding(torch.nn.Module):
    """The encoder, its pooling and L2 normalizing: token ids and mask in, one unit vector per text out."""
    def __init__(self, encoder, pooling):
        super().__init__()
        self.encoder = encoder
        self.pooling = pooling
    def forward(self, input_ids, attention_mask):
        hidden = self.encoder(input_ids=input_ids, attention_mask=attention_mask,
                              token_type_ids=torch.zeros_like(input_ids)).last_hidden_state
        if self.pooling == "cls":
            pooled = hidden[:, 0]
        else:
            mask = attention_mask.unsqueeze(-1).to(hidden.dtype)
            pooled = (hidden * mask).sum(dim=1) / mask.sum(dim=1).clamp(min=1e-9)
        return torch.nn.functional.normalize(pooled.to(torch.float32), p=2.0, dim=-1)

def main():
    p = argparse.ArgumentParser()
    p.add_argument("model_dir"); p.add_argument("output")
    p.add_argument("--pooling", choices=["cls", "mean"], required=True)
    p.add_argument("--dtype", choices=["float32", "float16"], default="float32")
    p.add_argument("--attention", default="sdpa")
    a = p.parse_args()
    dtype = {"float32": torch.float32, "float16": torch.float16}[a.dtype]
    encoder = transformers.AutoModel.from_pretrained(a.model_dir, add_pooling_layer=False, attn_implementation=a.attention)
    model = Embedding(encoder, a.pooling).eval().to(dtype)
    ids = torch.tensor([[101, 7592, 1010, 2026, 3899, 2003, 10140, 102], [101, 7592, 102, 0, 0, 0, 0, 0]], dtype=torch.int32)
    mask = torch.tensor([[1] * 8, [1, 1, 1, 0, 0, 0, 0, 0]], dtype=torch.int32)
    batch = torch.export.Dim("batch", min=1, max=64)
    length = torch.export.Dim("length", min=2, max=512)
    shapes = {"input_ids": {0: batch, 1: length}, "attention_mask": {0: batch, 1: length}}
    t = time.time()
    with torch.no_grad():
        exported = torch.export.export(model, args=(), kwargs={"input_ids": ids, "attention_mask": mask}, dynamic_shapes=shapes)
    exported = exported.run_decompositions(get_decomp_table())
    print(f"exported in {time.time() - t:.1f} s", flush=True)
    t = time.time()
    converter = TorchConverter(mode=TorchConverter.Mode.RELEASE).add_exported_program(
        exported_program=exported, input_names=["input_ids", "attention_mask"], output_names=["embedding"])
    program = converter.to_coreai()
    print(f"converted in {time.time() - t:.1f} s", flush=True)
    meta = AIModelAssetMetadata()
    meta.model_description = "test export"
    meta.creation_date = 0
    program.save_asset(Path(a.output), meta)
    print("saved", a.output)

main()
