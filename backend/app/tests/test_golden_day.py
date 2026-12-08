"""Golden Scenario acceptance (Phase 4 section 6) plus pipeline invariants."""
from dataclasses import replace

from app.core.evaluation import evaluate_golden, robustness
from app.pipeline.align import align_all, estimate_offsets
from app.pipeline.cluster import detect_visits
from app.pipeline.confidence import band
from app.pipeline.engine import run_pipeline
from app.pipeline.golden import GOLDEN_TZ_OFFSET_MIN as TZ
from app.pipeline.golden import golden_day
from app.pipeline.models import Sig
from app.pipeline.util import embed_text

D = golden_day(TZ)


def _result(sigs=None):
    return run_pipeline(sigs if sigs is not None else golden_day(TZ), TZ)


def _ev(r, kind):
    return next(e for e in r.events if e.kind == kind)


def test_six_events_and_hierarchy():
    r = _result()
    assert sorted(e.kind for e in r.events) == sorted(
        ["visit", "arrival", "work_session", "presentation", "share", "departure"]
    )
    visit = _ev(r, "visit")
    assert all(e.parent_id == visit.id for e in r.events if e.kind != "visit")


def test_temporal_contradiction_calendar_vs_audio():
    r = _result()
    c = next(c for c in r.contradictions if {c.claim_a["signal_id"], c.claim_b["signal_id"]} == {"s_cal_1", "s_aud_1"})
    assert c.type == "temporal" and c.is_open and c.event_id == _ev(r, "presentation").id


def test_spatial_contradiction_photo_vs_trace():
    r = _result()
    c = next(c for c in r.contradictions if c.type == "spatial")
    assert c.claim_b["signal_id"] == "s_pho_1" and c.is_open
    assert "Room 204" in c.claim_a["label"] and "Library" in c.claim_b["label"]


def test_mtime_conflict_is_rule_resolved_in_favour_of_exif():
    r = _result()
    c = next(c for c in r.contradictions if {c.claim_a["signal_id"], c.claim_b["signal_id"]} == {"s_pho_1", "s_fil_1"})
    assert c.resolution == "prefer_a" and c.resolved_by == "rule" and not c.is_open


def test_gap_inference_is_transit_with_premises_and_cap():
    r = _result()
    assert len(r.inferences) == 1
    i = r.inferences[0]
    assert i.rule_id == "R-TRANSIT" and i.statement == "Likely walked to Room 204"
    assert i.status == "inferred" and 0 < i.confidence <= 0.65
    assert i.premise_signal_ids == ["s_gps_1", "s_cal_1"]


def test_presentation_is_contested_and_likely_not_strong():
    r = _result()
    p = _ev(r, "presentation")
    assert p.status == "contested"
    assert band(p.confidence) == "likely" and 0.75 < p.confidence < 0.85


def test_source_diversity_discounts_repeats():
    r = _result()
    base = _ev(r, "presentation").confidence
    extra = Sig(id="s_pho_2", source="photo", kind="exif", t_start=D[5].t_start + 30, t_end=D[5].t_start + 30,
                t_sigma_s=60.0, lat=D[5].lat, lon=D[5].lon, loc_sigma_m=50.0, text=D[5].text,
                payload=dict(D[5].payload), embedding=D[5].embedding)
    r2 = _result(golden_day(TZ) + [extra])
    assert _ev(r2, "presentation").confidence >= base  # more evidence never lowers it
    assert _ev(r2, "presentation").confidence - base < 0.05  # but a repeat source adds little


def test_deterministic_ids_and_input_order_independence():
    a = _result()
    b = _result(list(reversed(golden_day(TZ))))
    assert [e.id for e in a.events] == [e.id for e in b.events]
    assert [i.id for i in a.inferences] == [i.id for i in b.inferences]
    assert [c.id for c in a.contradictions] == [c.id for c in b.contradictions]


def test_user_resolves_spatial_conflict_and_it_sticks():
    r = _result()
    c = next(c for c in r.contradictions if c.type == "spatial")
    p = _ev(r, "presentation")
    fb = Sig(id="s_user_1", source="user", kind="resolve_contradiction", t_start=D[0].t_start + 86400,
             t_end=D[0].t_start + 86400, t_sigma_s=0.0,
             payload={"contradiction_id": c.id, "chosen": "a"})
    r2 = _result(golden_day(TZ) + [fb])
    c2 = next(x for x in r2.contradictions if x.id == c.id)
    assert c2.resolution == "user_resolved" and c2.resolved_by == "user"
    p2 = _ev(r2, "presentation")
    # the temporal calendar-vs-audio conflict is still open, so the event stays contested
    assert p2.status == "contested" and p2.confidence >= p.confidence


