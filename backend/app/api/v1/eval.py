"""Dev & evaluation tools: golden-day replay and robustness runs."""
from __future__ import annotations

from dataclasses import asdict
from typing import Any

from fastapi import APIRouter, Depends, Query

from ...core.evaluation import evaluate_golden, robustness
from ...dependencies import AuthUser, current_user
from ...pipeline.golden import GOLDEN_TZ_OFFSET_MIN, golden_day

router = APIRouter(prefix="/eval", tags=["eval"])


@router.post("/replay-golden-day")
async def replay_golden_day(
    tz_offset_min: int = Query(default=GOLDEN_TZ_OFFSET_MIN, ge=-840, le=840),
    _user: AuthUser = Depends(current_user),
) -> dict[str, Any]:
    return evaluate_golden(tz_offset_min)


@router.get("/golden-signals")
async def golden_signals(
    tz_offset_min: int = Query(default=GOLDEN_TZ_OFFSET_MIN, ge=-840, le=840),
    _user: AuthUser = Depends(current_user),
) -> list[dict[str, Any]]:
    """The seeded day as raw signals (embeddings omitted), for dev tooling."""
    out = []
    for s in golden_day(tz_offset_min):
        d = asdict(s)
        d.pop("embedding", None)
        out.append(d)
    return out


@router.post("/robustness")
async def robustness_run(
    runs: int = Query(default=20, ge=1, le=200),
    jitter_s: int = Query(default=120, ge=0, le=600),
    seed: int = Query(default=7),
    _user: AuthUser = Depends(current_user),
) -> dict[str, Any]:
    return robustness(runs, jitter_s, seed)
