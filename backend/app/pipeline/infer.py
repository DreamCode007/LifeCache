"""Rule-based missing-event inference (guide section 11). The LLM never creates facts."""
from __future__ import annotations

import math
from typing import Optional

from .cluster import Visit
from .confidence import inference_confidence, signal_confidence
from .constants import (
    GAP_INFER_MIN_S,
    IDLE_MIN_S,
    INFERENCE_CAP,
    MAX_TRANSIT_M,
    MIN_TRANSIT_M,
    PLANNED_CAP,
    RULE_PRIORS,
    SETUP_MAX_S,
    SETUP_MIN_S,
    WALK_SPEED_MPS,
)
from .models import Ev, Inf, Sig
from .util import fmt_hhmm, haversine_m, rhu, stable_id

_STRUCTURAL = ("visit", "arrival", "departure")


def _make(
    rule: str,
    kind: str,
    event: Ev,
    statement: str,
    premise_sigs: list[str],
    premise_events: list[str],
    by_id: dict[str, Sig],
    t0: int,
    t1: int,
    cap: float = INFERENCE_CAP,
) -> Optional[Inf]:
    # Hard constraint: an inference must cite at least one premise and a rule id.
    if not premise_sigs and not premise_events:
        return None
    confs = [signal_confidence(by_id[i]) for i in premise_sigs if i in by_id]
    conf = inference_confidence(RULE_PRIORS[rule], confs, cap)
    return Inf(
        id=stable_id("i", rule, event.id, *sorted(premise_sigs), *sorted(premise_events)),
        event_id=event.id,
        kind=kind,
        statement=statement,
        rule_id=rule,
        premise_signal_ids=list(premise_sigs),
        premise_event_ids=list(premise_events),
        confidence=rhu(conf, 4),
        status="inferred",
        t_start=t0,
        t_end=t1,
    )


def infer_missing(
    sigs: list[Sig],
    events: list[Ev],
    visits: list[Visit],
    tz_offset_min: int,
) -> list[Inf]:
    by_id = {s.id: s for s in sigs}
    out: list[Inf] = []
    ev_by_id = {e.id: e for e in events}

    # A. Gap fillers between consecutive observed events of a visit.
    for v in visits:
        seq = [
            e
            for e in events
            if e.parent_id == v.id and not e.is_planned and e.status != "user_rejected"
        ]
        seq.sort(key=lambda e: (e.t_start, e.id))
        for idx in range(len(seq) - 1):
            a, b = seq[idx], seq[idx + 1]
            g0, g1 = a.t_end, b.t_start
            gap = g1 - g0
            if gap < GAP_INFER_MIN_S:
                continue
            made: Optional[Inf] = None
            # R-TRANSIT: calendar knows where the user is expected next, and it is a walkable move away.
            hint: Optional[Sig] = None
            for later in seq[idx + 1 :]:
                cal = by_id.get(later.calendar_signal_id or "")
                if cal is not None and cal.has_geo:
                    hint = cal
                    break
            if hint is not None:
                d = haversine_m(v.lat, v.lon, hint.lat or 0.0, hint.lon or 0.0)
                if MIN_TRANSIT_M <= d <= MAX_TRANSIT_M and d / WALK_SPEED_MPS <= gap:
                    loc = hint.payload.get("location")
                    name = loc if isinstance(loc, str) and loc else "the next place"
                    start_sig = a.anchor_ids[0] if a.anchor_ids else v.signal_ids[0]
                    made = _make(
                        "R-TRANSIT", "gap_fill", b, f"Likely walked to {name}",
                        [start_sig, hint.id], [a.id, b.id], by_id, g0, g1,
                    )
            # R-SETUP: arrival, then an app or document opens 15-45 minutes later at the same place.
            if made is None and a.kind == "arrival" and b.kind in ("work_session", "share") and SETUP_MIN_S <= gap <= SETUP_MAX_S:
                start_sig = a.anchor_ids[0] if a.anchor_ids else v.signal_ids[0]
                made = _make(
                    "R-SETUP", "gap_fill", b, f"Likely set up and prepared before '{b.label}'",
                    [start_sig, b.anchor_ids[0]], [a.id, b.id], by_id, g0, g1,
                )
            # R-IDLE: long stretch with no signals while stationary. Labelled unknown, never guessed.
            if made is None and gap >= IDLE_MIN_S:
                made = _make(
                    "R-IDLE", "gap_fill", b,
                    f"Stationary at {v.place_name or 'this place'}, activity unknown",
                    [v.signal_ids[0]], [a.id, b.id], by_id, g0, g1,
                )
            if made is not None:
                out.append(made)

    # B. Expected-but-absent: a calendar entry with no corroborating evidence.
    for e in events:
        if not e.is_planned or not e.calendar_signal_id:
            continue
        inf = _make(
            "R-PLANNED", "unattended_intent", e,
            f"Planned: {e.label}, but there is no evidence it happened",
            [e.calendar_signal_id], [], by_id, e.t_start, e.t_end, cap=PLANNED_CAP,
        )
        if inf is not None:
            out.append(inf)

    # C. Causal sequence: a document shared after a calendar event that has no observed end.
    for share in (e for e in events if e.kind == "share"):
        for e in events:
            if e.kind in _STRUCTURAL or e.is_planned or not e.calendar_signal_id or e.id == share.id:
                continue
            anchors = [by_id[i] for i in e.anchor_ids if i in by_id]
            only_apps = bool(anchors) and all(a.kind == "app_session" for a in anchors)
            if only_apps and 0 <= share.t_start - e.t_end <= 3600:
                inf = _make(
                    "R-SEQUENCE", "causal_sequence", e,
                    f"'{e.label}' likely concluded before {fmt_hhmm(share.t_start, tz_offset_min)}",
                    [e.anchor_ids[0], share.anchor_ids[0]], [e.id, share.id], by_id, e.t_end, share.t_start,
                )
                if inf is not None:
                    out.append(inf)
                break

    # Inferences may never chain: premises are signals/events only (guaranteed above).
    unique: dict[str, Inf] = {i.id: i for i in out}
    res = sorted(unique.values(), key=lambda i: (i.t_start, i.id))
    assert all(ev_by_id.get(i.event_id) is not None for i in res)
    return res
