"""Resolve the evidence nodes an advisor/boardroom request is grounded on."""
from __future__ import annotations

from ..core.supabase_client import SupabaseRest
from ..dependencies import AuthUser
from ..pipeline.util import fmt_hhmm
from ..schemas.advisors import _ContextMixin
from ..schemas.query import GroundedNode

_STATUS = {
    "observed": "observed",
    "inferred": "inferred",
    "contested": "contested",
    "planned": "planned",
    "user_confirmed": "self_reported",
}


async def resolve_nodes(body: _ContextMixin, user: AuthUser, sb: SupabaseRest) -> list[GroundedNode]:
    """Prefer inline nodes; otherwise load the user's own events from Supabase (RLS enforced)."""
    if body.context_nodes:
        return list(body.context_nodes)
    if not body.context_event_ids or not sb.configured:
        return []
    rows = await sb.select(
        "events",
        {
            "select": "id,label,kind,t_start,confidence,status",
            "id": f"in.({','.join(body.context_event_ids)})",
            "status": "neq.user_rejected",
        },
        user.token,
    )
    nodes: list[GroundedNode] = []
    for r in rows:
        try:
            nodes.append(
                GroundedNode(
                    id=r["id"],
                    label=str(r["label"])[:400],
                    time=fmt_hhmm(int(r["t_start"]), body.tz_offset_min),
                    status=_STATUS.get(r.get("status", "observed"), "observed"),  # type: ignore[arg-type]
                    conf=float(r["confidence"]),
                    kind="event",
                )
            )
        except (KeyError, ValueError, TypeError):
            continue
    nodes.sort(key=lambda n: (n.time or "", n.id))
    return nodes


def node_maps(nodes: list[GroundedNode]) -> tuple[set[str], dict[str, str]]:
    valid: set[str] = set()
    status: dict[str, str] = {}
    for n in nodes:
        valid |= n.all_ids()
        status[n.id] = "inferred" if n.status == "inferred" else ("contested" if n.status == "contested" else n.status)
    return valid, status
