"""Pipeline orchestration: normalize -> align -> cluster -> contradict -> score -> infer -> publish.

The result is a pure function of the input signals. User feedback is itself a set of
immutable signals (source "user"), so corrections never edit history and survive re-runs
because every event / inference / contradiction id is deterministic.
"""
from __future__ import annotations

from .align import align_all
from .cluster import build_events, detect_visits
from .confidence import event_confidence
from .contradict import detect_contradictions
from .infer import infer_missing
from .models import Link, PipelineResult, Sig
from .util import rhu

FEEDBACK_KINDS = (
    "confirm_event",
    "reject_event",
    "edit_label",
    "resolve_contradiction",
    "confirm_inference",
    "reject_inference",
)
CONFIRMED_INFERENCE_CONFIDENCE = 0.90


def run_pipeline(raw: list[Sig], tz_offset_min: int = 0) -> PipelineResult:
    feedback = sorted(
        (s for s in raw if s.source == "user" and s.kind in FEEDBACK_KINDS),
        key=lambda s: (s.t_start, s.id),
    )
    data = [s for s in raw if s.source != "user"]
    aligned = align_all(data)
    visits = detect_visits(aligned)
    events, unclustered = build_events(aligned, visits)
    contras = detect_contradictions(aligned, events, visits, tz_offset_min)

    by_id: dict[str, Sig] = {s.id: s for s in aligned}
    by_id.update({s.id: s for s in feedback})
    ev_by_id = {e.id: e for e in events}
    con_by_id = {c.id: c for c in contras}

    confirmed: set[str] = set()
    rejected: set[str] = set()
    last_action: dict[str, str] = {}
    inf_feedback: dict[str, str] = {}

    for fb in feedback:
        p = fb.payload
        if fb.kind == "confirm_event":
            ev = ev_by_id.get(str(p.get("event_id")))
            if ev is not None:
                ev.links.append(Link(fb.id, "support", 1.0))
                confirmed.add(ev.id)
                rejected.discard(ev.id)
                last_action[ev.id] = "confirmed"
        elif fb.kind == "reject_event":
            ev = ev_by_id.get(str(p.get("event_id")))
            if ev is not None:
                rejected.add(ev.id)
                confirmed.discard(ev.id)
                last_action[ev.id] = "dismissed"
        elif fb.kind == "edit_label":
            ev = ev_by_id.get(str(p.get("event_id")))
            label = p.get("label")
            if ev is not None and isinstance(label, str) and label.strip():
                ev.label = label.strip()
                last_action.setdefault(ev.id, "edited")
        elif fb.kind == "resolve_contradiction":
            c = con_by_id.get(str(p.get("contradiction_id")))
            chosen = p.get("chosen")
            if c is not None and chosen in ("a", "b"):
                c.resolution, c.resolved_by = "user_resolved", "user"
                c.note = f"chosen={chosen}"
                ev = ev_by_id.get(c.event_id)
                if ev is not None:
                    ev.links.append(Link(fb.id, "support", 1.0))
                    last_action[ev.id] = "confirmed"
        elif fb.kind in ("confirm_inference", "reject_inference"):
            inf_feedback[str(p.get("inference_id"))] = fb.kind

    for e in events:
        e.confidence = rhu(event_confidence(e, by_id, contras), 4)
        if e.id in rejected:
            e.status = "user_rejected"
        elif e.is_planned and e.id not in confirmed:
            e.status = "planned"
        elif any(c.event_id == e.id and c.is_open for c in contras):
            e.status = "contested"
        elif e.id in confirmed:
            e.status = "user_confirmed"
            e.is_planned = False
        else:
            e.status = "observed"
        e.user_state = last_action.get(e.id)

    infs = infer_missing(aligned, events, visits, tz_offset_min)
    for i in infs:
        action = inf_feedback.get(i.id)
        if action == "confirm_inference":
            i.status = "user_confirmed"
            i.confidence = max(i.confidence, CONFIRMED_INFERENCE_CONFIDENCE)
        elif action == "reject_inference":
            i.status = "user_rejected"

    return PipelineResult(
        signals=aligned, events=events, inferences=infs, contradictions=contras, unclustered=unclustered
    )
