"""Guided-session state machine payloads (morning prep, evening debrief, decision unpack)."""
from __future__ import annotations

from typing import Any, Literal, Optional

from pydantic import BaseModel, Field, field_validator, model_validator

SessionType = Literal["morning_prep", "evening_debrief", "decision_unpack"]


class EventRef(BaseModel):
    id: str = Field(max_length=80)
    label: str = Field(default="", max_length=300)
    time: Optional[str] = Field(default=None, max_length=16)

    @model_validator(mode="before")
    @classmethod
    def _from_str(cls, v: Any) -> Any:
        return {"id": v, "label": v} if isinstance(v, str) else v


class OpenContradiction(BaseModel):
    id: str = Field(max_length=80)
    event_id: Optional[str] = Field(default=None, max_length=80)
    claim_a: str = Field(max_length=300)
    claim_b: str = Field(max_length=300)


class UncertainInference(BaseModel):
    id: str = Field(max_length=80)
    statement: str = Field(max_length=300)


class ProposedFact(BaseModel):
    id: str = Field(max_length=80)
    text: str = Field(max_length=300)


class SessionState(BaseModel):
    unconfirmed_events: list[EventRef] = Field(default_factory=list, max_length=50)
    open_contradictions: list[OpenContradiction] = Field(default_factory=list, max_length=50)
    uncertain_inferences: list[UncertainInference] = Field(default_factory=list, max_length=50)
    proposed_facts: list[ProposedFact] = Field(default_factory=list, max_length=50)
    today_events: list[EventRef] = Field(default_factory=list, max_length=50)
    relevant_events: list[EventRef] = Field(default_factory=list, max_length=50)
    handled: list[str] = Field(default_factory=list, max_length=200)
    notes: dict[str, str] = Field(default_factory=dict)
    max_items: int = Field(default=3, ge=1, le=3)

    @field_validator("notes")
    @classmethod
    def _notes(cls, v: dict[str, str]) -> dict[str, str]:
        if len(v) > 10:
            raise ValueError("too many notes")
        return {k[:40]: s[:500] for k, s in v.items()}


class SessionTurnRequest(BaseModel):
    turn_index: int = Field(ge=0, le=20)
    user_input: str = Field(default="", max_length=1000)
    session_state: SessionState = Field(default_factory=SessionState)


class ContradictionResolution(BaseModel):
    id: str
    resolution: Literal["prefer_a", "prefer_b"]


class SessionMutations(BaseModel):
    confirm_events: list[str] = Field(default_factory=list)
    reject_events: list[str] = Field(default_factory=list)
    confirm_inferences: list[str] = Field(default_factory=list)
    reject_inferences: list[str] = Field(default_factory=list)
    resolve_contradictions: list[ContradictionResolution] = Field(default_factory=list)
    confirm_facts: list[str] = Field(default_factory=list)
    dismiss_facts: list[str] = Field(default_factory=list)
    follow_ups: list[str] = Field(default_factory=list)
    journal_entry: Optional[str] = None


class SessionTurnResponse(BaseModel):
    next_turn_prompt: str
    is_complete: bool
    mutations: SessionMutations
    session_state: SessionState
