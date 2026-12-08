"""Deterministic helpers shared by every pipeline stage (mirrors lib/core/utils)."""
from __future__ import annotations

import math
import re
from typing import Optional, Sequence

EMBED_DIM = 384
_FNV_OFFSET = 0xCBF29CE484222325
_FNV_PRIME = 0x100000001B3
_MASK64 = 0xFFFFFFFFFFFFFFFF

STOPWORDS = frozenset(
    "the a an and or of to in on at is am are was were be i we you it this that "
    "for with my our your will from by as so".split()
)
_TOKEN_RE = re.compile(r"[a-z0-9]+")


def fnv1a64(text: str) -> int:
    h = _FNV_OFFSET
    for b in text.encode("utf-8"):
        h ^= b
        h = (h * _FNV_PRIME) & _MASK64
    return h


def stable_id(prefix: str, *parts: str) -> str:
    """Deterministic id: prefix + 16 hex chars of FNV-1a64 over the joined parts."""
    return f"{prefix}_{fnv1a64('|'.join(parts)):016x}"


def tokenize(text: str) -> list[str]:
    return [t for t in _TOKEN_RE.findall(text.lower()) if len(t) >= 2 and t not in STOPWORDS]


def embed_text(text: str) -> Optional[list[float]]:
    """Signed feature-hashing bag-of-words embedding (384-d, L2-normalised).

    Deterministic stand-in for MiniLM; the model id is 'hash384-v1'.
    """
    toks = tokenize(text)
    if not toks:
        return None
    vec = [0.0] * EMBED_DIM
    for t in toks:
        h = fnv1a64(t)
        idx = (h & 0xFFFFFFFF) % EMBED_DIM
        sign = -1.0 if (h >> 40) & 1 else 1.0
        vec[idx] += sign
    norm = math.sqrt(sum(v * v for v in vec))
    if norm == 0:
        return None
    return [v / norm for v in vec]


def cosine(a: Sequence[float], b: Sequence[float]) -> float:
    dot = sum(x * y for x, y in zip(a, b))
    na = math.sqrt(sum(x * x for x in a))
    nb = math.sqrt(sum(y * y for y in b))
    if na == 0 or nb == 0:
        return 0.0
    return dot / (na * nb)


def mean_embedding(vectors: Sequence[Sequence[float]]) -> Optional[list[float]]:
    if not vectors:
        return None
    n = len(vectors[0])
    acc = [0.0] * n
    for v in vectors:
        for i in range(n):
            acc[i] += v[i]
    norm = math.sqrt(sum(x * x for x in acc))
    if norm == 0:
        return None
    return [x / norm for x in acc]


def haversine_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    r = 6371000.0
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp = p2 - p1
    dl = math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * r * math.asin(min(1.0, math.sqrt(a)))


def interval_gap(a_start: float, a_end: float, b_start: float, b_end: float) -> float:
    """Seconds between two intervals (0 when they overlap)."""
    return max(0.0, max(a_start - b_end, b_start - a_end))


def overlap_seconds(a_start: float, a_end: float, b_start: float, b_end: float) -> float:
    return max(0.0, min(a_end, b_end) - max(a_start, b_start))


def clamp(v: float, lo: float, hi: float) -> float:
    return lo if v < lo else hi if v > hi else v


def fmt_hhmm(epoch_s: int, tz_offset_min: int = 0) -> str:
    s = (epoch_s + tz_offset_min * 60) % 86400
    return f"{s // 3600:02d}:{(s % 3600) // 60:02d}"


def rhu(x: float, digits: int) -> float:
    """Round half up (matches the Dart engine; Python's round() is half-even)."""
    f = 10.0 ** digits
    return math.floor(x * f + 0.5) / f
