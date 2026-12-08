"""Pure data models for the deterministic reconstruction pipeline.

These mirror the on-device Dart models (lib/core/models). The pipeline is a pure
function of its input signals: no clocks, no randomness, no network.
"""
from __future__ import annotations

from dataclasses import dataclass, field
from typing import Any, Optional


@dataclass
class Sig:
    """A normalized signal with *aligned* time values."""

    id: str
    source: str
    kind: str
    t_start: int
    t_end: int
    t_sigma_s: float
    lat: Optional[float] = None
    lon: Optional[float] = None
    loc_sigma_m: Optional[float] = None
    text: str = ""
    payload: dict[str, Any] = field(default_factory=dict)
    embedding: Optional[list[float]] = None

    @property
    def has_geo(self) -> bool:
        return self.lat is not None and self.lon is not None


@dataclass
class Link:
    signal_id: str
    role: str  # anchor | support | context | weak
    weight: float


@dataclass
class Ev:
    id: str
    label: str
    kind: str
    t_start: int
    t_end: int
    status: str = "observed"  # observed | planned | contested | user_confirmed | user_rejected
    user_state: Optional[str] = None  # confirmed | dismissed | edited | None
    parent_id: Optional[str] = None
    place_name: Optional[str] = None
    lat: Optional[float] = None
    lon: Optional[float] = None
    confidence: float = 0.0
    links: list[Link] = field(default_factory=list)
    embedding: Optional[list[float]] = None
    tokens: set[str] = field(default_factory=set)
    primary_app: Optional[str] = None
    calendar_signal_id: Optional[str] = None
    is_planned: bool = False
    anchor_ids: list[str] = field(default_factory=list)


@dataclass
class Inf:
    id: str
    event_id: str
    kind: str  # gap_fill | unattended_intent | causal_sequence
    statement: str
    rule_id: str
    premise_signal_ids: list[str]
    premise_event_ids: list[str]
    confidence: float
    status: str  # inferred | user_confirmed | user_rejected
    t_start: int = 0
    t_end: int = 0


@dataclass
class Contra:
    id: str
    event_id: str
    type: str  # temporal | spatial | existence | attribution | sequence
    claim_a: dict[str, Any]
    claim_b: dict[str, Any]
    severity: float
    resolution: Optional[str] = None  # prefer_a | prefer_b | kept_both | user_resolved
    resolved_by: Optional[str] = None  # rule | user
    note: str = ""

    @property
    def is_open(self) -> bool:
        """Open = still contributes to the confidence penalty."""
        return self.resolution in (None, "kept_both")


@dataclass
class PipelineResult:
    signals: list[Sig]
    events: list[Ev]
    inferences: list[Inf]
    contradictions: list[Contra]
    unclustered: list[str]
