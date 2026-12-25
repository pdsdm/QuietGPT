import argparse
import json
import shutil
import struct
import subprocess
from pathlib import Path

import coremltools as ct
import coremltools.optimize.coreml as cto
import numpy as np
import torch
from safetensors.torch import load_file
from torch.nn import functional as F
from transformers import AutoTokenizer

LAYERS, HEADS, WIDTH, HEAD = 12, 12, 384, 32
WINDOW = 64

QUESTIONS = [
    "buenas", "ok perfecto", "capital of Italy", "quién inventó el teléfono", "escribe un cuento corto",
    "translate good night to French", "cuéntame un chiste", "cuánto es 12 más 30", "how does gravity work",
    "recomiéndame una serie", "write an email to my friend", "ideas para cenar", "what is quantum physics",
    "quin temps farà avui", "últimas noticias", "cómo aprender a tocar la guitarra", "who won the league",
    "qué es la inflación", "haz una lista de verbos", "thanks", "explain the French revolution",
    "un nombre para mi gato", "consejos para dormir mejor", "best movies of the year",
]
PASSAGES = [
    "La reunión de vecinos se celebrará el jueves a las siete de la tarde en el vestíbulo.",
    "The museum opens every day from ten to six, except on Mondays.",
    "El riu neix a la serralada i desemboca al mar després de cent quilòmetres.",
    "The software update fixes several problems with the camera and the battery.",
    "El precio incluye el transporte, la instalación y dos años de servicio técnico.",
    "Introduce la contraseña y pulsa el botón de aceptar para continuar.",
    "The study included two hundred patients over a period of three years.",
    "Capítulo primero. Disposiciones generales y ámbito de aplicación.",
    "Total: 45,00 euros",
    "The author describes his childhood in a small village near the coast.",
]


def rope(length, base):
    inverse = 1.0 / (base ** (torch.arange(0, HEAD, 2).float() / HEAD))
    angles = torch.arange(length).float()[:, None] * inverse
    angles = torch.cat((angles, angles), dim=-1)
    return angles.cos()[None, None], angles.sin()[None, None]


