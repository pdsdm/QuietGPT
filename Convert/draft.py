import json
import os

import torch
import torch.nn as nn
import torch.nn.functional as F
from lone.torch_model import rms, rotate_half, scaled_weight, silu
from safetensors import safe_open

from step import snapshot

REPO = "LiquidAI/LFM3-1.7B-DFlash2"


def halves(x, dim=128):
    order = torch.cat([torch.arange(0, dim, 2), torch.arange(1, dim, 2)])
    return x.reshape(-1, dim, *x.shape[1:])[:, order].reshape(x.shape)


class DynamicConv(nn.Module):
    def __init__(self, projection, base, width, group):
        super().__init__()
        self.w, self.inv = scaled_weight(projection)
        self.base = base.reshape(2, 2, 1, 1, -1)
        self.width = width
        self.group = group
        self.groups = base.shape[-1] // group

    def coefficients(self, x):
        k = (F.linear(x, self.w) * self.inv).view(1, self.width, 4, self.groups)
        k = k.unsqueeze(-1).expand(1, self.width, 4, self.groups, self.group).reshape(1, self.width, 4, self.groups * self.group)
        return [k[:, :, i] for i in range(4)]

    def apply(self, x, k, side):
        previous = torch.cat((x[:, :1] * 0.0, x[:, :-1]), dim=1)
        return (self.base[side, 0] + k[side * 2]) * x + (self.base[side, 1] + k[side * 2 + 1]) * previous


