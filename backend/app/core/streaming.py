"""Sentence-level validated streaming: only Ledger-valid sentences ever reach the client."""
from __future__ import annotations

import json
from typing import AsyncIterator, Mapping, Optional

from .validator import LedgerValidator


def sse(obj: Mapping[str, object]) -> str:
    return f"data: {json.dumps(obj, ensure_ascii=False)}\n\n"


async def validated_sentences(
    tokens: AsyncIterator[str],
    valid_ids: set[str],
    node_status: Optional[Mapping[str, str]],
    stats: dict[str, object],
) -> AsyncIterator[str]:
    """Buffer tokens into sentences; yield an SSE event per sentence that passes validation."""
    stats.setdefault("rejected", 0)
    stats.setdefault("cited", [])
    buf = ""

    def judge(sentence: str) -> Optional[str]:
        s = sentence.strip()
        if not s:
            return None
        ok, _ = LedgerValidator.check_sentence(s, valid_ids, node_status)
        if not ok:
            stats["rejected"] = int(stats["rejected"]) + 1  # type: ignore[arg-type]
            return None
        for cid in LedgerValidator.cited_ids(s):
            if cid not in stats["cited"]:  # type: ignore[operator]
                stats["cited"].append(cid)  # type: ignore[union-attr]
        return sse({"type": "sentence", "text": s})

    async for tok in tokens:
        buf += tok
        parts = LedgerValidator.SENTENCE_SPLIT.split(buf)
        if len(parts) > 1:
            for part in parts[:-1]:
                out = judge(part)
                if out:
                    yield out
            buf = parts[-1]
    out = judge(buf)
    if out:
        yield out
