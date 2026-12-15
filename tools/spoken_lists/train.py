# /// script
# requires-python = ">=3.11,<3.14"
# dependencies = ["numpy==2.5.5", "mlx==0.32.5", "pythainlp==5.4.0"]
# ///
"""Trains the spoken list tagger on text from generate.py. Needs a Mac with Apple silicon.

    uv run tools/spoken_lists/train.py --name base --steps 8000

One tag per character (generate.py), read by a small convolution and attention network. Runs, checkpoints and scores
stay in .model-cache/spoken_lists/runs/<name>.
"""
import argparse
import json
import math
import multiprocessing as mp
import re
import sys
import time
from functools import partial
from pathlib import Path

import mlx.core as mx
import mlx.nn as nn
import mlx.optimizers as optim
import numpy as np
from mlx.utils import tree_flatten, tree_map, tree_unflatten

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE))
import generate as g  # noqa: E402

RUNS = HERE.parents[1] / ".model-cache" / "spoken_lists" / "runs"

VOCAB = len(g.ALPHABET) + 2
O, N, N_, B, B_, I, I_, E, E_ = range(9)
TAGS = 9


def moves(before, first, last):
    """Ones for what may follow what, start a text and end it. before[s] lists what may stand in front of s."""
    n = len(before)
    step, start, stop = np.zeros((n, n), np.float32), np.zeros(n, np.float32), np.zeros(n, np.float32)
    for s, allowed in enumerate(before):
        step[list(allowed), s] = 1
    start[list(first)] = stop[list(last)] = 1
    return step, start, stop


# Which tag may follow which, for the loss.
FOLLOWS = moves([(O,), (O, I, I_), (N, N_), (O, I, I_), (B, B_), (N, N_, B, B_), (I, I_), (I, I_), (E, E_)], (O, N, B), (O, I, I_, E, E_))

# Reading a list is stricter. A state also knows the item's place, so that there are at least two items and the second one
# can't be called ข้อสาม. The last place of each kind stands for all later ones too.
PLACES = {N: 12, B: 2}


def reading():
    """(tag, place, the states that may come before) of every state."""
    states, done = [(O, 0, [0])], []
    for begin, places in PLACES.items():
        for place in range(1, places + 1):
            s = len(states)
            before = [0] if place == 1 else [s - 2, s - 1] + [s + 2, s + 3] * (place == places)
            states += [(begin, place, before), (begin + 1, place, [s, s + 1]), (I, place, [s, s + 1]), (I_, place, [s + 2, s + 3])]
            done += [s + 2, s + 3] * (place > 1)
    s = len(states)
    return states + [(E, 0, done), (E_, 0, [s, s + 1])], [0, *done, s, s + 1]


STATES, DONE = reading()
TAG, PLACE = (np.array([state[i] for state in STATES]) for i in (0, 1))
NEVER = -1e4
STEP, FIRST, LAST = (np.where(m > 0, 0, NEVER) for m in moves(
    [before for *_, before in STATES], [s for s, (tag, place, _) in enumerate(STATES) if tag in (O, N, B) and place < 2], DONE))

SAID = {"แรก": (1,), "สิบ": (10,), "สิบเอ็ด": (11,)}
for _k, _word in enumerate(g.NUMBERS[1:10], 1):
    SAID |= {_word: (_k,)} | ({"สิบ" + _word: (10, 10 + _k)} if _k > 1 else {})  # สิบสองคน is the tenth item about สองคน, or the twelfth
NUMBER = re.compile("|".join(sorted(SAID, key=len, reverse=True)) + r"|\d+")
TAKEN_BACK = re.compile(" ?(?:เอย|เอ้ย|เอ๊ย|อ้ย|อ๊ย|เฮ้ย|อุ๊ย|เอ่อ|ไม่ใช|ไม่สิ|ไม่ไม่|โทษที|ขอโทษ)")


