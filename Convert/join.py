import argparse
import json
import shutil
from pathlib import Path

import numpy as np

from pack import merge

TAPS = [2, 6, 10, 18, 22]


def quantize(source, rows, out, name):
    table = np.fromfile(source, dtype=np.float16).reshape(rows, -1).astype(np.float32)
    peak = np.abs(table).max(axis=1)
    scale = (peak / 127.0).astype(np.float16)
    scale[scale == 0] = 1.0
    np.clip(np.rint(table / scale.astype(np.float32)[:, None]), -127, 127).astype(np.int8).tofile(out / f"{name}.q8")
    scale.tofile(out / f"{name}.scale")
    return table.shape[1]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--base", required=True)
    parser.add_argument("--parts", required=True)
    parser.add_argument("--draft", required=True)
    parser.add_argument("--out", required=True)
    args = parser.parse_args()
    base, parts, draft, out = Path(args.base), Path(args.parts), Path(args.draft), Path(args.out)
    manifest = json.loads((base / "manifest.json").read_text())
    contexts = manifest["contexts"]
    for name in ["chunks", "head", "draft"]:
        (out / name).mkdir(parents=True)
    for index, chunk in enumerate(manifest["chunks"]):
        file = f"chunks/{chunk['name']}.mlpackage"
        merge(out / file, {f"step_{c}": parts / f"chunk_{index}_step_{c}.mlpackage" for c in contexts}, f"step_{contexts[0]}")
        chunk["models"] = {"step": {"file": file, "function": f"step_{contexts[0]}"}}
        print(file, flush=True)
    for part in manifest["head"]["chunks"]:
        shutil.copytree(parts / Path(part["file"]).name, out / part["file"])
    shutil.copytree(base / manifest["tokenizer"]["dir"], out / manifest["tokenizer"]["dir"])
    for name in [manifest["embedding"]["file"], manifest["embedding"]["scale"], "tokenizer.gguf"]:
        shutil.copy2(base / name, out / name)
    shutil.copytree(draft / "draft.mlpackage", out / "draft/draft.mlpackage")
    vocab = manifest["embedding"]["vocab"]
    for name in ["before", "after"]:
        rank = quantize(draft / f"select.{name}", vocab, out / "draft", name)
    manifest["format"] = "quietgpt-step-1"
    manifest["shapes"] = {"ctx": contexts[0], "step": 32}
    manifest["draft"] = {
        "file": "draft/draft.mlpackage",
        "before": "draft/before.q8", "before_scale": "draft/before.scale",
        "after": "draft/after.q8", "after_scale": "draft/after.scale",
        "rank": rank, "layers": 5, "width": 16, "rows": 16, "cache": 256,
        "taps": TAPS, "mask_token": 124893, "theta": 1000000.0, "source": "LiquidAI/LFM3-1.7B-DFlash2",
    }
    (out / "manifest.json").write_text(json.dumps(manifest, indent=2))


if __name__ == "__main__":
    main()
