"""Event clustering (guide section 8): stay points, anchors, calendar shells, affinity."""
from __future__ import annotations

import math
from dataclasses import dataclass
from typing import Optional

from .constants import (
    AFFINITY_THRESHOLD,
    GEO_BASE_M,
    GEO_TRUST,
    MERGE_GAP_S,
    MERGE_SIM,
    MIN_APP_SESSION_S,
    MIN_AUDIO_S,
    PARENT_SLACK_S,
    SHELL_MATCH_OVERLAP,
    STAY_MIN_S,
    STAY_RADIUS_M,
    TAU_S,
    W_APP,
    W_ENTITY,
    W_GEO,
    W_MODEL,
    W_TIME,
)
from .models import Ev, Link, Sig
from .util import (
    cosine,
    haversine_m,
    interval_gap,
    mean_embedding,
    overlap_seconds,
    rhu,
    stable_id,
    tokenize,
)

ANCHOR_KINDS = ("app_session", "voice_note", "transcript", "share")
_KIND_KEYWORDS: list[tuple[str, tuple[str, ...]]] = [
    ("presentation", ("presentation", "keynote", "talk", "demo", "pitch", "viva")),
    ("meeting", ("meeting", "sync", "standup", "call", "interview")),
    ("class", ("class", "lecture", "lab", "tutorial", "seminar")),
    ("meal", ("lunch", "dinner", "breakfast", "coffee")),
    ("workout", ("gym", "workout", "run", "yoga", "training")),
]
_KIND_ORDER = {"visit": 0, "arrival": 1, "departure": 3}


@dataclass
class Visit:
    id: str
    t_start: int
    t_end: int
    lat: float
    lon: float
    loc_sigma_m: float
    sigma_t: float
    place_name: Optional[str]
    signal_ids: list[str]


def kind_from_title(title: str) -> Optional[str]:
    low = title.lower()
    words = set(tokenize(low))
    for kind, keys in _KIND_KEYWORDS:
        for k in keys:
            if k in words:
                return kind
    return None


def sig_tokens(s: Sig) -> set[str]:
    ents = s.payload.get("entities")
    extra = " ".join(str(e) for e in ents) if isinstance(ents, list) else ""
    return set(tokenize(f"{s.text} {extra}"))


def entity_overlap(a: set[str], b: set[str]) -> float:
    if not a or not b:
        return 0.0
    return len(a & b) / min(len(a), len(b))


# ---------------------------------------------------------------- stay points

def detect_visits(sigs: list[Sig]) -> list[Visit]:
    visits: list[Visit] = []
    for s in sigs:
        if s.source == "location" and s.kind == "stay_point" and s.has_geo:
            visits.append(
                Visit(
                    id=stable_id("e", "visit", s.id),
                    t_start=s.t_start,
                    t_end=max(s.t_end, s.t_start),
                    lat=s.lat or 0.0,
                    lon=s.lon or 0.0,
                    loc_sigma_m=s.loc_sigma_m if s.loc_sigma_m is not None else 25.0,
                    sigma_t=s.t_sigma_s,
                    place_name=_place_name(s),
                    signal_ids=[s.id],
                )
            )
    precomputed = list(visits)

    def covered(f: Sig) -> bool:
        for v in precomputed:
            if (
                v.t_start - 60 <= f.t_start <= v.t_end + 60
                and haversine_m(v.lat, v.lon, f.lat or 0.0, f.lon or 0.0) <= STAY_RADIUS_M + v.loc_sigma_m
            ):
                return True
        return False

    fixes = sorted(
        (s for s in sigs if s.source == "location" and s.kind == "gps_fix" and s.has_geo and not covered(s)),
        key=lambda s: (s.t_start, s.id),
    )
    i, n = 0, len(fixes)
    while i < n:
        j = i + 1
        while j < n and haversine_m(fixes[i].lat or 0.0, fixes[i].lon or 0.0, fixes[j].lat or 0.0, fixes[j].lon or 0.0) <= STAY_RADIUS_M:
            j += 1
        last = j - 1
        if last > i and fixes[last].t_end - fixes[i].t_start >= STAY_MIN_S:
            grp = fixes[i:j]
            lat = sum(f.lat or 0.0 for f in grp) / len(grp)
            lon = sum(f.lon or 0.0 for f in grp) / len(grp)
            sigs_m = [f.loc_sigma_m if f.loc_sigma_m is not None else 50.0 for f in grp]
            visits.append(
                Visit(
                    id=stable_id("e", "visit", *sorted(f.id for f in grp)),
                    t_start=grp[0].t_start,
                    t_end=grp[-1].t_end,
                    lat=lat,
                    lon=lon,
                    loc_sigma_m=max(10.0, sum(sigs_m) / len(sigs_m)),
                    sigma_t=max(f.t_sigma_s for f in grp),
                    place_name=next((_place_name(f) for f in grp if _place_name(f)), None),
                    signal_ids=[f.id for f in grp],
                )
            )
            i = j
        else:
            i += 1
    visits.sort(key=lambda v: (v.t_start, v.id))
    return visits


