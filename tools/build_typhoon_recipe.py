#!/usr/bin/env python3
"""Writes the recipe by which the app turns typhoon-ai's own files into the ones the engine loads.

    tools/build_typhoon_recipe.py NEMO TRANSLIT_PT [--check EDGE_SAFETENSORS TRANSLIT_SAFETENSORS]
    tools/build_typhoon_recipe.py --openthai-edge NEMO

The second writes the same kind of recipe for OpenThai2.1 ASR Edge, a network of Typhoon ASR Edge's shape that the
engine runs as it is. No one has exported its configuration and pieces for the engine, so the recipe spells them out
too: the configuration checked against the .nemo's model_config.yaml, the pieces from its SentencePiece
tokenizer.model. It has no keyword verifiers, so no tokenizer.json either: the engine then decodes without keywords.

A .nemo is an uncompressed tar around a torch checkpoint, and a torch checkpoint is a zip whose tensors are stored
uncompressed. Both downloads are pinned by SHA-256, so every tensor sits at a byte range known in advance, and the
app only copies ranges behind a safetensors header: it never reads the pickle inside. The recipe holds names, shapes,
offsets and hashes, and no weights.

The pickle is read here, once, without executing it: pickletools lists its opcodes, and the few that a state dict is
made of are interpreted below. --check compares the result with files exported by the engine's own tools.
Needs nothing beyond the standard library; run it with `python3 -I`.
"""
import hashlib
import json
import pickletools
import sys
import tarfile
import zipfile
from pathlib import Path

RESOURCES = Path(__file__).resolve().parent.parent / "Packages/WaoCore/Sources/WaoInference/Resources"
OUT = RESOURCES / "typhoon-edge-recipe.json"


class Storage:
    def __init__(self, dtype, key):
        self.dtype, self.key = dtype, key


class Tensor:
    def __init__(self, storage, offset, shape, strides):
        self.storage, self.offset, self.shape, self.strides = storage, offset, shape, strides


class Name(str):
    """A global, kept as its dotted name and never imported."""


MARK = object()


def reduce(name, args):
    if name in ("collections.OrderedDict",):
        return {}
    if name == "torch._utils._rebuild_tensor_v2":
        return Tensor(args[0], args[1], args[2], args[3])
    if name == "torch._utils._rebuild_parameter":
        return args[0]
    raise ValueError(f"unexpected call to {name}")


def interpret(data):
    stack, memo = [], {}

    def pop_to_mark():
        i = len(stack) - 1 - stack[::-1].index(MARK)
        items = stack[i + 1:]
        del stack[i:]
        return items

    for op, arg, _ in pickletools.genops(data):
        n = op.name
        if n in ("PROTO", "FRAME"):
            pass
        elif n == "MARK":
            stack.append(MARK)
        elif n in ("EMPTY_DICT",):
            stack.append({})
        elif n in ("EMPTY_LIST",):
            stack.append([])
        elif n in ("EMPTY_TUPLE",):
            stack.append(())
        elif n in ("BINUNICODE", "SHORT_BINUNICODE", "BININT", "BININT1", "BININT2", "LONG1", "BINFLOAT"):
            stack.append(arg)
        elif n == "NONE":
            stack.append(None)
        elif n in ("NEWTRUE", "NEWFALSE"):
            stack.append(n == "NEWTRUE")
        elif n in ("BINPUT", "LONG_BINPUT"):
            memo[arg] = stack[-1]
        elif n == "MEMOIZE":
            memo[len(memo)] = stack[-1]
        elif n in ("BINGET", "LONG_BINGET"):
            stack.append(memo[arg])
        elif n == "GLOBAL":
            stack.append(Name(arg.replace(" ", ".")))
        elif n == "STACK_GLOBAL":
            name, module = stack.pop(), stack.pop()
            stack.append(Name(f"{module}.{name}"))
        elif n in ("TUPLE1", "TUPLE2", "TUPLE3"):
            k = int(n[-1])
            stack[-k:] = [tuple(stack[-k:])]
        elif n == "TUPLE":
            stack.append(tuple(pop_to_mark()))
        elif n == "BINPERSID":
            kind, dtype, key, *_ = stack.pop()
            assert kind == "storage"
            stack.append(Storage(dtype, key))
        elif n == "REDUCE":
            args, name = stack.pop(), stack.pop()
            stack.append(reduce(name, args))
        elif n == "BUILD":
            stack.pop()  # an OrderedDict's __dict__ (its _metadata)
        elif n == "SETITEM":
            v, k = stack.pop(), stack.pop()
            stack[-1][k] = v
        elif n == "SETITEMS":
            items = pop_to_mark()
            stack[-1].update(zip(items[::2], items[1::2]))
        elif n == "APPEND":
            v = stack.pop()
            stack[-1].append(v)
        elif n == "APPENDS":
            items = pop_to_mark()
            stack[-1].extend(items)
        elif n == "STOP":
            return stack.pop()
        else:
            raise ValueError(f"unexpected opcode {n}")


