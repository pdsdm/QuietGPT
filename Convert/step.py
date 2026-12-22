import argparse
import gc
import glob
import json
import os
import time
from pathlib import Path

import torch
import torch.nn.functional as F
from lone import convert as lone
from lone.config import ModelSpec
from lone.layout import chunk_layout, split_layers
from lone.torch_model import Chunk, Head, example_inputs
from safetensors import safe_open

TAPS = [2, 6, 10, 18, 22]


class TreeConv(torch.nn.Module):
    def __init__(self, op):
        super().__init__()
        self.op = op

    def forward(self, x, state, gather):
        op = self.op
        b, c, g = (F.linear(x, op.win) * op.in_inv).transpose(1, 2).chunk(3, dim=1)
        h = torch.cat((state, b * g), dim=-1)
        taps = torch.matmul(h, gather)
        y = F.conv2d(taps.view(1, op.hidden, op.seq, op.state_len + 1), op.kernel[:, :, None, :], groups=op.hidden)[:, :, :, 0]
        return F.linear((c * y).transpose(1, 2).contiguous(), op.wout) * op.out_inv, h[:, :, -op.state_len:], h


class StepChunk(Chunk):
    def __init__(self, *args, **kwargs):
        super().__init__(*args, trace_conv=True, **kwargs)
        self.input_names = self.input_names + ["gather"]
        for i in self.layout["conv_layers"]:
            self.layers[str(i)].op = TreeConv(self.layers[str(i)].op)
        self.taps = [i for i in self.layer_ids if i in TAPS]
        drop = {f"conv_{i}_out" for i in self.layout["conv_layers"]}
        self.output_names = [n for n in self.output_names if n not in drop] + [f"tap_{i}" for i in self.taps]

    def forward(self, *args):
        d = dict(zip(self.input_names, args))
        x = d["hidden"]
        out = {}
        for i in self.layer_ids:
            layer = self.layers[str(i)]
            if layer.is_attention:
                kind = self.kinds[i]
                x, out[f"k_{i}_out"], out[f"v_{i}_out"] = layer(
                    x, d[f"cos_{kind}"], d[f"sin_{kind}"], d[f"mask_{kind}"], d[f"k_{i}"], d[f"v_{i}"]
                )
            else:
                x, _, out[f"conv_{i}_window"] = layer(x, d[f"conv_{i}"], d["gather"])
            if i in self.taps:
                out[f"tap_{i}"] = x * 1.0
        out["hidden_out"] = x
        return tuple(out[name] for name in self.output_names)


def snapshot(repo):
    return glob.glob(os.path.expanduser(f"~/.cache/huggingface/hub/models--{repo.replace('/', '--')}/snapshots/*"))[0]


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--width", type=int, default=32)
    parser.add_argument("--ctx", type=int, nargs="+", default=[2048])
    parser.add_argument("--chunks", type=int, nargs="*")
    parser.add_argument("--no-head", action="store_true")
    args = parser.parse_args()
    convert(args)


def convert(args):
    model = snapshot("LiquidAI/LFM3-1.7B")
    spec = ModelSpec.from_dir(model)
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    began = time.time()
    with safe_open(os.path.join(model, "model.safetensors"), framework="pt") as sd:
        for index, layers in enumerate(split_layers(spec.num_layers, 4)):
            if args.chunks is not None and index not in args.chunks:
                continue
            params = {i: lone._read_layer(sd, spec, i, torch.float16) for i in layers}
            for ctx in args.ctx:
                module = StepChunk(spec, params, layers, args.width, ctx, True)
                example = example_inputs(spec, chunk_layout(spec, layers), args.width, ctx, ring=True)
                span = spec.conv_kernel
                example["gather"] = torch.zeros((1, span - 1 + args.width, span * args.width), dtype=torch.float16)
                name = f"chunk_{index}_step_{ctx}"
                path = lone._trace_and_convert(module, module.input_names, module.output_names, example, name, str(out), "lut8")
                print(name, lone.plan_summary(path), round(time.time() - began), "s", flush=True)
                gc.collect()
        if not args.no_head:
            embed = sd.get_tensor("model.embed_tokens.weight").to(torch.float16)
            norm = sd.get_tensor("model.embedding_norm.weight").to(torch.float16)
            half = spec.vocab_size // 2
            for j in range(2):
                module = Head(spec, embed, norm, j * half, (j + 1) * half)
                example = {"hidden": torch.zeros(1, args.width, spec.hidden_size, dtype=torch.float16)}
                path = lone._trace_and_convert(module, ["hidden"], ["logits"], example, f"head_{j}", str(out), "lut8")
                print(f"head_{j}", lone.plan_summary(path), round(time.time() - began), "s", flush=True)


if __name__ == "__main__":
    main()
