"""Advisor chat and boardroom schemas."""
from __future__ import annotations

from typing import Literal, Optional

from pydantic import BaseModel, Field, field_validator, model_validator

from .query import GroundedNode, _check_id

AdvisorId = Literal["work", "relationships", "values", "body_energy", "social_confidence"]


class ChatTurn(BaseModel):
    role: Literal["user", "assistant"]
    content: str = Field(max_length=2000)


class _ContextMixin(BaseModel):
    context_event_ids: list[str] = Field(default_factory=list, max_length=50)
    context_nodes: list[GroundedNode] = Field(default_factory=list, max_length=100)
    recent_facts: list[str] = Field(default_factory=list, max_length=30)
    tz_offset_min: int = Field(default=0, ge=-840, le=840)

    @field_validator("context_event_ids")
    @classmethod
    def _ids(cls, v: list[str]) -> list[str]:
        return [_check_id(i) for i in v]

    @field_validator("recent_facts")
    @classmethod
    def _facts(cls, v: list[str]) -> list[str]:
        return [f[:300] for f in v]


class AdvisorChatRequest(_ContextMixin):
    message: str = Field(min_length=1, max_length=1000)
    history: list[ChatTurn] = Field(default_factory=list, max_length=20)


class BoardroomRequest(_ContextMixin):
    query: str = Field(min_length=1, max_length=500)
    active_advisors: list[AdvisorId] = Field(min_length=2, max_length=3)

    @model_validator(mode="after")
    def _unique(self) -> "BoardroomRequest":
        if len(set(self.active_advisors)) != len(self.active_advisors):
            raise ValueError("active_advisors must be unique")
        return self


class Perspective(BaseModel):
    advisor_id: AdvisorId
    name: str
    text: str
    cited_ids: list[str]
    rejected_count: int = 0


class BoardroomResponse(BaseModel):
    query: str
    perspectives: list[Perspective]
    consensus: Optional[Perspective] = None
    mode: Literal["llm", "template"]
