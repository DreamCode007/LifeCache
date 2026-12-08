"""Golden-scenario evaluation harness. Metrics are computed, never hard-coded."""
from __future__ import annotations

import random
import statistics
import time
from dataclasses import replace
from typing import Any

from ..pipeline.assemble import assemble_window
from ..pipeline.engine import run_pipeline
from ..pipeline.golden import GOLDEN_TZ_OFFSET_MIN, golden_day, golden_labels
from ..pipeline.models import Contra, Ev, PipelineResult, Sig
from ..pipeline.util import interval_gap
from .narration import template_narrative
from .validator import LedgerValidator

ECE_MIN_SAMPLES = 30


def _match_events(result: PipelineResult, labels: dict[str, Any]) -> list[tuple[dict[str, Any], Ev]]:
    tol = labels["tolerance_s"]
    used: set[str] = set()
    out: list[tuple[dict[str, Any], Ev]] = []
    for g in labels["events"]:
        best: tuple[int, Ev] | None = None
        for e in result.events:
            if e.id in used or e.kind != g["kind"]:
                continue
            d = abs(e.t_start - g["start"])
            if d <= tol and (best is None or d < best[0]):
                best = (d, e)
        if best:
            used.add(best[1].id)
            out.append((g, best[1]))
    return out


def _contradiction_matches(c: Contra, spec: dict[str, Any]) -> bool:
    if c.type != spec["type"]:
        return False
    ids = {c.claim_a["signal_id"], c.claim_b["signal_id"]}
    return set(spec["signals"]) <= ids or (spec["type"] == "spatial" and spec["signals"][0] in ids)


def expected_calibration_error(pairs: list[tuple[float, int]], bins: int = 10) -> float:
    if not pairs:
        return 0.0
    total = len(pairs)
    ece = 0.0
    for b in range(bins):
        lo, hi = b / bins, (b + 1) / bins
        members = [(p, y) for p, y in pairs if lo <= p < hi or (b == bins - 1 and p == 1.0)]
        if members:
            conf = sum(p for p, _ in members) / len(members)
            acc = sum(y for _, y in members) / len(members)
            ece += len(members) / total * abs(conf - acc)
    return ece


