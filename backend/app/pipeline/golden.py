"""The golden scenario: Thursday 19 Nov 2026, final project presentation (guide section 19).

Signal ids follow the Phase 4 table. Ground-truth labels live next to the data so the
evaluation harness grades the pipeline against something it did not produce.
"""
from __future__ import annotations

import calendar
from typing import Any

from .models import Sig
from .util import embed_text

GOLDEN_DATE = (2026, 11, 19)
GOLDEN_TZ_OFFSET_MIN = 330  # IST; only used to place wall-clock times on the UTC axis
CAMPUS = (37.7749, -122.4194)
LIBRARY = (37.7780, -122.4150)


def _day0(tz_offset_min: int) -> int:
    y, m, d = GOLDEN_DATE
    return calendar.timegm((y, m, d, 0, 0, 0)) - tz_offset_min * 60


def _sig(
    sid: str,
    source: str,
    kind: str,
    t0: int,
    t1: int,
    sigma: float,
    text: str = "",
    payload: dict[str, Any] | None = None,
    lat: float | None = None,
    lon: float | None = None,
    loc_sigma: float | None = None,
) -> Sig:
    payload = dict(payload or {})
    ents = payload.get("entities")
    extra = " ".join(str(e) for e in ents) if isinstance(ents, list) else ""
    return Sig(
        id=sid, source=source, kind=kind, t_start=t0, t_end=t1, t_sigma_s=sigma,
        lat=lat, lon=lon, loc_sigma_m=loc_sigma, text=text, payload=payload,
        embedding=embed_text(f"{text} {extra}"),
    )


def golden_day(tz_offset_min: int = GOLDEN_TZ_OFFSET_MIN) -> list[Sig]:
    d0 = _day0(tz_offset_min)

    def t(h: int, m: int, s: int = 0) -> int:
        return d0 + h * 3600 + m * 60 + s

    return [
        _sig("s_cal_1", "calendar", "event_intent", t(10, 0), t(11, 0), 60.0,
             "Final Presentation Room 204",
             {"title": "Final Presentation", "location": "Room 204", "noticed_at": t(8, 55)},
             37.7752, -122.4189, 20.0),
        _sig("s_gps_1", "location", "stay_point", t(9, 12), t(11, 15), 15.0, "",
             {"place_name": "Campus", "n_fixes": 24}, CAMPUS[0], CAMPUS[1], 12.0),
        _sig("s_app_1", "usage", "app_session", t(9, 40), t(10, 5), 5.0,
             "Google Slides final_slides",
             {"app": "Google Slides", "category": "presentation"}),
        _sig("s_msg_1", "message", "chat", t(9, 58), t(9, 58), 5.0,
             "I am outside Room 204", {"thread": "Project group", "direction": "sent"}),
        _sig("s_aud_1", "audio", "transcript", t(10, 7), t(10, 41), 20.0,
             "Good morning everyone, today I will present our final project.",
             {"speech_rate_wpm": 128, "fillers_per_min": 3.0}),
        _sig("s_pho_1", "photo", "exif", t(10, 21), t(10, 21), 60.0,
             "projector audience slides presentation",
             {"camera": "Pixel", "file": "IMG_1021.jpg", "face_count": 12, "place_hint": "Library",
              "entities": ["projector", "audience", "slides", "presentation"]},
             LIBRARY[0], LIBRARY[1], 50.0),
        _sig("s_doc_1", "document", "share", t(10, 45), t(10, 45), 10.0,
             "final_slides.pdf shared to group",
             {"doc": "final_slides.pdf", "account": "student@college.edu", "target": "Project group"}),
        _sig("s_fil_1", "photo", "mtime", t(11, 2), t(11, 2), 3600.0,
             "IMG_1021.jpg modified", {"refers_to": "s_pho_1"}),
        _sig("s_gps_2", "location", "gps_fix", t(11, 15), t(11, 15), 20.0, "",
             {}, 37.7761, -122.4170, 15.0),
    ]


def golden_labels(tz_offset_min: int = GOLDEN_TZ_OFFSET_MIN) -> dict[str, Any]:
    d0 = _day0(tz_offset_min)

    def t(h: int, m: int) -> int:
        return d0 + h * 3600 + m * 60

    return {
        "scenario": "Thursday 19 Nov 2026 Presentation",
        "tolerance_s": 300,
        "events": [
            {"kind": "visit", "start": t(9, 12), "end": t(11, 15)},
            {"kind": "arrival", "start": t(9, 12), "end": t(9, 12)},
            {"kind": "work_session", "start": t(9, 40), "end": t(10, 5)},
            {"kind": "presentation", "start": t(10, 7), "end": t(10, 41)},
            {"kind": "share", "start": t(10, 45), "end": t(10, 45)},
            {"kind": "departure", "start": t(11, 15), "end": t(11, 15)},
        ],
        "contradictions": {
            "required": [
                {"type": "temporal", "signals": ["s_cal_1", "s_aud_1"]},
                {"type": "spatial", "signals": ["s_pho_1"]},
            ],
            "optional": [{"type": "temporal", "signals": ["s_fil_1", "s_pho_1"]}],
        },
        "inferences": {
            "planted": [{"rule": "R-TRANSIT", "start": t(9, 12), "end": t(9, 40)}],
            "acceptable": [],
        },
        "question": "What happened during my presentation last Thursday?",
        "window": [t(9, 0), t(11, 30)],
    }
