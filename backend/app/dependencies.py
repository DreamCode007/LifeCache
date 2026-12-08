"""Authentication (Supabase JWT), rate limiting and shared clients."""
from __future__ import annotations

import time
from dataclasses import dataclass
from typing import Any, Optional

import httpx
from fastapi import Depends, HTTPException, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from jose import JWTError, jwk, jwt

from .config import Settings, get_settings
from .core.groq_client import GroqClient
from .core.supabase_client import SupabaseRest

_bearer = HTTPBearer(auto_error=False)
_JWKS_TTL_S = 600.0
DEV_USER_ID = "00000000-0000-0000-0000-000000000000"


@dataclass(frozen=True)
class AuthUser:
    id: str
    email: Optional[str]
    token: str


def get_groq(request: Request) -> GroqClient:
    return request.app.state.groq


def get_supabase(request: Request) -> SupabaseRest:
    return request.app.state.supabase


async def _jwks(request: Request, settings: Settings) -> list[dict[str, Any]]:
    cache = getattr(request.app.state, "jwks_cache", None)
    now = time.monotonic()
    if cache and now - cache[0] < _JWKS_TTL_S:
        return cache[1]
    try:
        resp = await request.app.state.http.get(settings.supabase_jwks_url, timeout=10.0)
        resp.raise_for_status()
        keys = resp.json().get("keys", [])
    except (httpx.HTTPError, ValueError) as exc:
        raise HTTPException(status_code=503, detail="authentication keys are unavailable") from exc
    request.app.state.jwks_cache = (now, keys)
    return keys


async def current_user(
    request: Request,
    creds: Optional[HTTPAuthorizationCredentials] = Depends(_bearer),
    settings: Settings = Depends(get_settings),
) -> AuthUser:
    if settings.auth_disabled:
        user = AuthUser(id=DEV_USER_ID, email=None, token=creds.credentials if creds else "")
    else:
        if creds is None or not creds.credentials:
            raise HTTPException(status_code=401, detail="missing bearer token", headers={"WWW-Authenticate": "Bearer"})
        token = creds.credentials
        try:
            header = jwt.get_unverified_header(token)
            alg = header.get("alg", "")
            if alg == "HS256":
                if not settings.supabase_jwt_secret:
                    raise HTTPException(status_code=503, detail="authentication is not configured")
                key: Any = settings.supabase_jwt_secret
            elif alg in ("RS256", "ES256"):
                if not settings.supabase_jwks_url:
                    raise HTTPException(status_code=503, detail="authentication is not configured")
                keys = await _jwks(request, settings)
                match = next((k for k in keys if k.get("kid") == header.get("kid")), None)
                if match is None:
                    raise HTTPException(status_code=401, detail="invalid token")
                key = jwk.construct(match, alg).to_pem().decode()
            else:
                raise HTTPException(status_code=401, detail="invalid token")
            claims = jwt.decode(token, key, algorithms=[alg], audience="authenticated")
        except JWTError as exc:
            raise HTTPException(status_code=401, detail="invalid token", headers={"WWW-Authenticate": "Bearer"}) from exc
        sub = claims.get("sub")
        if not isinstance(sub, str) or not sub:
            raise HTTPException(status_code=401, detail="invalid token")
        user = AuthUser(id=sub, email=claims.get("email"), token=token)
    if not request.app.state.limiter.allow(user.id):
        raise HTTPException(status_code=429, detail="rate limit exceeded", headers={"Retry-After": "60"})
    return user
