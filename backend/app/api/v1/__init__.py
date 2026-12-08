from fastapi import APIRouter

from . import advisors, boardroom, eval, query, sessions, sync

api_router = APIRouter(prefix="/api/v1")
for module in (advisors, boardroom, sessions, query, sync, eval):
    api_router.include_router(module.router)