def checkpoint(path, base, size):
    """(root object, {storage key: absolute byte offset in `path`}) of the torch zip at base..base+size."""
    with open(path, "rb") as f:
        f.seek(base)
        import io
        blob = io.BytesIO(f.read(size))
    z = zipfile.ZipFile(blob)
    offsets, root = {}, None
    for e in z.infolist():
        assert e.compress_type == zipfile.ZIP_STORED, e.filename
        h = blob.getbuffer()[e.header_offset:e.header_offset + 30]
        start = e.header_offset + 30 + int.from_bytes(h[26:28], "little") + int.from_bytes(h[28:30], "little")
        tail = e.filename.split("/", 1)[1]
        if tail == "data.pkl":
            root = interpret(z.read(e))
        elif tail.startswith("data/"):
            offsets[tail[5:]] = (base + start, e.file_size)
        elif tail == "byteorder":
            assert z.read(e) == b"little"
    return root, offsets


def assemble(tensors, offsets, metadata):
    """The safetensors header and the ranges to copy behind it, laid out as the safetensors library lays it out:
    by name within one dtype, metadata first, padded with spaces to 8 bytes."""
    header = {"__metadata__": metadata} if metadata else {}
    ranges, at = [], 0
    for name in sorted(tensors):
        t = tensors[name]
        assert t.storage.dtype == "torch.FloatStorage", (name, t.storage.dtype)
        expect, n = [], 1
        for d in reversed(t.shape):
            expect.insert(0, n)
            n *= d
        assert all(s == e or d == 1 for s, e, d in zip(t.strides, expect, t.shape)), (name, t.shape, t.strides)
        start, size = offsets[t.storage.key]
        assert (t.offset + n) * 4 <= size, name
        header[name] = {"dtype": "F32", "shape": list(t.shape), "data_offsets": [at, at + 4 * n]}
        ranges.append([start + 4 * t.offset, 4 * n])
        at += 4 * n
    text = json.dumps(header, separators=(",", ":"), ensure_ascii=False)
    raw = text.encode()
    pad = -len(raw) % 8
    return text + " " * pad, ranges


def build(path, header, ranges):
    """The assembled file's bytes: what the app has to reproduce."""
    raw = header.encode()
    out = bytearray(len(raw).to_bytes(8, "little") + raw)
    with open(path, "rb") as f:
        for offset, length in ranges:
            f.seek(offset)
            out += f.read(length)
    return bytes(out)


def sha(data):
    return hashlib.sha256(data).hexdigest()


def varints(data):
    """(field, wire type, value) of a protobuf message, values of length-delimited fields as bytes."""
    i = 0

    def varint():
        nonlocal i
        value = shift = 0
        while True:
            byte = data[i]
            i += 1
            value |= (byte & 0x7F) << shift
            shift += 7
            if byte < 0x80:
                return value

    while i < len(data):
        key = varint()
        field, wire = key >> 3, key & 7
        if wire == 0:
            value = varint()
        elif wire == 2:
            n = varint()
            value, i = data[i:i + n], i + n
        elif wire == 5:
            value, i = data[i:i + 4], i + 4
        elif wire == 1:
            value, i = data[i:i + 8], i + 8
        else:
            raise ValueError(f"wire type {wire}")
        yield field, wire, value


