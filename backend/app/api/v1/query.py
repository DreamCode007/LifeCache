"""Hybrid query narration with Ledger Invariant validation."""
from __future__ import annotations

from fastapi import APIRouter, Depends

from ...core.groq_client import GroqClient, LLMUnavailable
from ...core.narration import template_narrative
from ...core.prompts import narrate_messages
from ...core.validator import NO_EVIDENCE, LedgerValidator
from ...dependencies import AuthUser, current_user, get_groq
from ...schemas.query import NarrateRequest, NarrateResponse
from ..context import node_maps

router = APIRouter(prefix="/query", tags=["query"])


@router.post("/narrate", response_model=NarrateResponse)
async def narrate(
    body: NarrateRequest,
    _user: AuthUser = Depends(current_user),
    groq: GroqClient = Depends(get_groq),
) -> NarrateResponse:
    nodes = body.grounded_nodes
    if not nodes:
        return NarrateResponse(narrative=NO_EVIDENCE, cited_ids=[], validation_status="template", mode="template")
    valid, status = node_maps(nodes)
    dicts = [
        {"id": n.id, "t": n.time or "", "label": n.label, "status": n.status, "kind": n.kind, "evidence": n.evidence, "conflict": n.conflict}
        for n in nodes
    ]
    if groq.available:
        try:
            raw = await groq.chat(narrate_messages(body.query, nodes), max_tokens=600, temperature=0.2)
            text, clean, rejected = LedgerValidator.validate_and_filter(raw, valid, status)
            if text:
                return NarrateResponse(
                    narrative=text,
                    cited_ids=LedgerValidator.cited_ids(text),
                    validation_status="passed" if clean else "filtered",
                    rejected_count=len(rejected),
                    mode="llm",
                )
            fallback_rejected = len(rejected)
        except LLMUnavailable:
            fallback_rejected = 0
        text, cited = template_narrative(dicts)
        return NarrateResponse(
            narrative=text, cited_ids=sorted(cited), validation_status="fallback",
            rejected_count=fallback_rejected, mode="template",
        )
    text, cited = template_narrative(dicts)
    return NarrateResponse(narrative=text, cited_ids=sorted(cited), validation_status="template", mode="template")
