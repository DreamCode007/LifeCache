"""The Ledger Invariant validator.

The LLM may phrase, summarise and explain, but it may never create a fact. Every sentence
that survives must cite grounded node ids; inferred and contested claims must be qualified.
"""
from __future__ import annotations

import re
from typing import Iterable, Mapping, Optional

NO_EVIDENCE = "I don't have enough verified evidence to answer that."


class LedgerValidator:
    CITATION_REGEX = re.compile(r"\[(E|S|I):([A-Za-z0-9_\-]+)\]")
    SENTENCE_SPLIT = re.compile(r"(?<=[.!?])\s+")
    INFERENCE_QUALIFIERS = ("likely", "probably", "inferred", "possibly", "may have", "appears to")
    UNCERTAINTY_MARKERS = ("conflict", "contested", "uncertain", "disagree", "unclear", "not sure", "though", "however")
    FILLER_WORDS = ("hello", "sure", "here is", "here's")

    @classmethod
    def split_sentences(cls, text: str) -> list[str]:
        return [s.strip() for s in cls.SENTENCE_SPLIT.split(text.strip()) if s.strip()]

    @classmethod
    def check_sentence(
        cls,
        sentence: str,
        valid_ids: set[str],
        node_status: Optional[Mapping[str, str]] = None,
    ) -> tuple[bool, str]:
        s = sentence.strip()
        if s == NO_EVIDENCE:
            return True, "no_evidence_notice"
        cites = cls.CITATION_REGEX.findall(s)
        if not cites:
            if len(s) < 25 and any(w in s.lower() for w in cls.FILLER_WORDS):
                return True, "filler"
            return False, "uncited"
        if any(node_id not in valid_ids for _, node_id in cites):
            return False, "unknown_id"
        if node_status:
            low = s.lower()
            statuses = {node_status.get(node_id) for _, node_id in cites}
            if "inferred" in statuses and not any(q in low for q in cls.INFERENCE_QUALIFIERS):
                return False, "unqualified_inference"
            if "contested" in statuses and not any(m in low for m in cls.UNCERTAINTY_MARKERS):
                return False, "unacknowledged_conflict"
        return True, "ok"

    @classmethod
    def validate_and_filter(
        cls,
        narrative: str,
        valid_node_ids: Iterable[str],
        node_status: Optional[Mapping[str, str]] = None,
    ) -> tuple[str, bool, list[str]]:
        ids = set(valid_node_ids)
        kept: list[str] = []
        rejected: list[str] = []
        for sentence in cls.split_sentences(narrative):
            ok, _ = cls.check_sentence(sentence, ids, node_status)
            (kept if ok else rejected).append(sentence)
        return " ".join(kept), not rejected, rejected

    @classmethod
    def cited_ids(cls, text: str) -> list[str]:
        seen: list[str] = []
        for _, node_id in cls.CITATION_REGEX.findall(text):
            if node_id not in seen:
                seen.append(node_id)
        return seen
