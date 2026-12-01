#!/usr/bin/env python3
"""Writes the recipe by which the app turns typhoon-ai's own files into the ones the engine loads.

    tools/build_typhoon_recipe.py NEMO TRANSLIT_PT [--check EDGE_SAFETENSORS TRANSLIT_SAFETENSORS]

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

OUT = Path(__file__).resolve().parent.parent / "Packages/WaoCore/Sources/WaoInference/Resources/typhoon-edge-recipe.json"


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


def main():
    args = sys.argv[1:]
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