def numbers(text):
    """Where a text has a number, and the places in a list it can name."""
    for m in NUMBER.finditer(text):
        another = m[0] in ("หนึ่ง", "1") and "อีก" in text[max(0, m.start() - 12): m.start()]  # อีกข้อหนึ่ง
        if not another and not TAKEN_BACK.match(text, m.end()):  # ข้อสาม เอ้ย ข้อสอง
            yield m.start(), SAID.get(m[0]) or (int(m[0]),)


# Model

class Attention(nn.Module):
    def __init__(self, dim, heads):
        super().__init__()
        self.heads = heads
        self.qkv = nn.Linear(dim, 3 * dim, bias=False)
        self.out = nn.Linear(dim, dim, bias=False)

    def __call__(self, x, mask):
        b, n, d = x.shape
        q, k, v = (a.reshape(b, n, self.heads, -1).transpose(0, 2, 1, 3) for a in mx.split(self.qkv(x), 3, -1))
        turn = partial(mx.fast.rope, dims=d // self.heads, traditional=False, base=10000.0, scale=1.0, offset=0)
        x = mx.fast.scaled_dot_product_attention(turn(q), turn(k), v, scale=(d // self.heads) ** -.5, mask=mask)
        return self.out(x.transpose(0, 2, 1, 3).reshape(b, n, d))


class Block(nn.Module):
    def __init__(self, dim, heads, wide, drop, local):
        super().__init__()
        if local:
            self.local = nn.Conv1d(dim, dim, local, padding=local // 2, groups=dim)
        self.before_attention, self.before_wide = nn.LayerNorm(dim), nn.LayerNorm(dim)
        self.attention = Attention(dim, heads)
        self.wide, self.narrow = nn.Linear(dim, wide), nn.Linear(wide, dim)
        self.drop = nn.Dropout(drop)

    def __call__(self, x, mask, here):
        if "local" in self:
            x = x + self.local(x * here)
        x = x + self.drop(self.attention(self.before_attention(x), mask))
        return x + self.drop(self.narrow(nn.gelu_approx(self.wide(self.before_wide(x)))))


class Tagger(nn.Module):
    def __init__(self, dim=208, layers=4, heads=4, wide=416, near=128, stride=2, local=0, loops=1, drop=0.1):
        super().__init__()
        self.shape = dict(dim=dim, layers=layers, heads=heads, wide=wide, near=near, stride=stride, local=local, loops=loops, drop=drop)
        self.stride, self.loops = stride, loops
        self.letters = nn.Embedding(VOCAB, near)
        self.near = nn.Conv1d(near, near, 5, padding=2)
        self.down = nn.Conv1d(near, dim, 2 * stride + 1, stride=stride, padding=stride)
        self.blocks = [Block(dim, heads, wide, drop, local) for _ in range(layers)]
        self.after = nn.LayerNorm(dim)
        self.up = nn.Linear(dim, near * stride)
        self.mix = nn.Conv1d(near, near, 5, padding=2)
        self.tags = nn.Linear(near, TAGS + 2)
        self.drop = nn.Dropout(drop)

    def features(self, ids):
        """ids: batch x length, zero padded to a multiple of the stride."""
        there = (ids != 0)[..., None]
        x = self.letters(ids) * there
        x = (x + nn.gelu_approx(self.near(x))) * there
        y = self.drop(self.down(x)[:, : ids.shape[1] // self.stride])
        here = there[:, :: self.stride]
        for block in self.blocks * self.loops:
            y = block(y, here[:, None, None, :, 0], here)
        x = (x + self.up(self.after(y)).reshape(*ids.shape, -1)) * there
        return x + nn.gelu_approx(self.mix(x))

    def __call__(self, ids):
        """batch x length x 11: a score for each tag, and two that only training uses, for "a word starts here" and "the
        speaker paused before this"."""
        return self.tags(self.features(ids))


# Reading a list out of the scores

def decode(scores, text):
    """The best path: (its score minus that of no list at all, its tags). `scores` is length x 11."""
    each = scores[:, TAG]
    for t, c in enumerate(text):
        if c in g.HANGING:  # nothing starts at a vowel sign or a tone mark
            each[t, TAG % 2 == 1] = NEVER
    for t, places in numbers(text):  # a marker names its own place
        each[t, np.isin(TAG, (N, N_)) & (PLACE < PLACES[N]) & ~np.isin(PLACE, places)] = NEVER
    score, back = FIRST + each[0], np.zeros((len(each), len(STATES)), np.int64)
    for t in range(1, len(each)):
        ways = score[:, None] + STEP
        back[t] = ways.argmax(0)
        score = ways.max(0) + each[t]
    score = score + LAST
    nothing, score[0] = score[0], -np.inf
    s = int(score.argmax())
    best, tags = float(score[s] - nothing), []
    for t in range(len(each) - 1, -1, -1):
        tags.append(int(TAG[s]))
        s = back[t, s]
    return best, tags[::-1]


def render(text, tags):
    """The text as the app prints it."""
    starts = [i for i, t in enumerate(tags) if t in (N, B, E)]
    if not starts:
        return text
    lines = [text[: starts[0]].strip()]
    for count, (start, stop) in enumerate(zip(starts, starts[1:] + [len(text)]), 1):
        body = start + (tags[start] != E)
        while body < stop and tags[body] in (N_, B_):
            body += 1
        lines.append({N: f"{count}. ", B: "• ", E: ""}[tags[start]] + text[body:stop].strip())
    return "\n".join(line for line in lines if line)


def annotated(path):
    """Rows of a test file: (kind, text, tags). Rows that mark items nobody announced get a kind of their own."""
    rows = []
    for line in path.read_text(encoding="utf-8").splitlines():
        kind, marked = line.split("\t")
        text, tags, state = "", [], O
        for m in re.finditer(r"\[([^\]]*)\]|\{([^}]*)\}|(\|)|([^\[{|]+)", marked):
            if m[3]:
                state = E
            elif m[4]:
                text, tags, state = text + m[4], tags + [state] + [g.inside(state)] * (len(m[4]) - 1), g.inside(state)
            else:
                marker, begin = (m[1], N) if m[1] is not None else (m[2], B)
                text, tags, state = text + marker, tags + [begin] * bool(marker) + [begin + 1] * (len(marker) - 1), I
        rows.append(("unmarked" if "{}" in marked else kind, text, tags))
    return rows


# Batches come in a few widths, so that each one is compiled once. All are multiples of 2, 3 and 4.
WIDTHS = (36, 60, 84, 108, 132, 168, 204, 252, 312, 384, 480, 600, 756, 984, 1404)


def width_of(n):
    return next((w for w in WIDTHS if w >= n), -(-n // 12) * 12)


def stack(rows, width, fill=0, kind=np.uint8):
    out = np.full((len(rows), width), fill, kind)
    for i, row in enumerate(rows):
        out[i, : len(row)] = row
    return out


def read(model, texts, budget=48000):
    """decode() for every text."""
    model.eval()
    ids, groups, out = [g.encode(t) for t in texts], {}, [None] * len(texts)
    for i, row in enumerate(ids):
        groups.setdefault(width_of(len(row)), []).append(i)
    for width, group in groups.items():
        size = max(1, budget // width)
        for at in range(0, len(group), size):
            part = group[at: at + size]
            scores = np.array(model(mx.array(stack([ids[i] for i in part], width))).astype(mx.float32))
            for row, i in enumerate(part):
                out[i] = decode(scores[row, : len(ids[i])], texts[i])
    return out


def tally(rows, found, threshold=0.0, show=None):
    """What a reader would see. rows: (kind, text, tags); found: read(model, texts)."""
    c = dict(lists=0, exact=0, ending=0, wrong=0, untouched=0, plain=0, false=0)
    for (kind, text, gold), (margin, tags) in zip(rows, found):
        want, got = render(text, gold), render(text, tags) if margin > threshold else text
        if want == text:
            c["plain"] += 1
            c["false"] += got != text
        else:
            c["lists"] += 1
            items = [[i for i, t in enumerate(x) if t in (N, B, I)] for x in (gold, tags)]
            c["exact" if got == want else "untouched" if got == text else "ending" if items[0] == items[1] else "wrong"] += 1
        if show and got != want:
            show(kind, margin, g.annotate(text, gold), g.annotate(text, tags) if margin > threshold else "-")
    return c


def known():
    """Earlier test sets, by name. They show which mistakes are left; nothing is trained on them."""
    names = ("positive", "negative", "blind-positive", "blind-negative", "mixed", "fresh", "audit", "qualification")
    sets = {name: annotated(HERE / f"poopey-{name}.tsv") for name in names}
    return {name: [r for r in rows if r[0] not in ("unscorable", "unmarked")] for name, rows in sets.items()}


def tests():
    """Text the network is not trained on, by name: (kind, text, tags)."""
    composer, earlier = g.Composer(g.Bank("valid"), seed=7), known()
    return {"generated": [("generated", *composer.example()[:2]) for _ in range(3000)],
            "written": [("written", *row[:2]) for row in composer.as_written() if row[0]],
            "everyday": [("everyday", *composer.example("talk")[:2]) for _ in range(4000)],
            "earlier": [row for rows in earlier.values() for row in rows], "qualification": earlier["qualification"]}


# Training

def feed(seed, queue, budget):
    composer = g.Composer(g.Bank("train"), seed)
    waiting = {w: [] for w in WIDTHS}
    while True:
        text, tags, words = composer.example()
        rows = waiting[width := width_of(len(text))]
        rows.append((g.encode(text), [tag | word << 4 for tag, word in zip(tags, words)]))
        if len(rows) == budget // width:
            queue.put((stack([r[0] for r in rows], width), stack([r[1] for r in rows], width)))
            rows.clear()


def windows(seed, queue, budget):
    """Batches of web text with about a fifth of the letters hidden, a few neighbours at a time. Bit 7 of a mark says
    that the writer paused here, bit 8 that the letter is hidden."""
    stream, rng = np.load(g.WEB / "stream.npy", mmap_mode="r"), np.random.default_rng(seed)
    while True:
        width = int(rng.choice(WIDTHS[2:13]))
        marks = stream[rng.integers(0, len(stream) - width, budget // width)[:, None] + np.arange(width)].astype(np.int32)
        begins, length, hidden = rng.random(marks.shape) < .05, rng.integers(1, 9, marks.shape), np.zeros(marks.shape, bool)
        for k in range(8):
            hidden[:, k:] |= (begins & (length > k))[:, :width - k]
        queue.put((np.where(hidden, 1, marks & 127).astype(np.uint8), marks | hidden << 8))


def language_loss(model, ids, marks):
    """How well the network fills in hidden letters, and finds the pauses."""
    x, hidden = model.features(ids), (marks >= 256).astype(mx.float32)
    letters, pause = (x @ model.letters.weight.T).astype(mx.float32), model.tags(x)[..., TAGS + 1].astype(mx.float32)
    guess = (nn.losses.cross_entropy(letters, marks & 127) * hidden).sum() / hidden.sum()
    return guess + nn.losses.binary_cross_entropy(pause, ((marks & 128) > 0).astype(mx.float32))


def tag_loss(scores, tags, there):
    return (nn.losses.cross_entropy(scores[..., :TAGS], tags) * there).sum() / there.sum()


def path_loss(scores, tags, there):
    """Minus the log probability of the right tags among all that FOLLOWS allows, averaged over texts."""
    each, (step, first, last) = scores[..., :TAGS], map(mx.array, FOLLOWS)
    right = (mx.take_along_axis(each, tags[..., None], -1)[..., 0] * there).sum(1)
    # Products of matrices that say how much weight every way from one tag to another has, neighbours first. What is
    # divided out to keep them near one is added back as a logarithm.
    most = mx.stop_gradient(each.max(-1, keepdims=True))
    weight, total = mx.exp(each - most), (most[..., 0] * there).sum(1)
    stay = mx.eye(TAGS)
    ways = mx.where(there[:, 1:, None, None] > 0, step * weight[:, 1:, None, :], stay)
    while ways.shape[1] > 1:
        if ways.shape[1] % 2:
            ways = mx.concatenate([ways, mx.broadcast_to(stay, (ways.shape[0], 1, TAGS, TAGS))], 1)
        ways = ways[:, ::2] @ ways[:, 1::2]
        most = mx.stop_gradient(ways.max((2, 3), keepdims=True)) + 1e-30
        ways, total = ways / most, total + mx.log(most[..., 0, 0]).sum(1)
    every = ((first * weight[:, 0])[:, None] @ ways[:, 0] @ last[:, None])[:, 0, 0]
    return (mx.log(every + 1e-30) + total - right).mean()


def main():
    p = argparse.ArgumentParser()
    p.add_argument("--name", required=True)
    p.add_argument("--steps", type=int, default=8000)
    p.add_argument("--budget", type=int, default=24000, help="characters per batch, padding included")
    p.add_argument("--lr", type=float, default=2e-3)
    p.add_argument("--path", type=float, default=0.0, help="weight of the whole-path loss")
    p.add_argument("--chars", type=float, default=1.0, help="weight of the per-character loss")
    p.add_argument("--words", type=float, default=0.0, help="weight of the loss for where words and clauses start")
    p.add_argument("--seed", type=int, default=1)
    p.add_argument("--workers", type=int, default=2)
    p.add_argument("--every", type=int, default=2000)
    p.add_argument("--start", help="run to continue from")
    p.add_argument("--language", action="store_true", help="learn Thai from web.py's text instead of tagging lists")
    p.add_argument("--muon", type=float, default=0.0, help="learning rate of Muon for the weight matrices; AdamW keeps the rest")
    for name, value in dict(dim=208, layers=4, heads=4, wide=416, near=128, stride=2, local=0, loops=1).items():
        p.add_argument(f"--{name}", type=int, default=value)
    p.add_argument("--drop", type=float, default=0.1)
    a = p.parse_args()

    mx.random.seed(a.seed)
    run = RUNS / a.name
    run.mkdir(parents=True, exist_ok=True)
    model = Tagger(a.dim, a.layers, a.heads, a.wide, a.near, a.stride, a.local, a.loops, a.drop)
    if a.start:
        model.load_weights(str(RUNS / a.start / "model.npz"))
    (run / "args.json").write_text(json.dumps(vars(a) | {"shape": model.shape}, indent=1))
    params = tree_unflatten(tree_flatten(model.trainable_parameters()))
    print(f"{a.name}: {sum(v.size for _, v in tree_flatten(params)):,} parameters", flush=True)

    warm = min(1000, a.steps // 10)

    def rate(top):
        return optim.join_schedules([optim.linear_schedule(top / warm, top, warm), optim.cosine_decay(top, a.steps - warm, top * .02)], [warm])

    optimizer = optim.AdamW(rate(a.lr), betas=[.9, .98], weight_decay=.02, bias_correction=True)
    if a.muon:
        inner = lambda name, w: w.ndim > 1 and not re.match("letters|tags|.*local", name)  # noqa: E731
        optimizer = optim.MultiOptimizer([optim.Muon(rate(a.muon), weight_decay=0), optimizer], [inner])
    optimizer.init(params)
    state = {"params": params, "average": tree_map(lambda v: v, params)}

    def loss(params, ids, marks):
        model.update(tree_map(lambda v: v.astype(mx.bfloat16), params))
        if a.language:
            return language_loss(model, ids, marks)
        scores = model(ids).astype(mx.float32)
        there = (ids != 0).astype(mx.float32)
        tags, starts = marks & 15, mx.stack([marks >= 16, marks >= 32], -1).astype(mx.float32)
        value = a.chars * tag_loss(scores, tags, there) if a.chars else 0
        if a.words:
            value = value + a.words * (nn.losses.binary_cross_entropy(scores[..., TAGS:], starts, reduction="none").sum(-1) * there).sum() / there.sum()
        return value + (a.path * path_loss(scores, tags, there) if a.path else 0)

    @partial(mx.compile, inputs=[state, optimizer.state, mx.random.state], outputs=[state, optimizer.state, mx.random.state])
    def step(ids, marks, keep):
        value, grads = mx.value_and_grad(loss)(state["params"], ids, marks)
        grads, _ = optim.clip_grad_norm(grads, 1.0)
        # MultiOptimizer merges dictionaries by optimizer. Keep the compiled input order across batch widths.
        updated = optimizer.apply_gradients(grads, state["params"])
        state["params"] = tree_map(lambda _, new: new, state["params"], updated)
        state["average"] = tree_map(lambda old, new: old * keep + new * (1 - keep), state["average"], state["params"])
        return value

    context = mp.get_context("spawn")
    queue = context.Queue(64)
    for i in range(a.workers):
        context.Process(target=windows if a.language else feed, args=(a.seed * 1000 + i, queue, a.budget), daemon=True).start()
    sets = {} if a.language else tests()
    began, seen, total, log = time.time(), 0, 0.0, open(run / "log.jsonl", "a")
    for at in range(1, a.steps + 1):
        model.train()
        ids, marks = queue.get()
        value = step(mx.array(ids), mx.array(marks.astype(np.int32)), mx.array(min(.999, at / (at + 10))))
        mx.eval(state, optimizer.state, value)
        seen, total = seen + len(ids), total + value.item()
        if at % 500 == 0:
            print(f"step {at} loss {total / 500:.4f}, {seen / (time.time() - began):.0f} texts/s", flush=True)
            total = 0.0
        if at % a.every == 0 or at == a.steps:
            model.update(state["average"])
            mx.savez(str(run / "model.npz"), **dict(tree_flatten(state["average"])))
            result = {"step": at, "seen": seen} | {name: tally(rows, read(model, [r[1] for r in rows])) for name, rows in sets.items()}
            log.write(json.dumps(result) + "\n")
            log.flush()
            print(json.dumps(result), flush=True)


def load(name):
    run = RUNS / name
    model = Tagger(**json.loads((run / "args.json").read_text())["shape"])
    model.update(tree_unflatten(list(mx.load(str(run / "model.npz")).items())))
    return model


# The file the app reads. Little-endian: magic "WAOLIST1"; u32 dim, layers, heads, wide, near, stride, local, alphabet
# size; f32 threshold; the alphabet as u32 scalars, ids from 2 up; then the tensors in the order they are used. A weight
# matrix is one f32 scale for each output and then outputs x inputs whole bytes. Biases and norms are f32.

def whole_bytes(w):
    """A weight array as (scales, int8), one scale for each output."""
    flat = np.array(w, np.float32).reshape(len(w), -1)
    scales = np.maximum(np.abs(flat).max(1), 1e-8) / 127
    return scales.astype("<f4"), np.clip(np.round(flat / scales[:, None]), -127, 127).astype(np.int8)


def rounded(model):
    """The same model with the weights the app will have."""
    for name, w in tree_flatten(model.parameters()):
        if w.ndim > 1:
            scales, whole = whole_bytes(w)
            model.update(tree_unflatten([(name, mx.array((whole * scales[:, None]).reshape(w.shape)))]))
    return model


def export(model, threshold, path):
    s = model.shape
    out = bytearray(b"WAOLIST1")
    out += np.array([s[k] for k in ("dim", "layers", "heads", "wide", "near", "stride", "local")] + [len(g.ALPHABET)], "<u4").tobytes()
    out += np.array([threshold], "<f4").tobytes() + np.array([ord(c) for c in g.ALPHABET], "<u4").tobytes()

    def put(layer):
        keep = TAGS if layer is model.tags else None
        if layer.weight.ndim > 1:
            for part in whole_bytes(layer.weight):
                out.extend(part[:keep].tobytes())
        else:
            out.extend(np.array(layer.weight, "<f4").tobytes())
        if "bias" in layer:
            out.extend(np.array(layer.bias, "<f4")[:keep].tobytes())

    for layer in (model.letters, model.near, model.down):
        put(layer)
    for b in model.blocks:
        for layer in (b.local, b.before_attention, b.attention.qkv, b.attention.out, b.before_wide, b.wide, b.narrow):
            put(layer)
    for layer in (model.after, model.up, model.mix, model.tags):
        put(layer)
    path.write_bytes(out)


if __name__ == "__main__":
    main()
