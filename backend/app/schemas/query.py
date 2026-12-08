"""Grounded nodes and the Ask-engine request/response schemas."""
from __future__ import annotations

import re
from typing import Literal, Optional

from pydantic import BaseModel, Field, field_validator

_ID = re.compile(r"^[A-Za-z0-9_\-]{1,64}$")
NodeStatus = Literal["observed", "inferred", "self_reported", "contested", "planned"]


def _check_id(v: str) -> str:
    if not _ID.match(v):
        raise ValueError("ids may only contain letters, digits, underscore and dash (max 64)")
    return v


class GroundedNode(BaseModel):
    id: str
    label: str = Field(max_length=400)
    time: Optional[str] = Field(default=None, max_length=16)
    status: NodeStatus = "observed"
    conf: Optional[float] = Field(default=None, ge=0.0, le=1.0)
    kind: Optional[Literal["event", "signal", "inference"]] = None
    rule: Optional[str] = Field(default=None, max_length=32)
    conflict: Optional[str] = Field(default=None, max_length=300)
    evidence: list[str] = Field(default_factory=list, max_length=50)
    premises: list[str] = Field(default_factory=list, max_length=50)

    @field_validator("status", mode="before")
    @classmethod
    def _alias_status(cls, v: object) -> object:
        return "self_reported" if v == "user_confirmed" else v

    @field_validator("id")
    @classmethod
    def _valid_id(cls, v: str) -> str:
        return _check_id(v)

    @field_validator("evidence", "premises")
    @classmethod
    def _valid_ids(cls, v: list[str]) -> list[str]:
        return [_check_id(i) for i in v]

    def all_ids(self) -> set[str]:
        return {self.id, *self.evidence, *self.premises}


class TimeWindow(BaseModel):
    start: int
    end: int


class NarrateRequest(BaseModel):
    query: str = Field(min_length=1, max_length=500)
    time_window: Optional[TimeWindow] = None
    grounded_nodes: list[GroundedNode] = Field(max_length=200)


class NarrateResponse(BaseModel):
    narrative: str
    cited_ids: list[str]
    validation_status: Literal["passed", "filtered", "fallback", "template"]
    rejected_count: int = 0
    mode: Literal["llm", "template"]
