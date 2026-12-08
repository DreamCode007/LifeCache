"""Five-lens advisor chat, streamed as Server-Sent Events (sentence-validated)."""
from __future__ import annotations

from typing import AsyncIterator

from fastapi import APIRouter, Depends
from fastapi.responses import StreamingResponse

from ...core.groq_client import GroqClient, LLMUnavailable
from ...core.narration import template_narrative
from ...core.prompts import ADVISORS, BODY_ENERGY_NOTICE, advisor_messages
from ...core.streaming import sse, validated_sentences
from ...core.supabase_client import SupabaseRest
from ...core.validator import NO_EVIDENCE, LedgerValidator
from ...dependencies import AuthUser, current_user, get_groq, get_supabase
from ...schemas.advisors import AdvisorChatRequest, AdvisorId
from ...schemas.query import GroundedNode
from ..context import node_maps, resolve_nodes

router = APIRouter(prefix="/advisors", tags=["advisors"])


def _node_dicts(nodes: list[GroundedNode]) -> list[dict]:
    return [
        {"id": n.id, "t": n.time or "", "label": n.label, "status": n.status, "kind": n.kind, "evidence": n.evidence, "conflict": n.conflict}
        for n in nodes
    ]


async def _events(
    advisor_id: str, body: AdvisorChatRequest, nodes: list[GroundedNode], groq: GroqClient
) -> AsyncIterator[str]:
    meta = ADVISORS[advisor_id]
    valid, status = node_maps(nodes)
    stats: dict[str, object] = {"rejected": 0, "cited": []}
    mode = "template"
    yield sse({"type": "start", "advisor_id": advisor_id, "name": meta["name"]})
    if not nodes:
        yield sse({"type": "sentence", "text": NO_EVIDENCE})
        yield sse({"type": "notice", "text": "Select events or sync your day so I have evidence to work from."})
    elif groq.available:
        mode = "llm"
        history = [t.model_dump() for t in body.history]
        msgs = advisor_messages(advisor_id, body.message, nodes, body.recent_facts, history)
        emitted = False
        try:
            async for ev in validated_sentences(groq.stream(msgs, max_tokens=500), valid, status, stats):
                emitted = True
                yield ev
        except LLMUnavailable:
            yield sse({"type": "error", "message": "The advisor is temporarily unavailable."})
        if not emitted:
            mode = "template"
            text, cited = template_narrative(_node_dicts(nodes[:4]))
            stats["cited"] = sorted(cited)
            yield sse({"type": "notice", "text": f"{meta['name']} lens: this is what the verified evidence shows."})
            yield sse({"type": "sentence", "text": text})
    else:
        text, cited = template_narrative(_node_dicts(nodes[:4]))
        stats["cited"] = sorted(cited)
        yield sse({"type": "notice", "text": f"{meta['name']} lens: this is what the verified evidence shows."})
        for sentence in LedgerValidator.split_sentences(text):
            yield sse({"type": "sentence", "text": sentence})
    if advisor_id == "body_energy":
        yield sse({"type": "notice", "text": BODY_ENERGY_NOTICE})
    yield sse({"type": "done", "mode": mode, "cited_ids": stats["cited"], "rejected_count": stats["rejected"]})


@router.post("/{advisor_id}/chat")
async def advisor_chat(
    advisor_id: AdvisorId,
    body: AdvisorChatRequest,
    user: AuthUser = Depends(current_user),
    groq: GroqClient = Depends(get_groq),
    sb: SupabaseRest = Depends(get_supabase),
) -> StreamingResponse:
    nodes = await resolve_nodes(body, user, sb)
    return StreamingResponse(
        _events(advisor_id, body, nodes, groq),
        media_type="text/event-stream",
        headers={"Cache-Control": "no-cache", "X-Accel-Buffering": "no"},
    )