def sentencepiece(data):
    """The pieces of a SentencePiece model; asserts what the engine takes for granted."""
    pieces, trainer = [], {}
    for field, _, value in varints(data):
        if field == 1:
            pieces.append(next(v.decode() for f, _, v in varints(value) if f == 1))
        elif field == 2:
            trainer = {f: v for f, _, v in varints(value)}
    assert trainer.get(3) == 2, "not a BPE tokenizer"
    assert trainer.get(40, 0) == 0 and pieces[0] == "<unk>", "<unk> is not piece 0"
    return pieces


def openthai_edge(nemo):
    with tarfile.open(nemo) as tar:
        members = {m.name.rsplit("/", 1)[-1]: m for m in tar}
        member = members["model_weights.ckpt"]
        root, offsets = checkpoint(nemo, member.offset_data, member.size)
        yaml = tar.extractfile(members["model_config.yaml"]).read().decode()
        spm = tar.extractfile(next(m for n, m in members.items() if n.endswith("_tokenizer.model"))).read()
    pieces = sentencepiece(spm)
    # Typhoon ASR Edge's configuration as its engine exported it. Every value the yaml also states is checked against
    # it, so a network that differs fails here instead of loading wrongly.
    config = {
        "sample_rate": 16000,
        "preprocessor": {"n_fft": 512, "win_length": 400, "hop_length": 160, "n_mels": 80, "window": "hann",
                         "normalize": "per_feature", "preemph": 0.97, "log_zero_guard_type": "add",
                         "log_zero_guard_value": 5.960464477539063e-08, "mag_power": 2.0, "dither": 1e-05, "pad_to": 0,
                         "center": True},
        "encoder": {"feat_in": 80, "n_layers": 16, "d_model": 256, "n_heads": 4, "ff_expansion_factor": 4,
                    "subsampling": "dw_striding", "subsampling_factor": 8, "subsampling_conv_channels": 256,
                    "conv_kernel_size": 9, "conv_norm_type": "batch_norm", "self_attention_model": "rel_pos",
                    "xscaling": True, "untie_biases": True, "pos_emb_max_len": 5000, "att_context_size": [-1, -1],
                    "att_context_style": "regular", "conv_context_size": None, "causal_downsampling": False},
        "decoder": {"pred_hidden": 640, "pred_rnn_layers": 1, "vocab_size": len(pieces), "blank_as_pad": True},
        "joint": {"joint_hidden": 640, "activation": "relu", "num_classes": len(pieces), "encoder_hidden": 256},
        "decoding": {"model_type": "tdt", "strategy": "greedy_batch", "max_symbols": 10, "durations": [0, 1, 2, 3, 4]},
        "ctc": {"feat_in": 256, "num_classes": len(pieces), "blank_id": len(pieces)},
        "blank_id": len(pieces),
    }
    stated = [
        "sample_rate: 16000", "normalize: per_feature", "window_size: 0.025", "window_stride: 0.01", "window: hann",
        "features: 80", "n_fft: 512", "dither: 1.0e-05", "pad_to: 0", "feat_in: 80", "n_layers: 16", "d_model: 256",
        "subsampling: dw_striding", "subsampling_factor: 8", "subsampling_conv_channels: 256",
        "causal_downsampling: false", "ff_expansion_factor: 4", "self_attention_model: rel_pos", "n_heads: 4",
        "att_context_style: regular", "xscaling: true", "untie_biases: true", "pos_emb_max_len: 5000",
        "conv_kernel_size: 9", "conv_norm_type: batch_norm", "conv_context_size: null", "blank_as_pad: true",
        "pred_hidden: 640", "pred_rnn_layers: 1", f"vocab_size: {len(pieces)}", "joint_hidden: 640",
        "activation: relu", "encoder_hidden: 256", f"num_classes: {len(pieces)}", "model_type: tdt",
        "max_symbols: 10", "feat_in: 256",
    ]
    lines = {line.strip() for line in yaml.splitlines()}
    missing = [s for s in stated if s not in lines]
    assert not missing, f"model_config.yaml differs from Typhoon ASR Edge's network: {missing}"
    assert "durations:\n  - 0\n  - 1\n  - 2\n  - 3\n  - 4\n" in yaml, "other TDT durations"
    assert "EncDecHybridRNNTCTCBPEModel" in yaml or "aux_ctc:" in yaml, "no CTC head"

    edge = {k: t for k, t in root.items() if t.storage.dtype != "torch.LongStorage"}  # num_batches_tracked
    header, ranges = assemble(edge, offsets, {"source": Path(nemo).name})
    made = build(nemo, header, ranges)
    texts = {
        "edge/config.json": json.dumps(config, indent=1, ensure_ascii=False),
        "edge/vocab.json": json.dumps(pieces, ensure_ascii=False),
    }
    outputs = [{"path": "edge/model.safetensors", "header": header, "ranges": ranges, "size": len(made), "sha256": sha(made)}]
    outputs += [{"path": p, "text": t, "size": len(t.encode()), "sha256": sha(t.encode())} for p, t in texts.items()]
    recipe = {"sources": {Path(nemo).name: {"size": Path(nemo).stat().st_size, "sha256": sha(Path(nemo).read_bytes()), "outputs": outputs}}}
    out = RESOURCES / "openthai-edge-recipe.json"
    out.write_text(json.dumps(recipe, separators=(",", ":"), ensure_ascii=False) + "\n")
    print("wrote", out, out.stat().st_size, f"({len(edge)} tensors, {len(pieces)} pieces)")