class DraftLayer(nn.Module):
    def __init__(self, w, index, cfg, rows, cache):
        super().__init__()
        p = f"layers.{index}."
        a = p + "self_attn."
        self.width, self.rows, self.cache, self.eps = cfg["block_size"], rows, cache, cfg["norm_eps"]
        self.heads, self.kv, self.hd = cfg["num_attention_heads"], cfg["num_key_value_heads"], cfg["head_dim"]
        self.wq, self.q_inv = scaled_weight(halves(w[a + "q_proj.weight"]))
        self.wk, self.k_inv = scaled_weight(halves(w[a + "k_proj.weight"]))
        self.wv, self.v_inv = scaled_weight(w[a + "v_proj.weight"])
        self.wo, self.o_inv = scaled_weight(w[a + "out_proj.weight"])
        self.qn, self.kn = halves(w[a + "q_layernorm.weight"]), halves(w[a + "k_layernorm.weight"])
        self.w1, self.w1_inv = scaled_weight(w[p + "mlp.w1.weight"])
        self.w3, self.w3_inv = scaled_weight(w[p + "mlp.w3.weight"])
        w2 = w[p + "mlp.w2.weight"]
        self.half = w2.shape[1] // 2
        self.w2a, self.w2a_inv = scaled_weight(w2[:, :self.half].contiguous())
        self.w2b, self.w2b_inv = scaled_weight(w2[:, self.half:].contiguous())
        self.norm1, self.norm2 = w[p + "input_layernorm.weight"], w[p + "post_attention_layernorm.weight"]
        self.conv1 = DynamicConv(w[p + "attention_conv.kernel_projection.weight"], w[p + "attention_conv.base_kernel"], self.width, cfg["conv_group_size"])
        self.conv2 = DynamicConv(w[p + "mlp_conv.kernel_projection.weight"], w[p + "mlp_conv.base_kernel"], self.width, cfg["conv_group_size"])

    def keys(self, x, rows, cos, sin):
        k = rms((F.linear(x, self.wk) * self.k_inv).view(1, rows, self.kv, self.hd), self.kn, self.eps).transpose(1, 2)
        v = (F.linear(x, self.wv) * self.v_inv).view(1, rows, self.kv, self.hd).transpose(1, 2)
        return k * cos + rotate_half(k, self.hd // 2) * sin, v

    def repeated(self, x):
        total = self.cache + self.rows + self.width
        return x[:, :, None].expand(1, self.kv, self.heads // self.kv, total, self.hd).reshape(1, self.heads, total, self.hd)

    def forward(self, x, context, cos_c, sin_c, cos_b, sin_b, mask, k_past, v_past):
        k_new, v_new = self.keys(context, self.rows, cos_c, sin_c)
        h = rms(x, self.norm1, self.eps)
        c = self.conv1.coefficients(h)
        h = self.conv1.apply(h, c, 0)
        q = rms((F.linear(h, self.wq) * self.q_inv).view(1, self.width, self.heads, self.hd), self.qn, self.eps).transpose(1, 2)
        q = q * cos_b + rotate_half(q, self.hd // 2) * sin_b
        k, v = self.keys(h, self.width, cos_b, sin_b)
        keys = self.repeated(torch.cat((k_past, k_new, k), dim=2))
        values = self.repeated(torch.cat((v_past, v_new, v), dim=2))
        att = torch.softmax(torch.matmul(q, keys.transpose(2, 3)) * self.hd ** -0.5 + mask, dim=-1)
        out = torch.matmul(att, values).transpose(1, 2).reshape(1, self.width, self.heads * self.hd)
        x = x + self.conv1.apply(F.linear(out, self.wo) * self.o_inv, c, 1)
        h = rms(x, self.norm2, self.eps)
        c = self.conv2.coefficients(h)
        h = self.conv2.apply(h, c, 0)
        g = silu(F.linear(h, self.w1) * self.w1_inv) * (F.linear(h, self.w3) * self.w3_inv)
        out = F.linear(g[:, :, :self.half], self.w2a) * self.w2a_inv + F.linear(g[:, :, self.half:], self.w2b) * self.w2b_inv
        return x + self.conv2.apply(out, c, 1), k_new, v_new


class Drafter(nn.Module):
    def __init__(self, w, cfg, rows, cache, target_norm):
        super().__init__()
        self.eps = cfg["norm_eps"]
        fc = w["fc.weight"]
        parts = [scaled_weight(p.contiguous()) for p in fc.chunk(len(cfg["target_layer_ids"]), dim=1)]
        self.fc = [p[0] for p in parts]
        self.fc_inv = parts[0][1]
        self.context_norm = w["hidden_norm.weight"]
        self.final_norm = w["norm.weight"]
        self.target_norm = target_norm
        self.select, self.select_inv = scaled_weight(w["candidate_selector.hidden_projection.weight"])
        self.layers = nn.ModuleList([DraftLayer(w, i, cfg, rows, cache) for i in range(cfg["num_hidden_layers"])])

    def forward(self, hidden, taps, cos_c, sin_c, cos_b, sin_b, mask, *caches):
        context = sum(F.linear(t, m) for t, m in zip(taps, self.fc)) * self.fc_inv
        context = rms(context, self.context_norm, self.eps)
        x, new = hidden, []
        for i, layer in enumerate(self.layers):
            x, k, v = layer(x, context, cos_c.unsqueeze(1), sin_c.unsqueeze(1), cos_b.unsqueeze(1), sin_b.unsqueeze(1), mask, caches[2 * i], caches[2 * i + 1])
            new += [k, v]
        x = rms(x, self.final_norm, self.eps)
        return (x, F.linear(x, self.select) * self.select_inv, *new)


def weights(dtype=torch.float16):
    folder = snapshot(REPO)
    cfg = json.load(open(os.path.join(folder, "config.json")))
    with safe_open(os.path.join(folder, "model.safetensors"), framework="pt") as f:
        return cfg, {k: f.get_tensor(k).to(dtype) for k in f.keys()}


def main():
    import argparse
    from pathlib import Path

    from lone import convert as lone

    parser = argparse.ArgumentParser()
    parser.add_argument("--out", required=True)
    parser.add_argument("--rows", type=int, default=16)
    parser.add_argument("--cache", type=int, default=256)
    args = parser.parse_args()
    out = Path(args.out)
    out.mkdir(parents=True, exist_ok=True)
    cfg, w = weights()
    with safe_open(os.path.join(snapshot("LiquidAI/LFM3-1.7B"), "model.safetensors"), framework="pt") as f:
        norm = f.get_tensor("model.embedding_norm.weight").float()
    print("head norm", float(norm.abs().min()), float(norm.abs().max()))
    module = Exported(Drafter(w, cfg, args.rows, args.cache, (1.0 / norm).to(torch.float16)))
    width, dim, hd, kv = cfg["block_size"], cfg["hidden_size"], cfg["head_dim"], cfg["num_key_value_heads"]
    shapes = {"hidden": (1, width, dim)}
    shapes |= {f"tap_{i}": (1, args.rows, dim) for i in cfg["target_layer_ids"]}
    shapes |= {"cos_c": (1, args.rows, hd), "sin_c": (1, args.rows, hd), "cos_b": (1, width, hd), "sin_b": (1, width, hd)}
    shapes |= {"mask": (1, 1, width, args.cache + args.rows + width)}
    names = ["hidden_out", "select"]
    for i in range(cfg["num_hidden_layers"]):
        shapes |= {f"k_{i}": (1, kv, args.cache, hd), f"v_{i}": (1, kv, args.cache, hd)}
        names += [f"k_{i}_out", f"v_{i}_out"]
    example = {k: torch.zeros(s, dtype=torch.float16) for k, s in shapes.items()}
    path = lone._trace_and_convert(module, list(shapes), names, example, "draft", str(out), "lut8")
    print(lone.plan_summary(path))
    for name, key in [("before", "predecessor"), ("after", "successor")]:
        w[f"candidate_selector.{key}_codebook"].numpy().tofile(out / f"select.{name}")


class Exported(nn.Module):
    def __init__(self, drafter):
        super().__init__()
        self.drafter = drafter

    def forward(self, hidden, t0, t1, t2, t3, t4, cos_c, sin_c, cos_b, sin_b, mask, *caches):
        x, select, *new = self.drafter(hidden, [t0, t1, t2, t3, t4], cos_c, sin_c, cos_b, sin_b, mask, *caches)
        return (x * self.drafter.target_norm, select, *new)


if __name__ == "__main__":
    main()