def turn(x, cos, sin):
    left, right = x.split(HEAD // 2, dim=-1)
    return x * cos + torch.cat((-right, left), dim=-1) * sin


class Encoder(torch.nn.Module):
    def __init__(self, weights, length):
        super().__init__()
        self.length = length
        for name, value in weights.items():
            if "tok_embeddings" not in name:
                self.register_buffer(name.replace(".", "_"), value.float())
        for name, base in (("far", 150000.0), ("near", 160000.0)):
            cos, sin = rope(length, base)
            self.register_buffer(name + "_cos", cos)
            self.register_buffer(name + "_sin", sin)
        steps = torch.arange(length)
        gap = (steps[:, None] - steps[None]).abs()
        self.register_buffer("band", torch.where(gap <= WINDOW, 0.0, -10000.0)[None, None])

    def weight(self, name):
        return getattr(self, name.replace(".", "_"))

    def norm(self, x, name):
        return F.layer_norm(x, (WIDTH,), self.weight(name), None, 1e-5)

    def forward(self, embeddings, mask):
        x = self.norm(embeddings, "embeddings.norm.weight")
        hidden = ((1.0 - mask) * -10000.0).reshape(1, 1, 1, self.length)
        near = torch.maximum(self.band + hidden, torch.tensor(-10000.0))
        for index in range(LAYERS):
            key = f"layers.{index}."
            far = index % 3 == 0
            cos, sin = (self.far_cos, self.far_sin) if far else (self.near_cos, self.near_sin)
            y = x if index == 0 else self.norm(x, key + "attn_norm.weight")
            y = F.linear(y, self.weight(key + "attn.Wqkv.weight"))
            q, k, v = (part.reshape(1, self.length, HEADS, HEAD).transpose(1, 2) for part in y.split(WIDTH, dim=-1))
            scores = turn(q, cos, sin) @ turn(k, cos, sin).transpose(2, 3) * HEAD**-0.5
            y = torch.softmax(scores + (hidden if far else near), dim=-1) @ v
            x = x + F.linear(y.transpose(1, 2).reshape(1, self.length, WIDTH), self.weight(key + "attn.Wo.weight"))
            y, gate = F.linear(self.norm(x, key + "mlp_norm.weight"), self.weight(key + "mlp.Wi.weight")).split(1536, dim=-1)
            x = x + F.linear(F.silu(y) * gate, self.weight(key + "mlp.Wo.weight"))
        return self.norm(x[:, :1], "final_norm.weight").reshape(1, WIDTH)


def byte_values():
    shown = [*range(33, 127), *range(161, 173), *range(174, 256)]
    table = {chr(value): value for value in shown}
    hidden = [value for value in range(256) if value not in shown]
    table.update({chr(256 + index): value for index, value in enumerate(hidden)})
    return table


def pack_words(source, target):
    model = json.loads((source / "tokenizer.json").read_text())["model"]
    table = byte_values()
    vocab = model["vocab"]
    words = sorted((bytes(table[letter] for letter in word), number) for word, number in vocab.items())
    offsets = np.cumsum([0] + [len(word) for word, _ in words]).astype("<u4")
    merges = []
    for rank, (left, right) in enumerate(model["merges"]):
        merges.append((vocab[left] << 32 | vocab[right], rank, vocab[left + right]))
    merges.sort()
    with target.open("wb") as out:
        out.write(struct.pack("<4sIII", b"QWRD", len(words), len(merges), int(offsets[-1])))
        out.write(np.array([key for key, _, _ in merges], dtype="<u8").tobytes())
        out.write(np.array([rank for _, rank, _ in merges], dtype="<u4").tobytes())
        out.write(np.array([result for _, _, result in merges], dtype="<u4").tobytes())
        out.write(offsets.tobytes())
        out.write(np.array([number for _, number in words], dtype="<u4").tobytes())
        out.write(b"".join(word for word, _ in words))


def pack_table(table, target):
    values = table.float().numpy()
    scale = np.maximum(np.abs(values).max(axis=1), 1e-9) / 127
    np.clip(np.round(values / scale[:, None]), -127, 127).astype(np.int8).tofile(target / "table.q8")
    scale.astype("<f2").tofile(target / "table.scale")


def pack_center(source, table, encoder, length, target):
    words = AutoTokenizer.from_pretrained(source)

    def mean(texts):
        vectors = []
        for text in texts:
            ids = words(text)["input_ids"]
            embeddings = torch.zeros(1, length, WIDTH)
            embeddings[0, : len(ids)] = table[ids].float()
            mask = torch.zeros(1, length)
            mask[0, : len(ids)] = 1
            with torch.no_grad():
                vectors.append(F.normalize(encoder(embeddings, mask)[0], dim=0))
        return torch.stack(vectors).mean(dim=0)

    np.stack([mean(PASSAGES).numpy(), mean(QUESTIONS).numpy()]).astype("<f4").tofile(target / "center.f32")


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=Path("bundles/granite-src/original"))
    parser.add_argument("--out", type=Path, default=Path("bundles/granite-embed-app"))
    parser.add_argument("--length", type=int, default=128)
    args = parser.parse_args()
    args.out.mkdir(parents=True, exist_ok=True)
    weights = load_file(args.source / "model.safetensors")
    encoder = Encoder(weights, args.length).eval()
    example = (torch.zeros(1, args.length, WIDTH), torch.ones(1, args.length))
    with torch.no_grad():
        traced = torch.jit.trace(encoder, example)
    model = ct.convert(
        traced,
        inputs=[
            ct.TensorType(name="embeddings", shape=example[0].shape, dtype=np.float16),
            ct.TensorType(name="mask", shape=example[1].shape, dtype=np.float16),
        ],
        outputs=[ct.TensorType(name="vector", dtype=np.float16)],
        minimum_deployment_target=ct.target.iOS18,
        compute_units=ct.ComputeUnit.CPU_AND_NE,
        skip_model_load=True,
    )
    config = cto.OptimizationConfig(cto.OpLinearQuantizerConfig(mode="linear_symmetric", dtype="int8", granularity="per_channel"))
    model = cto.linear_quantize_weights(model, config)
    package = args.out.with_name(args.out.name + ".mlpackage")
    shutil.rmtree(package, ignore_errors=True)
    model.save(str(package))
    pack_table(weights["embeddings.tok_embeddings.weight"], args.out)
    pack_words(args.source, args.out / "words.bin")
    pack_center(args.source, weights["embeddings.tok_embeddings.weight"], encoder, args.length, args.out)
    shutil.rmtree(args.out / "Encoder.mlmodelc", ignore_errors=True)
    subprocess.run(["xcrun", "coremlcompiler", "compile", package, args.out, "--platform", "iOS", "--deployment-target", "18.0"], check=True, stdout=subprocess.DEVNULL)
    (args.out / f"{package.stem}.mlmodelc").rename(args.out / "Encoder.mlmodelc")
    manifest = {"length": args.length, "width": WIDTH, "rows": 180000, "start": 179934, "end": 179938}
    (args.out / "manifest.json").write_text(json.dumps(manifest, indent=2) + "\n")


if __name__ == "__main__":
    main()