def _place_name(s: Sig) -> Optional[str]:
    v = s.payload.get("place_name")
    return v if isinstance(v, str) and v else None


# --------------------------------------------------------------------- events

def _is_anchor(s: Sig) -> bool:
    dur = s.t_end - s.t_start
    if s.kind == "app_session":
        return dur >= MIN_APP_SESSION_S
    if s.kind in ("voice_note", "transcript"):
        return dur >= MIN_AUDIO_S
    return s.kind == "share"


def _anchor_kind(s: Sig) -> str:
    if s.kind == "app_session":
        return "work_session"
    if s.kind == "share":
        return "share"
    return "speech"


def _anchor_label(s: Sig) -> str:
    if s.kind == "app_session":
        if s.payload.get("category") == "presentation":
            return "Opened presentation"
        app = s.payload.get("app")
        return f"Used {app}" if isinstance(app, str) and app else "Used an app"
    if s.kind == "share":
        doc = s.payload.get("doc")
        return f"Shared {doc}" if isinstance(doc, str) and doc else "Shared a document"
    return "Voice note"


def _generic_place(v: Visit) -> str:
    return f"Place near {v.lat:.3f}, {v.lon:.3f}"


def _parent_of(t0: int, t1: int, visits: list[Visit]) -> Optional[Visit]:
    best: Optional[Visit] = None
    best_key: Optional[tuple[float, int]] = None
    for v in visits:
        gap = interval_gap(t0, t1, v.t_start, v.t_end)
        if gap > PARENT_SLACK_S:
            continue
        key = (gap, -int(overlap_seconds(t0, t1, v.t_start, v.t_end)))
        if best_key is None or key < best_key:
            best, best_key = v, key
    return best


def affinity(s: Sig, e: Ev) -> float:
    gap = interval_gap(s.t_start, s.t_end, e.t_start, e.t_end)
    k_time = math.exp(-((gap / (TAU_S + s.t_sigma_s)) ** 2))
    k_geo = 1.0
    if s.has_geo and e.lat is not None and e.lon is not None:
        d = haversine_m(s.lat or 0.0, s.lon or 0.0, e.lat, e.lon)
        sig_m = s.loc_sigma_m if s.loc_sigma_m is not None else 50.0
        k_raw = math.exp(-((d / (GEO_BASE_M + sig_m)) ** 2))
        trust = GEO_TRUST.get((s.source, s.kind), 1.0)
        k_geo = 1.0 - trust * (1.0 - k_raw)
    sim = cosine(s.embedding, e.embedding) if s.embedding and e.embedding else 0.5
    overlap = entity_overlap(sig_tokens(s), e.tokens)
    app_name = s.payload.get("app")
    app = 1.0 if s.source == "usage" and isinstance(app_name, str) and app_name == e.primary_app else 0.0
    return W_TIME * k_time + W_GEO * k_geo + W_MODEL * sim + W_ENTITY * overlap + W_APP * app


def _recompute_embedding(e: Ev, by_id: dict[str, Sig]) -> None:
    vecs = []
    for link in e.links:
        if link.role in ("anchor", "context"):
            s = by_id.get(link.signal_id)
            if s is not None and s.embedding:
                vecs.append(s.embedding)
    e.embedding = mean_embedding(vecs)


