"""Guided sessions: morning prep, evening debrief, decision unpack."""
from __future__ import annotations

from fastapi import APIRouter, Depends

from ...core.sessions import run_turn
from ...dependencies import AuthUser, current_user
from ...schemas.sessions import SessionTurnRequest, SessionTurnResponse, SessionType

router = APIRouter(prefix="/sessions", tags=["sessions"])


@router.post("/{session_type}/turn", response_model=SessionTurnResponse)
async def session_turn(
    session_type: SessionType,
    body: SessionTurnRequest,
    _user: AuthUser = Depends(current_user),
) -> SessionTurnResponse:
    return run_turn(session_type, body)
