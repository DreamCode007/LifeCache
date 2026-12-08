"""Timeline assembly (guide section 13): nodes, 90 s merge, and the UI output contract."""
from __future__ import annotations

from typing import Any

from .confidence import signal_confidence
from .models import Contra, Ev, Inf, PipelineResult, Sig
from .util import fmt_hhmm, interval_gap

_UI_STATUS = {
    "planned": "planned",
    "contested": "contested",
    "user_confirmed": "self_reported",
    "observed": "observed",
    "inferred": "inferred",
}
MERGE_WINDOW_S = 90


def ui_status(status: str) -> str:
    return _UI_STATUS.get(status, "observed")


def _evidence_label(s: Sig) -> str | None:
    if s.source == "photo" and s.kind == "exif":
        return "Photo captured"
    if s.source == "screenshot":
        return "Screenshot captured"
    if s.source == "message":
        return "Message sent"
    return None


def assemble_window(result: PipelineResult, t0: int, t1: int, tz_offset_min: int = 0) -> dict[str, Any]:
    by_id = {s.id: s for s in result.signals}
    open_spatial = {
        c.claim_b["signal_id"] for c in result.contradictions if c.type == "spatial" and c.is_open
    }
    def conflict_for_event(event_id: str) -> str | None:
        open_c = sorted(
            (c for c in result.contradictions if c.event_id == event_id and c.is_open),
            key=lambda c: (-c.severity, c.id),
        )
        return f"{open_c[0].claim_a['label']} vs {open_c[0].claim_b['label']}" if open_c else None

    def conflict_for_signal(signal_id: str) -> str | None:
        hit = sorted(
            (
                c
                for c in result.contradictions
                if c.is_open and signal_id in (c.claim_a["signal_id"], c.claim_b["signal_id"])
            ),
            key=lambda c: (-c.severity, c.id),
        )
        return f"{hit[0].claim_a['label']} vs {hit[0].claim_b['label']}" if hit else None

    nodes: list[dict[str, Any]] = []
    shown: list[Ev] = [
        e
        for e in result.events
        if e.kind != "visit" and e.status != "user_rejected" and interval_gap(e.t_start, e.t_end, t0, t1) == 0
    ]
    for e in shown:
        nodes.append(
            {
                "id": e.id,
                "t_epoch": e.t_start,
                "t": fmt_hhmm(e.t_start, tz_offset_min),
                "label": e.label,
                "status": ui_status(e.status),
                "conf": e.confidence,
                "kind": "event",
                "evidence": [l.signal_id for l in e.links if l.role != "weak"],
                "conflict": conflict_for_event(e.id) if e.status == "contested" else None,
            }
        )
        for l in e.links:
            s = by_id.get(l.signal_id)
            label = _evidence_label(s) if s is not None else None
            if s is None or label is None or l.role == "weak" or s.id in e.anchor_ids:
                continue
            nodes.append(
                {
                    "id": s.id,
                    "t_epoch": s.t_start,
                    "t": fmt_hhmm(s.t_start, tz_offset_min),
                    "label": label,
                    "status": "contested" if s.id in open_spatial else "observed",
                    "conf": round(signal_confidence(s), 4),
                    "kind": "signal",
                    "evidence": [s.id],
                    "conflict": conflict_for_signal(s.id) if s.id in open_spatial else None,
                }
            )
    shown_ids = {e.id for e in shown}
    for i in result.inferences:
        if i.status == "user_rejected":
            continue
        mid = (i.t_start + i.t_end) // 2
        if i.event_id in shown_ids or t0 <= mid <= t1:
            nodes.append(
                {
                    "id": i.id,
                    "t_epoch": mid,
                    "t": fmt_hhmm(mid, tz_offset_min),
                    "label": i.statement,
                    "status": "self_reported" if i.status == "user_confirmed" else "inferred",
                    "conf": i.confidence,
                    "kind": "inference",
                    "rule": i.rule_id,
                    "premises": i.premise_signal_ids + i.premise_event_ids,
                    "evidence": list(i.premise_signal_ids),
                }
            )
    nodes.sort(key=lambda n: (n["t_epoch"], n["id"]))
    merged: list[dict[str, Any]] = []
    for n in nodes:
        dup = next(
            (m for m in merged if m["label"] == n["label"] and abs(m["t_epoch"] - n["t_epoch"]) < MERGE_WINDOW_S),
            None,
        )
        if dup is None:
            merged.append(n)
        else:
            dup["evidence"] = sorted(set(dup["evidence"]) | set(n["evidence"]))
    ids = {e.id for e in shown}
    contradictions = [
        {"type": c.type, "summary": f"{c.claim_a['label']} vs {c.claim_b['label']}", "id": c.id, "open": c.is_open}
        for c in result.contradictions
        if c.event_id in ids
    ]
    return {
        "window": [fmt_hhmm(t0, tz_offset_min), fmt_hhmm(t1, tz_offset_min)],
        "nodes": merged,
        "contradictions": contradictions,
    }
