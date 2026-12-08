"""Experience-graph batch sync and forget (cascading deletion) against Supabase."""
from __future__ import annotations

from typing import Any

from fastapi import APIRouter, Depends, HTTPException

from ...config import Settings, get_settings
from ...core.supabase_client import SupabaseRest
from ...dependencies import AuthUser, current_user, get_supabase
from ...schemas.graph import ForgetRequest, SyncBatch, SyncResult

router = APIRouter(prefix="/sync", tags=["sync"])
_MAX_TEXT = 500


def _vector(values: list[float] | None) -> str | None:
    return None if values is None else "[" + ",".join(repr(float(v)) for v in values) + "]"


def _signal_row(user_id: str, s: Any) -> dict[str, Any]:
    d = s.model_dump()
    d.pop("uri", None)  # raw file locations never leave the device
    if d.get("text_content"):
        d["text_content"] = d["text_content"][:_MAX_TEXT]
    d["embedding"] = _vector(d.get("embedding"))
    d["user_id"] = user_id
    return d


def _row(user_id: str, m: Any) -> dict[str, Any]:
    d = m.model_dump()
    d["user_id"] = user_id
    return d


@router.post("/batch", response_model=SyncResult)
async def sync_batch(
    body: SyncBatch,
    user: AuthUser = Depends(current_user),
    sb: SupabaseRest = Depends(get_supabase),
    settings: Settings = Depends(get_settings),
) -> SyncResult:
    limit = settings.max_sync_rows
    for name in ("signals", "events", "evidence_links", "inferences", "contradictions", "memory_facts"):
        if len(getattr(body, name)) > limit:
            raise HTTPException(status_code=413, detail=f"at most {limit} {name} per batch")
    if not sb.configured:
        raise HTTPException(status_code=503, detail="cloud sync is not configured on this server")
    t = user.token
    uid = user.id
    await sb.upsert("profiles", [{"id": uid, **({"email": user.email} if user.email else {})}], t, "id")
    result = SyncResult()
    result.signals = await sb.upsert("signals", [_signal_row(uid, s) for s in body.signals], t, "user_id,id")
    result.events = await sb.upsert("events", [_row(uid, e) for e in body.events], t, "user_id,id")
    result.evidence_links = await sb.upsert(
        "evidence_links", [_row(uid, l) for l in body.evidence_links], t, "user_id,event_id,signal_id"
    )
    result.inferences = await sb.upsert("inferences", [_row(uid, i) for i in body.inferences], t, "user_id,id")
    result.contradictions = await sb.upsert("contradictions", [_row(uid, c) for c in body.contradictions], t, "user_id,id")
    result.memory_facts = await sb.upsert("memory_facts", [_row(uid, f) for f in body.memory_facts], t, "user_id,id")
    return result


def _in(ids: list[str]) -> str:
    return f"in.({','.join(ids)})"


@router.post("/forget", status_code=204)
async def forget(
    body: ForgetRequest,
    user: AuthUser = Depends(current_user),
    sb: SupabaseRest = Depends(get_supabase),
) -> None:
    """Delete events and signals and everything that cites them (the deletion cascade)."""
    if not body.event_ids and not body.signal_ids:
        raise HTTPException(status_code=422, detail="nothing to forget")
    if not sb.configured:
        raise HTTPException(status_code=503, detail="cloud sync is not configured on this server")
    t, uid = user.token, user.id
    if body.event_ids:
        e = _in(body.event_ids)
        await sb.delete("evidence_links", {"user_id": f"eq.{uid}", "event_id": e}, t)
        await sb.delete("inferences", {"user_id": f"eq.{uid}", "event_id": e}, t)
        await sb.delete("contradictions", {"user_id": f"eq.{uid}", "event_id": e}, t)
        for eid in body.event_ids:  # memory facts that cite the event
            await sb.delete("memory_facts", {"user_id": f"eq.{uid}", "provenance_event_ids": f'cs.["{eid}"]'}, t)
        await sb.delete("events", {"user_id": f"eq.{uid}", "id": e}, t)
    if body.signal_ids:
        s = _in(body.signal_ids)
        await sb.delete("evidence_links", {"user_id": f"eq.{uid}", "signal_id": s}, t)
        await sb.delete("signals", {"user_id": f"eq.{uid}", "id": s}, t)


@router.delete("/all", status_code=204)
async def wipe_all(user: AuthUser = Depends(current_user), sb: SupabaseRest = Depends(get_supabase)) -> None:
    """Full wipe of this user's cloud graph (the profile row is kept)."""
    if not sb.configured:
        raise HTTPException(status_code=503, detail="cloud sync is not configured on this server")
    for table in ("evidence_links", "inferences", "contradictions", "memory_facts", "events", "signals"):
        await sb.delete(table, {"user_id": f"eq.{user.id}"}, user.token)
