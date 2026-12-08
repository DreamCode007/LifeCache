"""Multi-advisor deliberation on a decision."""
from __future__ import annotations

import asyncio

from fastapi import APIRouter, Depends

from ...core.groq_client import GroqClient, LLMUnavailable
from ...core.narration import template_narrative
from ...core.prompts import ADVISORS, boardroom_messages, consensus_messages
from ...core.supabase_client import SupabaseRest
from ...core.validator import NO_EVIDENCE, LedgerValidator
from ...dependencies import AuthUser, current_user, get_groq, get_supabase
from ...schemas.advisors import BoardroomRequest, BoardroomResponse, Perspective
from ...schemas.query import GroundedNode
from ..context import node_maps, resolve_nodes

router = APIRouter(prefix="/boardroom", tags=["boardroom"])


def _dicts(nodes: list[GroundedNode]) -> list[dict]:
    return [
        {"id": n.id, "t": n.time or "", "label": n.label, "status": n.status, "kind": n.kind, "evidence": n.evidence, "conflict": n.conflict}
        for n in nodes
    ]


def _template_perspective(advisor_id: str, nodes: list[GroundedNode], index: int, count: int) -> Perspective:
    slice_ = nodes[index::count][:3] or nodes[:2]
    text, cited = template_narrative(_dicts(slice_))
    return Perspective(advisor_id=advisor_id, name=ADVISORS[advisor_id]["name"], text=text, cited_ids=sorted(cited))  # type: ignore[arg-type]


@router.post("/deliberate", response_model=BoardroomResponse)
async def deliberate(
    body: BoardroomRequest,
    user: AuthUser = Depends(current_user),
    groq: GroqClient = Depends(get_groq),
    sb: SupabaseRest = Depends(get_supabase),
) -> BoardroomResponse:
    nodes = await resolve_nodes(body, user, sb)
    valid, status = node_maps(nodes)
    advisors = list(body.active_advisors)
    if not nodes:
        empty = [
            Perspective(advisor_id=a, name=ADVISORS[a]["name"], text=NO_EVIDENCE, cited_ids=[])  # type: ignore[arg-type]
            for a in advisors
        ]
        return BoardroomResponse(query=body.query, perspectives=empty, consensus=None, mode="template")

    used_llm = False

    async def one(idx: int, advisor_id: str) -> Perspective:
        nonlocal used_llm
        if groq.available:
            try:
                raw = await groq.chat(boardroom_messages(advisor_id, body.query, nodes, body.recent_facts), max_tokens=300, temperature=0.3)
                text, _clean, rejected = LedgerValidator.validate_and_filter(raw, valid, status)
                if text:
                    used_llm = True
                    return Perspective(
                        advisor_id=advisor_id,  # type: ignore[arg-type]
                        name=ADVISORS[advisor_id]["name"],
                        text=text,
                        cited_ids=LedgerValidator.cited_ids(text),
                        rejected_count=len(rejected),
                    )
            except LLMUnavailable:
                pass
        return _template_perspective(advisor_id, nodes, idx, len(advisors))

    perspectives = list(await asyncio.gather(*(one(i, a) for i, a in enumerate(advisors))))

    consensus: Perspective | None = None
    if used_llm:
        try:
            raw = await groq.chat(
                consensus_messages(body.query, [(p.name, p.text) for p in perspectives], nodes), max_tokens=250, temperature=0.2
            )
            text, _clean, rejected = LedgerValidator.validate_and_filter(raw, valid, status)
            if text:
                consensus = Perspective(
                    advisor_id=advisors[0], name="Board consensus", text=text,
                    cited_ids=LedgerValidator.cited_ids(text), rejected_count=len(rejected),
                )
        except LLMUnavailable:
            pass
    if consensus is None:
        firsts: list[str] = []
        for p in perspectives:
            sentences = LedgerValidator.split_sentences(p.text)
            if sentences and sentences[0] not in firsts:
                firsts.append(sentences[0])
        text = " ".join(firsts)
        consensus = Perspective(
            advisor_id=advisors[0], name="Board consensus", text=text, cited_ids=LedgerValidator.cited_ids(text)
        )
    return BoardroomResponse(query=body.query, perspectives=perspectives, consensus=consensus, mode="llm" if used_llm else "template")
