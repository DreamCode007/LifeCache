"""Temporal alignment (guide section 7): clock-skew calibration and sigma propagation."""
from __future__ import annotations

import math
from dataclasses import replace
from statistics import median

from .confidence import source_reliability
from .constants import (
    CALIBRATION_AGREE_S,
    CALIBRATION_MIN_PAIRS,
    SIGMA_CAL_S,
    WIDEN_CAP_S,
)
from .models import Sig

_CAUSAL_RANK = {"app_session": 0, "voice_note": 1, "transcript": 1, "share": 5}


def _key(s: Sig) -> str:
    return f"{s.source}:{s.kind}"


def estimate_offsets(sigs: list[Sig]) -> dict[str, tuple[float, float]]:
    """Per (source:kind) -> (offset_s, sigma_cal_s).

    Pairs are signals that describe the *same real-world item* (payload.refers_to).
    The less precise side is the one being calibrated. The offset is applied only
    when >= 5 pairs agree within 2 minutes; otherwise uncertainty is widened instead.
    """
    by_id = {s.id: s for s in sigs}
    diffs: dict[str, list[float]] = {}
    for s in sigs:
        ref_id = s.payload.get("refers_to")
        ref = by_id.get(ref_id) if isinstance(ref_id, str) else None
        if ref is None:
            continue
        if ref.t_sigma_s <= s.t_sigma_s:
            target, reference = s, ref
        else:
            target, reference = ref, s
        diffs.setdefault(_key(target), []).append(float(target.t_start - reference.t_start))
    out: dict[str, tuple[float, float]] = {}
    for key, ds in diffs.items():
        med = median(ds)
        agree = all(abs(d - med) <= CALIBRATION_AGREE_S for d in ds)
        if len(ds) >= CALIBRATION_MIN_PAIRS and agree:
            out[key] = (med, SIGMA_CAL_S)
        else:
            out[key] = (0.0, min(WIDEN_CAP_S, abs(med) / 2.0))
    return out


def align_signal(s: Sig, offsets: dict[str, tuple[float, float]]) -> Sig:
    off, sigma_cal = offsets.get(_key(s), (0.0, 0.0))
    shift = int(math.floor(off + 0.5))
    sigma = math.sqrt(s.t_sigma_s ** 2 + sigma_cal ** 2) if sigma_cal > 0 else s.t_sigma_s
    return replace(s, t_start=s.t_start - shift, t_end=s.t_end - shift, t_sigma_s=sigma)


def align_all(sigs: list[Sig]) -> list[Sig]:
    """Align and order: by start, then source reliability, then causal hint, then id."""
    offsets = estimate_offsets(sigs)
    aligned = [align_signal(s, offsets) for s in sigs]
    aligned.sort(
        key=lambda s: (
            s.t_start,
            -source_reliability(s.source, s.kind),
            _CAUSAL_RANK.get(s.kind, 3),
            s.id,
        )
    )
    return aligned