def test_user_confirm_inference_raises_confidence_and_reject_hides():
    r = _result()
    i = r.inferences[0]
    t = D[0].t_start + 86400
    fb = Sig(id="s_user_2", source="user", kind="confirm_inference", t_start=t, t_end=t, t_sigma_s=0.0,
             payload={"inference_id": i.id})
    i2 = _result(golden_day(TZ) + [fb]).inferences[0]
    assert i2.status == "user_confirmed" and i2.confidence >= 0.9
    fb2 = replace(fb, id="s_user_3", kind="reject_inference")
    assert _result(golden_day(TZ) + [fb2]).inferences[0].status == "user_rejected"


def test_edit_label_and_reject_event():
    r = _result()
    sess = _ev(r, "work_session")
    t = D[0].t_start + 86400
    edit = Sig(id="s_user_4", source="user", kind="edit_label", t_start=t, t_end=t, t_sigma_s=0.0,
               payload={"event_id": sess.id, "label": "Rehearsed slides"})
    rej = Sig(id="s_user_5", source="user", kind="reject_event", t_start=t + 1, t_end=t + 1, t_sigma_s=0.0,
              payload={"event_id": _ev(r, "share").id})
    r2 = _result(golden_day(TZ) + [edit, rej])
    assert _ev(r2, "work_session").label == "Rehearsed slides"
    assert _ev(r2, "share").status == "user_rejected"


def test_calendar_without_evidence_stays_planned_never_observed():
    cal = Sig(id="s_cal_x", source="calendar", kind="event_intent", t_start=D[0].t_start - 6 * 3600,
              t_end=D[0].t_start - 5 * 3600, t_sigma_s=60.0, text="Lunch with mentor",
              payload={"title": "Lunch with mentor"}, embedding=embed_text("Lunch with mentor"))
    r = _result(golden_day(TZ) + [cal])
    planned = next(e for e in r.events if e.is_planned)
    assert planned.status == "planned" and planned.kind == "meal"
    inf = next(i for i in r.inferences if i.rule_id == "R-PLANNED")
    assert inf.confidence <= 0.40 and inf.premise_signal_ids == ["s_cal_x"]


def test_stay_point_detector_from_raw_fixes():
    base = D[0].t_start
    fixes = [
        Sig(id=f"f{i}", source="location", kind="gps_fix", t_start=base + i * 300, t_end=base + i * 300,
            t_sigma_s=10.0, lat=21.1 + i * 1e-5, lon=79.0, loc_sigma_m=10.0)
        for i in range(6)
    ]
    visits = detect_visits(align_all(fixes))
    assert len(visits) == 1 and visits[0].t_end - visits[0].t_start == 1500


def test_clock_skew_calibration_requires_five_agreeing_pairs():
    base = D[0].t_start
    sigs = []
    for i in range(5):
        t = base + i * 1000
        sigs.append(Sig(id=f"a{i}", source="photo", kind="exif", t_start=t, t_end=t, t_sigma_s=30.0))
        sigs.append(Sig(id=f"b{i}", source="photo", kind="mtime", t_start=t + 600, t_end=t + 600, t_sigma_s=600.0,
                        payload={"refers_to": f"a{i}"}))
    off = estimate_offsets(sigs)["photo:mtime"]
    assert off[0] == 600 and off[1] == 30.0
    aligned = {s.id: s for s in align_all(sigs)}
    assert aligned["b0"].t_start == aligned["a0"].t_start  # shifted onto the reference clock
    assert estimate_offsets(sigs[:6])["photo:mtime"][0] == 0.0  # only 3 pairs: widen, never shift


def test_evaluation_harness_passes_and_is_honest_about_ece():
    ev = evaluate_golden()
    assert ev["pass"] is True and ev["events_formed"] == 6
    assert ev["planted_contradictions_found"] == 2 and ev["planted_gaps_inferred"] == 1
    assert ev["ece_is_reliable"] is False  # six samples cannot calibrate anything


def test_pipeline_is_robust_to_timestamp_jitter():
    assert robustness(runs=25, jitter_s=120, seed=3)["pass_rate"] == 1.0