def evaluate_golden(tz_offset_min: int = GOLDEN_TZ_OFFSET_MIN) -> dict[str, Any]:
    raw = golden_day(tz_offset_min)
    labels = golden_labels(tz_offset_min)
    t0 = time.perf_counter()
    result = run_pipeline(raw, tz_offset_min)
    latency_ms = (time.perf_counter() - t0) * 1000.0

    predicted = [e for e in result.events if not e.is_planned and e.status != "user_rejected"]
    matches = _match_events(result, labels)
    tp = len(matches)
    precision = tp / len(predicted) if predicted else 0.0
    recall = tp / len(labels["events"])
    boundary = [(abs(e.t_start - g["start"]) + abs(e.t_end - g["end"])) / 2.0 for g, e in matches]
    boundary_min = statistics.median(boundary) / 60.0 if boundary else float("inf")

    raw_by_id = {s.id: s for s in raw}
    exif_err = max((abs(s.t_start - raw_by_id[s.id].t_start) for s in result.signals if s.kind == "exif"), default=0)
    overall_err = max((abs(s.t_start - raw_by_id[s.id].t_start) for s in result.signals), default=0)

    contra_req = labels["contradictions"]["required"]
    contra_opt = labels["contradictions"]["optional"]
    found_required = sum(1 for spec in contra_req if any(_contradiction_matches(c, spec) for c in result.contradictions))
    explained = [c for c in result.contradictions if any(_contradiction_matches(c, s) for s in contra_req + contra_opt)]
    false_alarms = len(result.contradictions) - len(explained)
    false_alarm_rate = false_alarms / len(result.contradictions) if result.contradictions else 0.0

    planted = labels["inferences"]["planted"]
    acceptable = labels["inferences"]["acceptable"]

    def inf_ok(i: Any, spec: dict[str, Any]) -> bool:
        return i.rule_id == spec["rule"] and interval_gap(i.t_start, i.t_end, spec["start"], spec["end"]) <= labels["tolerance_s"]

    inf_true = [i for i in result.inferences if any(inf_ok(i, s) for s in planted + acceptable)]
    inf_precision = len(inf_true) / len(result.inferences) if result.inferences else 1.0
    planted_found = sum(1 for s in planted if any(inf_ok(i, s) for i in result.inferences))
    no_premises = sum(1 for i in result.inferences if not i.premise_signal_ids and not i.premise_event_ids)
    inferred_cap_violations = sum(1 for i in result.inferences if i.status == "inferred" and i.confidence > 0.65)

    t_lo, t_hi = labels["window"]
    doc = assemble_window(result, t_lo, t_hi, tz_offset_min)
    unlabeled = sum(1 for n in doc["nodes"] if not n["label"])
    inferred_as_observed = sum(1 for n in doc["nodes"] if n["kind"] == "inference" and n["status"] == "observed")
    narrative, _ = template_narrative(doc["nodes"])
    valid = {n["id"] for n in doc["nodes"]} | {e for n in doc["nodes"] for e in n["evidence"]}
    status = {n["id"]: ("inferred" if n["status"] == "inferred" else n["status"]) for n in doc["nodes"]}
    _, narration_clean, _ = LedgerValidator.validate_and_filter(narrative, valid, status)
    cited = LedgerValidator.cited_ids(narrative)
    pres = next((e for e in result.events if e.kind == "presentation"), None)
    arrival = next((e for e in result.events if e.kind == "arrival"), None)
    walk = next((i for i in result.inferences if i.rule_id == "R-TRANSIT"), None)
    ask_cites = bool(
        pres and arrival and walk and pres.id in cited and arrival.id in cited and walk.id in cited and "s_gps_1" in cited
    )

    pairs = [(e.confidence, 1 if any(e is m for _, m in matches) else 0) for e in predicted]
    ece = expected_calibration_error(pairs)

    checks = {
        "event_precision_recall": precision >= 0.85 and recall >= 0.85,
        "event_boundary_error": boundary_min < 3.0,
        "exif_alignment_error": exif_err < 60,
        "overall_alignment_error": overall_err < 300,
        "planted_contradictions": found_required == len(contra_req),
        "contradiction_false_alarms": false_alarm_rate < 0.10,
        "inference_precision": inf_precision >= 0.7 and planted_found == len(planted),
        "inference_has_premises": no_premises == 0 and inferred_cap_violations == 0,
        "label_purity": unlabeled == 0 and inferred_as_observed == 0,
        "ask_cites_and_validates": narration_clean and ask_cites,
        "latency_day_rebuild": latency_ms < 3000.0,
    }
    return {
        "scenario": labels["scenario"],
        "signals_ingested": len(raw),
        "events_formed": len(result.events),
        "event_boundary_error_minutes": round(boundary_min, 3),
        "precision": round(precision, 3),
        "recall": round(recall, 3),
        "planted_contradictions_found": found_required,
        "contradictions_total": len(result.contradictions),
        "contradiction_false_alarm_rate": round(false_alarm_rate, 3),
        "planted_gaps_inferred": planted_found,
        "inference_precision": round(inf_precision, 3),
        "exif_alignment_error_s": exif_err,
        "overall_alignment_error_s": overall_err,
        "expected_calibration_error": round(ece, 3),
        "ece_sample_size": len(pairs),
        "ece_is_reliable": len(pairs) >= ECE_MIN_SAMPLES,
        "latency_ms": round(latency_ms, 2),
        "checks": checks,
        "pass": all(checks.values()),
    }


def robustness(runs: int, jitter_s: int, seed: int, tz_offset_min: int = GOLDEN_TZ_OFFSET_MIN) -> dict[str, Any]:
    """Re-run the golden day with seeded timestamp jitter; the structure must survive."""
    rng = random.Random(seed)
    base = golden_day(tz_offset_min)
    ok = 0
    for _ in range(runs):
        jittered: list[Sig] = []
        for s in base:
            shift = rng.randint(-jitter_s, jitter_s)
            jittered.append(replace(s, t_start=s.t_start + shift, t_end=s.t_end + shift))
        r = run_pipeline(jittered, tz_offset_min)
        kinds = sorted(e.kind for e in r.events if not e.is_planned)
        types = {(c.type, c.is_open) for c in r.contradictions}
        good = (
            kinds == sorted(["visit", "arrival", "work_session", "presentation", "share", "departure"])
            and ("spatial", True) in types
            and ("temporal", True) in types
            and any(i.rule_id == "R-TRANSIT" for i in r.inferences)
        )
        ok += 1 if good else 0
    return {"runs": runs, "jitter_s": jitter_s, "seed": seed, "pass_rate": round(ok / runs, 3) if runs else 0.0}
