"""Experience-graph payloads for batch sync (mirror of the on-device SQLCipher schema)."""
from __future__ import annotations

import re
from typing import Any, Literal, Optional

from pydantic import BaseModel, Field, field_validator, model_validator

_ID = re.compile(r"^[A-Za-z0-9_\-:.]{1,80}$")


def _vid(v: str) -> str:
    if not _ID.match(v):
        raise ValueError("invalid id")
    return v


class SignalIn(BaseModel):
    id: str
    source: str = Field(max_length=32)
    kind: str = Field(max_length=32)
    t_start: int
    t_end: int
    t_sigma_s: float = Field(ge=0)
    lat: Optional[float] = Field(default=None, ge=-90, le=90)
    lon: Optional[float] = Field(default=None, ge=-180, le=180)
    loc_sigma_m: Optional[float] = Field(default=None, ge=0)
    text_content: Optional[str] = Field(default=None, max_length=5000)
    payload_json: Optional[dict[str, Any]] = None
    uri: Optional[str] = None  # accepted for client convenience, never stored in the cloud
    content_hash: str = Field(min_length=8, max_length=128)
    embedding: Optional[list[float]] = None
    ingested_at: int

    _v_id = field_validator("id")(_vid)

    @field_validator("embedding")
    @classmethod
    def _dim(cls, v: Optional[list[float]]) -> Optional[list[float]]:
        if v is not None and len(v) != 384:
            raise ValueError("embedding must have 384 dimensions")
        return v


class EventIn(BaseModel):
    id: str
    label: str = Field(max_length=400)
    kind: str = Field(max_length=32)
    t_start: int
    t_end: int
    place_id: Optional[str] = None
    confidence: float = Field(ge=0, le=1)
    status: Literal["observed", "inferred", "contested", "user_confirmed", "user_rejected", "planned"]
    user_state: Optional[str] = None
    parent_id: Optional[str] = None
    updated_at: int

    _v_id = field_validator("id")(_vid)


class EvidenceLinkIn(BaseModel):
    event_id: str
    signal_id: str
    role: Literal["anchor", "support", "context", "weak"]
    weight: float = Field(ge=0, le=1)

    _v_e = field_validator("event_id")(_vid)
    _v_s = field_validator("signal_id")(_vid)


class InferenceIn(BaseModel):
    id: str
    event_id: str
    kind: str = Field(max_length=32)
    statement: str = Field(max_length=500)
    rule_id: str = Field(max_length=32)
    premise_signal_ids: list[str]
    premise_event_ids: list[str]
    confidence: float = Field(ge=0, le=1)
    status: Literal["inferred", "user_confirmed", "user_rejected"]
    t_start: int = 0
    t_end: int = 0

    _v_id = field_validator("id")(_vid)

    @model_validator(mode="after")
    def _ledger_rules(self) -> "InferenceIn":
        if not self.premise_signal_ids and not self.premise_event_ids:
            raise ValueError("an inference must cite at least one premise")
        if self.status == "inferred" and self.confidence > 0.65:
            raise ValueError("inferred confidence is capped at 0.65 until the user confirms")
        return self


class ContradictionIn(BaseModel):
    id: str
    event_id: str
    type: Literal["temporal", "spatial", "existence", "attribution", "sequence"]
    claim_a: dict[str, Any]
    claim_b: dict[str, Any]
    severity: float = Field(ge=0, le=1)
    resolution: Optional[str] = None
    resolved_by: Optional[str] = None
    note: Optional[str] = Field(default=None, max_length=1000)

    _v_id = field_validator("id")(_vid)


class MemoryFactIn(BaseModel):
    id: str
    subject: str = Field(max_length=100)
    predicate: str = Field(max_length=100)
    object: str = Field(max_length=300)
    confidence: float = Field(ge=0, le=1)
    provenance_event_ids: list[str]
    user_confirmed: int = Field(default=0, ge=-1, le=1)
    updated_at: int

    _v_id = field_validator("id")(_vid)


class SyncBatch(BaseModel):
    signals: list[SignalIn] = Field(default_factory=list)
    events: list[EventIn] = Field(default_factory=list)
    evidence_links: list[EvidenceLinkIn] = Field(default_factory=list)
    inferences: list[InferenceIn] = Field(default_factory=list)
    contradictions: list[ContradictionIn] = Field(default_factory=list)
    memory_facts: list[MemoryFactIn] = Field(default_factory=list)


class SyncResult(BaseModel):
    signals: int = 0
    events: int = 0
    evidence_links: int = 0
    inferences: int = 0
    contradictions: int = 0
    memory_facts: int = 0


class ForgetRequest(BaseModel):
    event_ids: list[str] = Field(default_factory=list, max_length=100)
    signal_ids: list[str] = Field(default_factory=list, max_length=500)

    @field_validator("event_ids", "signal_ids")
    @classmethod
    def _ids(cls, v: list[str]) -> list[str]:
        return [_vid(i) for i in v]
