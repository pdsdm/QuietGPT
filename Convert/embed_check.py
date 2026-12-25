import argparse
import json
import time
from collections import Counter
from pathlib import Path

import coremltools as ct
import numpy as np
import torch
from coremltools.models.compute_plan import MLComputePlan
from transformers import AutoModel, AutoTokenizer

TEXTS = [
    "cuánto pago de alquiler",
    "La renta mensual de la vivienda es de 850 euros, pagadera los cinco primeros días de cada mes.",
    "Quina és la data de finalització del contracte?",
    "You can cancel your booking without cost up to 48 hours before arrival, from your account page.",
    " ".join(["El arrendatario deberá devolver la vivienda en el mismo estado en que la recibió."] * 6),
]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--bundle", type=Path, default=Path("bundles/granite-embed-app"))
    parser.add_argument("--source", type=Path, default=Path("bundles/granite-src/original"))
    parser.add_argument("--reference", type=Path)
    args = parser.parse_args()
    info = json.loads((args.bundle / "manifest.json").read_text())
    table = np.memmap(args.bundle / "table.q8", dtype=np.int8, mode="r").reshape(info["rows"], info["width"])
    scale = np.fromfile(args.bundle / "table.scale", dtype="<f2").astype(np.float32)
    compiled = str(args.bundle / "Encoder.mlmodelc")
    start = time.perf_counter()
    model = ct.models.CompiledMLModel(compiled, ct.ComputeUnit.CPU_AND_NE)
    print(f"load {time.perf_counter() - start:.1f} s", flush=True)
    words = AutoTokenizer.from_pretrained(args.source)
    original = AutoModel.from_pretrained(args.source, dtype=torch.float32, attn_implementation="eager").eval()
    records = []
    for text in TEXTS:
        ids = words(text)["input_ids"][: info["length"]]
        ids[-1] = info["end"]
        count = len(ids)
        embeddings = np.zeros((1, info["length"], info["width"]), np.float16)
        embeddings[0, :count] = table[ids] * scale[ids][:, None]
        mask = np.zeros((1, info["length"]), np.float16)
        mask[0, :count] = 1
        inputs = {"embeddings": embeddings, "mask": mask}
        vector = model.predict(inputs)["vector"][0].astype(np.float32)
        with torch.no_grad():
            wanted = original(input_ids=torch.tensor([ids])).last_hidden_state[0, 0].numpy()
        times = []
        for _ in range(50):
            begin = time.perf_counter()
            model.predict(inputs)
            times.append(time.perf_counter() - begin)
        wanted = wanted / np.linalg.norm(wanted)
        print(f"{count} tokens, cosine {vector @ wanted / np.linalg.norm(vector):.5f}, {np.median(times) * 1000:.2f} ms", flush=True)
        records.append({"text": text, "tokens": ids, "vector": [round(float(value), 5) for value in wanted]})
    if args.reference:
        args.reference.write_text(json.dumps(records, ensure_ascii=False))
    plan = MLComputePlan.load_from_path(compiled, compute_units=ct.ComputeUnit.CPU_AND_NE)
    for name, function in plan.model_structure.program.functions.items():
        usage = [plan.get_compute_device_usage_for_mlprogram_operation(op) for op in function.block.operations]
        print(name, dict(Counter(type(use.preferred_compute_device).__name__ for use in usage if use)))


if __name__ == "__main__":
    main()
