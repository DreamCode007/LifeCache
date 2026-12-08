"""Deterministic, fully cited narration used when no LLM is available (or it fails)."""
from __future__ import annotations

from typing import Iterable, Mapping

from .validator import NO_EVIDENCE

_PREFIX = {"event": "E", "signal": "S", "inference": "I"}


def node_prefix(node: Mapping[str, object]) -> str:
    kind = node.get("kind")
    if isinstance(kind, str) and kind in _PREFIX:
        return _PREFIX[kind]
    return "I" if node.get("status") == "inferred" else "E"


def template_narrative(nodes: Iterable[Mapping[str, object]]) -> tuple[str, set[str]]:
    """Return (narrative, cited ids). Every sentence cites its node (and first evidence signal)."""
    sentences: list[str] = []
    cited: set[str] = set()
    for n in nodes:
        nid = str(n["id"])
        t = str(n.get("t") or n.get("time") or "")
        label = str(n["label"])
        status = str(n.get("status", "observed"))
        prefix = node_prefix(n)
        cited.add(nid)
        evidence = [str(e) for e in (n.get("evidence") or []) if str(e) != nid]
        ev_cite = f"[S:{evidence[0]}]" if evidence and prefix == "E" else ""
        if evidence and prefix == "E":
            cited.add(evidence[0])
        when = f"At {t}, " if t else ""
        if prefix == "I" or status == "inferred":
            sentences.append(f"{when}inferred: {label} [I:{nid}].")
        elif status == "contested":
            conflict = n.get("conflict")
            note = f"the evidence conflicts ({conflict})" if isinstance(conflict, str) and conflict else "the evidence conflicts"
            sentences.append(f"{when}{label} [{prefix}:{nid}]{ev_cite}, though {note}.")
        elif status == "planned":
            sentences.append(f"'{label}' was planned{(' for ' + t) if t else ''} [{prefix}:{nid}], but nothing confirms it happened.")
        else:
            sentences.append(f"{when}{label} [{prefix}:{nid}]{ev_cite}.")
    if not sentences:
        return NO_EVIDENCE, cited
    return " ".join(sentences), cited
