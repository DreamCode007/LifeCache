"""Contradiction detection and the four-step resolution policy (guide section 12)."""
from __future__ import annotations

import math
from typing import Optional

from .cluster import Visit
from .confidence import geo_claim_confidence, time_claim_confidence
from .constants import DEFAULT_PHOTO_LOC_SIGMA_M, SPATIAL_MARGIN_M
from .models import Contra, Ev, Sig
from .util import clamp, fmt_hhmm, haversine_m, rhu, stable_id

_SOURCE_NAMES = {
    "calendar": "Calendar",
    "audio": "Audio",
    "usage": "App usage",
    "photo": "Photo",
    "message": "Message",
    "document": "Document",
    "location": "Location trace",
    "screenshot": "Screenshot",
}


def source_name(s: Sig) -> str:
    if s.source == "photo" and s.kind == "mtime":
        return "File modified time"
    if s.source == "photo" and s.kind == "exif":
        return "Photo EXIF"
    return _SOURCE_NAMES.get(s.source, s.source.title())


def _trace_at(t: int, visits: list[Visit], sigs: list[Sig]) -> Optional[tuple[float, float, float, str, str]]:
    """Where did the location trace put the user at time t? -> (lat, lon, sigma_m, signal_id, place)."""
    for v in visits:
        if v.t_start - v.sigma_t <= t <= v.t_end + v.sigma_t:
            return v.lat, v.lon, v.loc_sigma_m, v.signal_ids[0], v.place_name or ""
    best: Optional[Sig] = None
    for f in sigs:
        if f.source == "location" and f.kind == "gps_fix" and f.has_geo and abs(f.t_start - t) <= 600:
            if best is None or abs(f.t_start - t) < abs(best.t_start - t):
                best = f
    if best is not None:
        return best.lat or 0.0, best.lon or 0.0, best.loc_sigma_m if best.loc_sigma_m is not None else 50.0, best.id, ""
    return None


def _claim(label: str, s: Sig, confidence: float, value: object) -> dict:
    return {
        "label": label,
        "signal_id": s.id,
        "source": s.source,
        "confidence": rhu(confidence, 4),
        "value": value,
    }


def _resolve(c: Contra, hint: str) -> None:
    """Resolution policy: reliability ratio -> known failure modes -> keep both."""
    a, b = c.claim_a["confidence"], c.claim_b["confidence"]
    if a >= 2.0 * b:
        c.resolution, c.resolved_by = "prefer_a", "rule"
        c.note = f"Reliability-weighted: '{c.claim_a['label']}' is at least 2x more reliable, so it wins. The other claim is kept as rejected."
    elif b >= 2.0 * a:
        c.resolution, c.resolved_by = "prefer_b", "rule"
        c.note = f"Reliability-weighted: '{c.claim_b['label']}' is at least 2x more reliable, so it wins. The other claim is kept as rejected."
    else:
        c.resolution, c.resolved_by = "kept_both", None
        c.note = hint or "Neither claim is reliable enough to win, so both are kept."


