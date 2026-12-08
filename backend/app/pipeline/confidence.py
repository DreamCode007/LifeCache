"""Explainable noisy-OR confidence model (guide section 9)."""
from __future__ import annotations

import math
from typing import Optional

from .constants import (
    BAND_LIKELY,
    BAND_STRONG,
    BAND_WEAK,
    CONTRADICTION_PENALTY,
    DIVERSITY_FIRST,
    DIVERSITY_REPEAT,
)
from .models import Contra, Ev, Sig

_RELIABILITY: dict[tuple[str, str], float] = {
    ("photo", "exif"): 0.90,
    ("photo", "mtime"): 0.50,
    ("screenshot", "ocr"): 0.60,
    ("audio", "transcript"): 0.70,
    ("audio", "voice_note"): 0.70,
    ("location", "stay_point"): 0.85,
    ("location", "gps_fix"): 0.85,
    ("calendar", "event_intent"): 0.55,
    ("usage", "app_session"): 0.90,
    ("document", "share"): 0.90,
    ("document", "modified"): 0.50,
}
_SOURCE_DEFAULT: dict[str, float] = {
    "message": 0.95,
    "health": 0.85,
    "journal": 0.95,
    "user": 0.95,
}


def source_reliability(source: str, kind: str) -> float:
    r = _RELIABILITY.get((source, kind))
    if r is not None:
        return r
    return _SOURCE_DEFAULT.get(source, 0.50)


def p_time(sigma_s: float) -> float:
    return 1.0 / (1.0 + sigma_s / 300.0)


def p_geo(loc_sigma_m: Optional[float]) -> float:
    return 1.0 if loc_sigma_m is None else 1.0 / (1.0 + loc_sigma_m / 100.0)


def signal_confidence(s: Sig) -> float:
    """c_i = r_source * p_time * p_geo."""
    return source_reliability(s.source, s.kind) * p_time(s.t_sigma_s) * p_geo(s.loc_sigma_m)


def time_claim_confidence(s: Sig) -> float:
    return source_reliability(s.source, s.kind) * p_time(s.t_sigma_s)


def geo_claim_confidence(s: Sig) -> float:
    return source_reliability(s.source, s.kind) * p_geo(s.loc_sigma_m)


def event_confidence(ev: Ev, by_id: dict[str, Sig], contradictions: list[Contra]) -> float:
    """C_final = noisy-OR with source diversity, then the contradiction penalty."""
    scored: list[tuple[float, str, str]] = []
    for link in ev.links:
        s = by_id.get(link.signal_id)
        if s is None:
            continue
        scored.append((signal_confidence(s), s.source, s.id))
    if not scored:
        return 0.0
    # strongest signal of each source counts fully; repeats are discounted
    scored.sort(key=lambda t: (-t[0], t[1], t[2]))
    seen: dict[str, int] = {}
    product = 1.0
    for c, source, _ in scored:
        n = seen.get(source, 0)
        d = DIVERSITY_FIRST if n == 0 else DIVERSITY_REPEAT
        seen[source] = n + 1
        product *= 1.0 - c * d
    c_event = 1.0 - product
    sev = max((c.severity for c in contradictions if c.event_id == ev.id and c.is_open), default=0.0)
    return max(0.0, min(1.0, c_event * (1.0 - CONTRADICTION_PENALTY * sev)))


def inference_confidence(prior: float, premise_confidences: list[float], cap: float) -> float:
    """conf = min(cap, prior * PRODUCT(premise_conf) ^ 0.5)."""
    prod = 1.0
    for c in premise_confidences:
        prod *= c
    return min(cap, prior * math.sqrt(prod))


def band(conf: float) -> str:
    if conf >= BAND_STRONG:
        return "strong"
    if conf >= BAND_LIKELY:
        return "likely"
    if conf >= BAND_WEAK:
        return "weak"
    return "hidden"
