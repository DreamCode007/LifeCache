"""Deterministic guided-session state machine.

Sessions never ask an LLM to decide what changes: mutations are derived from the user's own
words by fixed rules, so the Ledger Invariant holds (no model-created facts).
"""
from __future__ import annotations

import re
from dataclasses import dataclass
from typing import Optional

from ..schemas.sessions import (
    ContradictionResolution,
    SessionMutations,
    SessionState,
    SessionTurnRequest,
    SessionTurnResponse,
)
from .prompts import sanitize_text
from ..pipeline.util import tokenize

_YES = {"yes", "yeah", "yep", "yup", "correct", "right", "true", "confirm", "confirmed", "sure", "ok", "okay", "definitely"}
_NO = {"no", "nope", "nah", "wrong", "incorrect", "false", "not", "never", "reject", "dismiss", "didnt", "wasnt"}
_UNSURE = ("not sure", "unsure", "don't know", "dont know", "no idea", "maybe", "can't remember", "cant remember")
_FIRST = {"first", "former", "a"}
_SECOND = {"second", "latter", "b"}
REFLECTIONS = [
    "What is one thing from today you want to carry into tomorrow?",
    "What felt easier than you expected today?",
    "What would you do differently next time?",
]


def interpret_yes_no(text: str) -> Optional[bool]:
    low = text.lower().replace("’", "'")
    if any(m in low for m in _UNSURE):
        return None
    words = set(re.findall(r"[a-z']+", low.replace("'", "")))
    yes, no = bool(words & _YES), bool(words & _NO)
    if yes and not no:
        return True
    if no and not yes:
        return False
    return None


def interpret_choice(text: str, claim_a: str, claim_b: str) -> Optional[str]:
    """Pick 'prefer_a' / 'prefer_b' by label overlap or 'first'/'second'. None when unclear."""
    user = set(tokenize(text))
    a, b = set(tokenize(claim_a)), set(tokenize(claim_b))
    sa, sb = len(user & a - b), len(user & b - a)
    if sa > sb:
        return "prefer_a"
    if sb > sa:
        return "prefer_b"
    words = set(re.findall(r"[a-z]+", text.lower()))
    if words & _FIRST and not words & _SECOND:
        return "prefer_a"
    if words & _SECOND and not words & _FIRST:
        return "prefer_b"
    return None


@dataclass
class _Item:
    kind: str  # contradiction | inference | event | fact
    id: str
    prompt: str


def _queue(state: SessionState) -> list[_Item]:
    handled = set(state.handled)
    items: list[_Item] = []
    for c in state.open_contradictions:
        items.append(_Item("contradiction", c.id, f"Your evidence disagrees. Was it '{c.claim_a}' or '{c.claim_b}'?"))
    for i in state.uncertain_inferences:
        items.append(_Item("inference", i.id, f"I inferred: '{i.statement}'. Is that right? (yes or no)"))
    for e in state.unconfirmed_events:
        when = f" at {e.time}" if e.time else ""
        items.append(_Item("event", e.id, f"Did '{e.label or e.id}'{when} actually happen? (yes or no)"))
    for f in state.proposed_facts:
        items.append(_Item("fact", f.id, f"Should I remember this about you: '{f.text}'? (yes or no)"))
    remaining_budget = max(0, state.max_items - len(handled))
    return [i for i in items if i.id not in handled][:remaining_budget]


def _reflection(turn_index: int) -> str:
    return REFLECTIONS[turn_index % len(REFLECTIONS)]