def detect_contradictions(
    sigs: list[Sig],
    events: list[Ev],
    visits: list[Visit],
    tz_offset_min: int,
) -> list[Contra]:
    by_id = {s.id: s for s in sigs}
    out: list[Contra] = []

    def hhmm(t: int) -> str:
        return fmt_hhmm(t, tz_offset_min)

    # 1. Temporal: calendar plan vs observed anchor start.
    for e in events:
        if not e.calendar_signal_id or e.is_planned or e.kind in ("visit", "arrival", "departure"):
            continue
        cal = by_id.get(e.calendar_signal_id)
        anchors = sorted((by_id[i] for i in e.anchor_ids if i in by_id), key=lambda s: (s.t_start, s.id))
        if cal is None or not anchors:
            continue
        first = anchors[0]
        diff = abs(cal.t_start - first.t_start)
        combined = math.sqrt(cal.t_sigma_s ** 2 + first.t_sigma_s ** 2)
        if diff > combined:
            c = Contra(
                id=stable_id("c", "temporal", cal.id, first.id),
                event_id=e.id,
                type="temporal",
                claim_a=_claim(f"Calendar: starts {hhmm(cal.t_start)}", cal, time_claim_confidence(cal), cal.t_start),
                claim_b=_claim(f"{source_name(first)}: starts {hhmm(first.t_start)}", first, time_claim_confidence(first), first.t_start),
                severity=rhu(clamp(diff / (diff + 900.0), 0.0, 1.0), 4),
            )
            _resolve(c, "Calendar times are intent, not fact: the observed start can legitimately differ from the plan.")
            out.append(c)

    # 2. Temporal: two timestamps of the same real-world item (payload.refers_to).
    ev_of: dict[str, str] = {}
    for e in events:
        for l in e.links:
            ev_of.setdefault(l.signal_id, e.id)
    for s in sorted(sigs, key=lambda x: x.id):
        ref_id = s.payload.get("refers_to")
        ref = by_id.get(ref_id) if isinstance(ref_id, str) else None
        if ref is None:
            continue
        reference, other = (ref, s) if ref.t_sigma_s <= s.t_sigma_s else (s, ref)
        diff = abs(other.t_start - reference.t_start)
        if diff > 2.0 * reference.t_sigma_s + 60.0:
            event_id = ev_of.get(reference.id) or ev_of.get(other.id)
            if event_id is None:
                continue
            c = Contra(
                id=stable_id("c", "temporal", reference.id, other.id),
                event_id=event_id,
                type="temporal",
                claim_a=_claim(f"{source_name(reference)}: {hhmm(reference.t_start)}", reference, time_claim_confidence(reference), reference.t_start),
                claim_b=_claim(f"{source_name(other)}: {hhmm(other.t_start)}", other, time_claim_confidence(other), other.t_start),
                severity=rhu(clamp(diff / (diff + 1800.0), 0.0, 1.0) * 0.5, 4),
            )
            _resolve(c, "File modification times change on export, so the capture timestamp is preferred.")
            out.append(c)

    # 3. Spatial: a signal's own GPS vs where the location trace says the user was.
    cal_by_event = {e.id: by_id.get(e.calendar_signal_id) for e in events if e.calendar_signal_id}
    for e in events:
        if e.kind in ("visit", "arrival", "departure") or e.is_planned:
            continue
        for l in e.links:
            s = by_id.get(l.signal_id)
            if s is None or s.source in ("location", "calendar", "user") or not s.has_geo:
                continue
            tr = _trace_at(s.t_start, visits, sigs)
            if tr is None:
                continue
            lat, lon, tr_sigma, tr_id, place = tr
            d = haversine_m(s.lat or 0.0, s.lon or 0.0, lat, lon)
            sig_m = s.loc_sigma_m if s.loc_sigma_m is not None else DEFAULT_PHOTO_LOC_SIGMA_M
            if d <= sig_m + tr_sigma + SPATIAL_MARGIN_M:
                continue
            cal = cal_by_event.get(e.id)
            place_label = place or "recorded location"
            if cal is not None and cal.has_geo and haversine_m(cal.lat or 0.0, cal.lon or 0.0, lat, lon) <= 200:
                loc = cal.payload.get("location")
                if isinstance(loc, str) and loc:
                    place_label = loc
            hint_place = s.payload.get("place_hint")
            gps_label = hint_place if isinstance(hint_place, str) and hint_place else f"{d:.0f} m away"
            trace_sig = by_id.get(tr_id)
            if trace_sig is None:
                continue
            c = Contra(
                id=stable_id("c", "spatial", s.id, tr_id),
                event_id=e.id,
                type="spatial",
                claim_a=_claim(f"Location trace: {place_label}", trace_sig, geo_claim_confidence(trace_sig), [lat, lon]),
                claim_b=_claim(f"{source_name(s)} GPS: {gps_label}", s, geo_claim_confidence(s), [s.lat, s.lon]),
                severity=rhu(clamp(0.7 * d / (d + 400.0), 0.0, 1.0), 4),
            )
            _resolve(c, "EXIF GPS can be a stale last-known fix, so the photo may have been taken elsewhere than its GPS says.")
            out.append(c)

    # 4. Existence: planned event, but the location trace puts the user elsewhere.
    for e in events:
        if not e.is_planned or e.lat is None or e.lon is None:
            continue
        cal = by_id.get(e.calendar_signal_id or "")
        if cal is None:
            continue
        mid = (e.t_start + e.t_end) // 2
        tr = _trace_at(mid, visits, sigs)
        if tr is None:
            continue
        lat, lon, tr_sigma, tr_id, place = tr
        d = haversine_m(e.lat, e.lon, lat, lon)
        sig_m = cal.loc_sigma_m if cal.loc_sigma_m is not None else 100.0
        if d <= sig_m + tr_sigma + 200.0:
            continue
        trace_sig = by_id.get(tr_id)
        if trace_sig is None:
            continue
        c = Contra(
            id=stable_id("c", "existence", cal.id, tr_id),
            event_id=e.id,
            type="existence",
            claim_a=_claim(f"Calendar: {e.label} planned", cal, time_claim_confidence(cal), cal.t_start),
            claim_b=_claim(f"Location trace: {d:.0f} m from the venue", trace_sig, geo_claim_confidence(trace_sig), [lat, lon]),
            severity=0.5,
        )
        _resolve(c, "A calendar entry is a plan; the location trace suggests you were elsewhere.")
        out.append(c)

    # 5. Attribution: same document handled under different accounts.
    docs: dict[str, list[Sig]] = {}
    for s in sigs:
        d = s.payload.get("doc")
        if isinstance(d, str) and isinstance(s.payload.get("account"), str):
            docs.setdefault(d, []).append(s)
    for doc, group in sorted(docs.items()):
        accounts = sorted({str(g.payload["account"]) for g in group})
        if len(accounts) < 2:
            continue
        group.sort(key=lambda g: (g.t_start, g.id))
        a, b = group[0], next(g for g in group if g.payload["account"] != group[0].payload["account"])
        event_id = ev_of.get(a.id) or ev_of.get(b.id)
        if event_id is None:
            continue
        c = Contra(
            id=stable_id("c", "attribution", a.id, b.id),
            event_id=event_id,
            type="attribution",
            claim_a=_claim(f"{source_name(a)}: {a.payload['account']}", a, time_claim_confidence(a), a.payload["account"]),
            claim_b=_claim(f"{source_name(b)}: {b.payload['account']}", b, time_claim_confidence(b), b.payload["account"]),
            severity=0.3,
        )
        _resolve(c, f"'{doc}' was handled under two different accounts.")
        out.append(c)

    # 6. Sequence: sent from the venue after the trace says the user left.
    for v in visits:
        for s in sorted(sigs, key=lambda x: (x.t_start, x.id)):
            if s.source not in ("message", "photo") or s.kind == "mtime" or not s.has_geo:
                continue
            if not (v.t_end + max(s.t_sigma_s, 300.0) < s.t_start <= v.t_end + 7200):
                continue
            if haversine_m(v.lat, v.lon, s.lat or 0.0, s.lon or 0.0) > 100.0 + (s.loc_sigma_m or 0.0):
                continue
            event_id = ev_of.get(s.id)
            trace_sig = by_id.get(v.signal_ids[-1])
            if event_id is None or trace_sig is None:
                continue
            c = Contra(
                id=stable_id("c", "sequence", s.id, v.id),
                event_id=event_id,
                type="sequence",
                claim_a=_claim(f"Location trace: left at {hhmm(v.t_end)}", trace_sig, time_claim_confidence(trace_sig), v.t_end),
                claim_b=_claim(f"{source_name(s)}: sent from the venue at {hhmm(s.t_start)}", s, time_claim_confidence(s), s.t_start),
                severity=0.4,
            )
            _resolve(c, "The signal places you at the venue after the trace says you left.")
            out.append(c)

    out.sort(key=lambda c: (c.event_id, c.type, c.id))
    return out