def build_events(sigs: list[Sig], visits: list[Visit]) -> tuple[list[Ev], list[str]]:
    by_id = {s.id: s for s in sigs}
    events: list[Ev] = []

    # 1. Visits with their arrival / departure children.
    for v in visits:
        label_place = v.place_name
        visit_ev = Ev(
            id=v.id,
            label=f"At {label_place}" if label_place else _generic_place(v),
            kind="visit",
            t_start=v.t_start,
            t_end=v.t_end,
            place_name=label_place,
            lat=v.lat,
            lon=v.lon,
            anchor_ids=list(v.signal_ids),
        )
        visit_ev.links = [Link(sid, "anchor", 1.0) for sid in v.signal_ids]
        dep_support: Optional[Sig] = None
        for f in sorted(sigs, key=lambda x: (x.t_start, x.id)):
            if f.source == "location" and f.kind == "gps_fix" and f.has_geo and f.id not in v.signal_ids:
                if (
                    haversine_m(v.lat, v.lon, f.lat or 0.0, f.lon or 0.0) > STAY_RADIUS_M
                    and v.t_end - 600 <= f.t_start <= v.t_end + 1800
                ):
                    dep_support = f
                    break
        arr = Ev(
            id=stable_id("e", "arrive", v.id),
            label=f"Arrived at {label_place}" if label_place else "Arrived",
            kind="arrival",
            t_start=v.t_start,
            t_end=v.t_start,
            parent_id=v.id,
            place_name=label_place,
            lat=v.lat,
            lon=v.lon,
            anchor_ids=[v.signal_ids[0]],
            links=[Link(v.signal_ids[0], "anchor", 1.0)],
        )
        dep = Ev(
            id=stable_id("e", "depart", v.id),
            label=f"Left {label_place}" if label_place else "Left",
            kind="departure",
            t_start=v.t_end,
            t_end=v.t_end,
            parent_id=v.id,
            place_name=label_place,
            lat=v.lat,
            lon=v.lon,
            anchor_ids=[v.signal_ids[-1]],
            links=[Link(v.signal_ids[-1], "anchor", 1.0)],
        )
        if dep_support is not None:
            visit_ev.links.append(Link(dep_support.id, "support", 1.0))
            dep.links.append(Link(dep_support.id, "support", 1.0))
        for ev in (visit_ev, arr, dep):
            _recompute_embedding(ev, by_id)
            events.append(ev)

    # 2. Activity events from anchors.
    anchor_sigs = sorted((s for s in sigs if _is_anchor(s)), key=lambda s: (s.t_start, s.id))
    acts: list[Ev] = []
    for s in anchor_sigs:
        parent = _parent_of(s.t_start, max(s.t_end, s.t_start), visits)
        e = Ev(
            id=stable_id("e", "act", s.id),
            label=_anchor_label(s),
            kind=_anchor_kind(s),
            t_start=s.t_start,
            t_end=max(s.t_end, s.t_start),
            parent_id=parent.id if parent else None,
            place_name=parent.place_name if parent else None,
            lat=parent.lat if parent else None,
            lon=parent.lon if parent else None,
            primary_app=s.payload.get("app") if isinstance(s.payload.get("app"), str) else None,
            anchor_ids=[s.id],
            links=[Link(s.id, "anchor", 1.0)],
        )
        e.tokens = set(sig_tokens(s))
        e.embedding = s.embedding
        acts.append(e)

    # merge adjacent events (same parent, short gap, similar embeddings)
    merged: list[Ev] = []
    for e in acts:
        if merged:
            p = merged[-1]
            gap = e.t_start - p.t_end
            if (
                gap < MERGE_GAP_S
                and p.parent_id == e.parent_id
                and p.embedding
                and e.embedding
                and cosine(p.embedding, e.embedding) >= MERGE_SIM
            ):
                p.t_end = max(p.t_end, e.t_end)
                p.anchor_ids += e.anchor_ids
                p.links += e.links
                p.tokens |= e.tokens
                p.id = stable_id("e", "act", *sorted(p.anchor_ids))
                _recompute_embedding(p, by_id)
                continue
        merged.append(e)
    acts = merged
    events.extend(acts)

    # 3. Calendar shells: merge into an overlapping anchor event or keep as planned.
    cals = sorted((s for s in sigs if s.source == "calendar" and s.kind == "event_intent"), key=lambda s: (s.t_start, s.id))
    planned: list[Ev] = []
    for c in cals:
        title = c.payload.get("title") if isinstance(c.payload.get("title"), str) else None
        dur = max(c.t_end - c.t_start, 1)
        best: Optional[Ev] = None
        best_frac = 0.0
        for e in acts:
            if e.calendar_signal_id is not None:
                continue
            frac = overlap_seconds(c.t_start, c.t_end, e.t_start, e.t_end) / dur
            if frac > best_frac:
                best, best_frac = e, frac
        kind = kind_from_title(title) if title else None
        if best is not None and best_frac >= SHELL_MATCH_OVERLAP:
            best.links.append(Link(c.id, "context", rhu(best_frac, 3)))
            best.calendar_signal_id = c.id
            if title:
                best.label = title
            if kind:
                best.kind = kind
            best.tokens |= sig_tokens(c)
            _recompute_embedding(best, by_id)
        else:
            shell = Ev(
                id=stable_id("e", "plan", c.id),
                label=title or "Planned event",
                kind=kind or "planned",
                t_start=c.t_start,
                t_end=max(c.t_end, c.t_start),
                status="planned",
                is_planned=True,
                place_name=c.payload.get("location") if isinstance(c.payload.get("location"), str) else None,
                lat=c.lat,
                lon=c.lon,
                anchor_ids=[c.id],
                calendar_signal_id=c.id,
                links=[Link(c.id, "anchor", 1.0)],
            )
            shell.tokens = sig_tokens(c)
            shell.embedding = c.embedding
            planned.append(shell)
    events.extend(planned)

    # 4. Link remaining signals.
    anchored = {sid for e in events for sid in e.anchor_ids}
    candidates = acts + planned
    linkable = [
        s
        for s in sigs
        if s.source not in ("location", "user", "calendar") and s.id not in anchored
    ]
    linkable.sort(key=lambda s: (s.t_start, s.id))
    ev_by_id = {e.id: e for e in events}
    linked_to: dict[str, str] = {}
    unclustered: list[str] = []

    def attach(s: Sig, e: Ev, role: str, weight: float) -> None:
        e.links.append(Link(s.id, role, rhu(weight, 3)))
        linked_to[s.id] = e.id

    deferred: list[Sig] = []
    for s in linkable:
        direct = s.payload.get("event_id")
        if s.source == "journal" and isinstance(direct, str) and direct in ev_by_id:
            attach(s, ev_by_id[direct], "support", 1.0)
            continue
        if isinstance(s.payload.get("refers_to"), str):
            deferred.append(s)
            continue
        _assign(s, candidates, attach, unclustered)
    for s in deferred:
        ref = s.payload.get("refers_to")
        target_id = linked_to.get(ref) if isinstance(ref, str) else None
        if target_id and target_id in ev_by_id:
            attach(s, ev_by_id[target_id], "weak", 0.3)
        else:
            _assign(s, candidates, attach, unclustered)

    for e in planned:
        if any(l.signal_id != e.calendar_signal_id for l in e.links):
            e.is_planned = False
            e.status = "observed"
    for e in candidates:
        _recompute_embedding(e, by_id)

    # 5. Parent assignment for planned shells that gained evidence, then order.
    for e in planned:
        if e.parent_id is None and not e.is_planned:
            p = _parent_of(e.t_start, e.t_end, visits)
            if p is not None:
                e.parent_id = p.id
    events.sort(key=lambda e: (e.t_start, _KIND_ORDER.get(e.kind, 2), e.id))
    return events, unclustered


def _assign(s: Sig, candidates: list[Ev], attach, unclustered: list[str]) -> None:
    best: Optional[Ev] = None
    best_a = -1.0
    for e in sorted(candidates, key=lambda x: (x.t_start, x.id)):
        a = affinity(s, e)
        if a > best_a + 1e-12:
            best, best_a = e, a
    if best is not None and best_a >= AFFINITY_THRESHOLD:
        attach(s, best, "support" if best_a >= 0.6 else "context", best_a)
    else:
        unclustered.append(s.id)