def _evening(req: SessionTurnRequest) -> SessionTurnResponse:
    st = req.session_state.model_copy(deep=True)
    mut = SessionMutations()
    text = req.user_input.strip()
    queue = _queue(st)
    if req.turn_index == 0 or not text:
        if not queue:
            return SessionTurnResponse(
                next_turn_prompt=f"Your day looks clear, nothing needs checking. {_reflection(req.turn_index)}",
                is_complete=False, mutations=mut, session_state=st,
            )
        n = len(queue)
        intro = f"Let's close out your day. {n} thing{'s' if n != 1 else ''} to check. "
        return SessionTurnResponse(next_turn_prompt=intro + queue[0].prompt, is_complete=False, mutations=mut, session_state=st)

    if not queue:  # reflection answer
        mut.journal_entry = sanitize_text(text, 1000)
        return SessionTurnResponse(
            next_turn_prompt="Thanks. I can save that to your journal as self-reported. That's the day done.",
            is_complete=True, mutations=mut, session_state=st,
        )

    cur = queue[0]
    answered = False
    if cur.kind == "contradiction":
        c = next(c for c in st.open_contradictions if c.id == cur.id)
        choice = interpret_choice(text, c.claim_a, c.claim_b)
        if choice:
            mut.resolve_contradictions.append(ContradictionResolution(id=cur.id, resolution=choice))  # type: ignore[arg-type]
            answered = True
    else:
        yn = interpret_yes_no(text)
        if yn is not None:
            answered = True
            target = {
                "inference": (mut.confirm_inferences, mut.reject_inferences),
                "event": (mut.confirm_events, mut.reject_events),
                "fact": (mut.confirm_facts, mut.dismiss_facts),
            }[cur.kind]
            (target[0] if yn else target[1]).append(cur.id)
    if not answered:
        return SessionTurnResponse(
            next_turn_prompt="I couldn't tell which you meant, so nothing changed. " + cur.prompt,
            is_complete=False, mutations=mut, session_state=st,
        )
    st.handled.append(cur.id)
    queue = _queue(st)
    if queue:
        return SessionTurnResponse(next_turn_prompt="Thanks, updated. " + queue[0].prompt, is_complete=False, mutations=mut, session_state=st)
    return SessionTurnResponse(
        next_turn_prompt=f"Thanks, that settles it. {_reflection(req.turn_index)}",
        is_complete=False, mutations=mut, session_state=st,
    )


def _morning(req: SessionTurnRequest) -> SessionTurnResponse:
    st = req.session_state.model_copy(deep=True)
    mut = SessionMutations()
    text = req.user_input.strip()
    if req.turn_index == 0 or not text:
        events = st.today_events[:5]
        if events:
            listing = "; ".join(f"{e.time + ' ' if e.time else ''}{e.label or e.id}" for e in events)
            body = f"Good morning. Today you have: {listing}. "
        else:
            body = "Good morning. Your calendar looks open today. "
        return SessionTurnResponse(
            next_turn_prompt=body + "What do you most want to get out of today?",
            is_complete=False, mutations=mut, session_state=st,
        )
    intent = sanitize_text(text, 200)
    mut.follow_ups.append(f"Today's intent: {intent}")
    return SessionTurnResponse(
        next_turn_prompt="Got it. I'll keep that as your intent for today and check in this evening.",
        is_complete=True, mutations=mut, session_state=st,
    )


def _decision(req: SessionTurnRequest) -> SessionTurnResponse:
    st = req.session_state.model_copy(deep=True)
    mut = SessionMutations()
    text = req.user_input.strip()
    if req.turn_index == 0 or (not text and "decision" not in st.notes):
        return SessionTurnResponse(next_turn_prompt="What decision are you weighing?", is_complete=False, mutations=mut, session_state=st)
    if "decision" not in st.notes:
        st.notes["decision"] = sanitize_text(text, 300)
        rel = st.relevant_events[:4]
        if rel:
            listing = "; ".join(f"{e.time + ' ' if e.time else ''}{e.label or e.id}" for e in rel)
            body = f"Here is what your history shows that may matter: {listing}. "
        else:
            body = "I don't have past events that clearly relate to this. "
        return SessionTurnResponse(next_turn_prompt=body + "What matters most to you in this decision?", is_complete=False, mutations=mut, session_state=st)
    st.notes["priority"] = sanitize_text(text, 300)
    mut.journal_entry = f"Decision: {st.notes['decision']}. What matters most: {st.notes['priority']}."
    return SessionTurnResponse(
        next_turn_prompt=(
            f"You're weighing '{st.notes['decision']}' and you care most about '{st.notes['priority']}'. "
            "A good next step is to write down one option that protects that priority. I can save this to your journal."
        ),
        is_complete=True, mutations=mut, session_state=st,
    )


def run_turn(session_type: str, req: SessionTurnRequest) -> SessionTurnResponse:
    if session_type == "evening_debrief":
        return _evening(req)
    if session_type == "morning_prep":
        return _morning(req)
    return _decision(req)