def main():
    args = sys.argv[1:]
    if args[:1] == ["--openthai-edge"]:
        return openthai_edge(args[1])
    check = None
    if "--check" in args:
        i = args.index("--check")
        check = args[i + 1:i + 3]
        del args[i:i + 3]
    nemo, pt = args
    with tarfile.open(nemo) as tar:
        member = next(m for m in tar if m.name.endswith("model_weights.ckpt"))
        root, offsets = checkpoint(nemo, member.offset_data, member.size)
    edge = {k: t for k, t in root.items() if t.storage.dtype != "torch.LongStorage"}  # num_batches_tracked
    root, pt_offsets = checkpoint(pt, 0, Path(pt).stat().st_size)
    vocab = {"src": root["sv"], "tgt": root["tv"]}
    config = {"d_model": 256, "n_heads": 4, "n_layers": 3, "ff": 512, "max_pos": 64, "pad": 0, "bos": 1, "eos": 2,
              "max_src": 40, "max_tgt": 40}

    recipe = {"sources": {}}
    for i, (source, path, name, tensors, offs, meta, texts) in enumerate([
        ("typhoon_asr_edge.nemo", nemo, "edge/model.safetensors", edge, offsets, {"source": Path(nemo).name}, {}),
        ("translit_nn.pt", pt, "translit/model.safetensors", root["state"], pt_offsets, None,
         {"translit/vocab.json": json.dumps(vocab, ensure_ascii=False), "translit/config.json": json.dumps(config)}),
    ]):
        header, ranges = assemble(tensors, offs, meta)
        made = build(path, header, ranges)
        if check:
            exported = Path(check[i]).read_bytes()
            print(name, "byte-identical to the engine's export" if made == exported else "DIFFERS", len(made), len(exported))
            assert made == exported
        outputs = [{"path": name, "header": header, "ranges": ranges, "size": len(made), "sha256": sha(made)}]
        outputs += [{"path": p, "text": t, "size": len(t.encode()), "sha256": sha(t.encode())} for p, t in texts.items()]
        recipe["sources"][source] = {"size": Path(path).stat().st_size, "sha256": sha(Path(path).read_bytes()), "outputs": outputs}
    OUT.write_text(json.dumps(recipe, separators=(",", ":"), ensure_ascii=False) + "\n")
    print("wrote", OUT, OUT.stat().st_size)


main()
