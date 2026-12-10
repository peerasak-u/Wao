#!/usr/bin/env python3
"""Writes the ONNX graph the app runs Paxa PoopeyASR-50M with, holding no weights.

    uv run --with onnx==1.23.2 --with onnxruntime==1.32.0 --with numpy --with safetensors python -I tools/build_poopey_graph.py

Paxa's own exporter (tools/onnx_export.py in github.com/paxalabs/paxa-poopeyasr, Apache-2.0, pinned below) writes the
whole-clip network from Paxa's release files, config.json and model.int8.safetensors, fetched from the folder the app
downloads them from. Every tensor of that graph is a release tensor under its own name, so each one is rewritten to
read its bytes in place from model.int8.safetensors (ONNX external data: file, offset, length). What remains inline
are the exporter's few constants (sqrt 2, 0.5, shapes), at most MAX_INLINE bytes. On the phone ONNX Runtime loads the
graph from the app bundle and the tensors from the downloaded file, unchanged.

The outputs are checked against the graph with its weights inside, on a second of noise, to the bit.
"""
import hashlib
import json
import struct
import sys
import tempfile
import urllib.request
from pathlib import Path

import numpy as np
import onnx
from onnx import numpy_helper

ROOT = Path(__file__).resolve().parent.parent
CACHE = ROOT / ".model-cache/paxa-poopeyasr-50m"
OUT = ROOT / "Packages/WaoCore/Sources/WaoInference/Resources/paxa-poopeyasr-50m.int8.onnx"
WEIGHTS = "model.int8.safetensors"
MAX_INLINE = 4096

RELEASE = "https://weights.paxalabs.com/paxa-poopeyasr-50m/"
EXPORTER = "https://raw.githubusercontent.com/paxalabs/paxa-poopeyasr/26d86bd5278c104311cfb3eba140cbf1915dd7aa/tools/onnx_export.py"
PINS = {
    "config.json": "78358f5c3641330c906baa889367943c5d7d145d3c88a234f4112a7b24c4ca4b",
    WEIGHTS: "7eab7579fcf01491119c088eccef7d009095bb6ff877d77f99d11ffaafef001a",
    "onnx_export.py": "a272b6c53fe63c18e09c6724b8568a200bfd7053f1081aa6fc87bf43cd22976e",
}


def fetch(name, url):
    path = CACHE / name
    if not path.exists() or hashlib.sha256(path.read_bytes()).hexdigest() != PINS[name]:
        CACHE.mkdir(parents=True, exist_ok=True)
        # Paxa's CDN refuses urllib's own User-Agent.
        with urllib.request.urlopen(urllib.request.Request(url, headers={"User-Agent": "wao-build"})) as r:
            data = r.read()
        if hashlib.sha256(data).hexdigest() != PINS[name]:
            sys.exit(f"{url} is not the pinned file")
        path.write_bytes(data)
    return path


def tensor_ranges(path):
    raw = path.read_bytes()
    n = struct.unpack("<Q", raw[:8])[0]
    header = json.loads(raw[8:8 + n])
    header.pop("__metadata__", None)
    return raw, {k: (8 + n + v["data_offsets"][0], v["data_offsets"][1] - v["data_offsets"][0]) for k, v in header.items()}


def strip(model, raw, ranges):
    inline = 0
    for t in model.graph.initializer:
        data = numpy_helper.to_array(t).tobytes()
        if t.name not in ranges:
            inline += len(data)
            continue
        offset, length = ranges[t.name]
        if raw[offset:offset + length] != data:
            sys.exit(f"{t.name} in the graph is not the bytes of {t.name} in {WEIGHTS}")
        for field in ("raw_data", "float_data", "int32_data", "int64_data", "double_data", "uint64_data"):
            t.ClearField(field)
        t.data_location = onnx.TensorProto.EXTERNAL
        del t.external_data[:]
        for key, value in (("location", WEIGHTS), ("offset", str(offset)), ("length", str(length))):
            entry = t.external_data.add()
            entry.key, entry.value = key, value
    if inline > MAX_INLINE:
        sys.exit(f"{inline} bytes of tensors are not release tensors; expected only the exporter's small constants")
    return inline


def same_outputs(full, light, folder):
    import onnxruntime as ort
    features = np.random.default_rng(0).standard_normal((100, 128)).astype(np.float32)
    options = ort.SessionOptions()
    options.add_session_config_entry("session.model_external_initializers_file_folder_path", str(folder))
    a = ort.InferenceSession(str(full), providers=["CPUExecutionProvider"]).run(None, {"features": features})
    b = ort.InferenceSession(light.read_bytes(), options, providers=["CPUExecutionProvider"]).run(None, {"features": features})
    return all(np.array_equal(x, y) for x, y in zip(a, b))


def main():
    for name in ("config.json", WEIGHTS):
        fetch(name, RELEASE + name)
    exporter = fetch("onnx_export.py", EXPORTER)
    sys.path.insert(0, str(exporter.parent))
    import onnx_export

    raw, ranges = tensor_ranges(CACHE / WEIGHTS)
    with tempfile.TemporaryDirectory() as tmp:
        full = onnx_export.export(CACHE, tmp, "int8")["model.int8.onnx"]
        model = onnx.load(str(full))
        inline = strip(model, raw, ranges)
        onnx.save_model(model, str(OUT))
        try:
            same = same_outputs(full, OUT, CACHE)
        except ImportError:
            same = None
    print(f"{OUT.relative_to(ROOT)}: {OUT.stat().st_size} bytes, {inline} bytes inline, "
          f"{len(ranges)} tensors read from {WEIGHTS}" + {True: ", outputs identical", False: "", None: ", onnxruntime not installed: outputs unchecked"}[same])
    if same is False:
        sys.exit("the graph without weights computes something else")


if __name__ == "__main__":
    main()
