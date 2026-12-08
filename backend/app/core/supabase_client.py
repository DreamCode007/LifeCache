"""Thin PostgREST client. The caller's JWT is forwarded so Row-Level Security does the isolation."""
from __future__ import annotations

import logging
from typing import Any, Optional

import httpx
from fastapi import HTTPException

from ..config import Settings

log = logging.getLogger("lifecache.supabase")


class SupabaseRest:
    def __init__(self, settings: Settings, http: httpx.AsyncClient) -> None:
        self._s = settings
        self._http = http

    @property
    def configured(self) -> bool:
        return bool(self._s.supabase_url and self._s.supabase_anon_key)

    def _headers(self, token: str, prefer: Optional[str] = None) -> dict[str, str]:
        h = {
            "apikey": self._s.supabase_anon_key,
            "Authorization": f"Bearer {token}",
            "Content-Type": "application/json",
        }
        if prefer:
            h["Prefer"] = prefer
        return h

    def _url(self, table: str) -> str:
        return f"{self._s.supabase_url.rstrip('/')}/rest/v1/{table}"

    def _require(self) -> None:
        if not self.configured:
            raise HTTPException(status_code=503, detail="cloud sync is not configured on this server")

    @staticmethod
    def _fail(resp: httpx.Response, action: str) -> None:
        log.warning("supabase %s failed with status %s", action, resp.status_code)
        raise HTTPException(status_code=502, detail="cloud storage request failed")

    async def upsert(self, table: str, rows: list[dict[str, Any]], token: str, on_conflict: str) -> int:
        self._require()
        if not rows:
            return 0
        try:
            resp = await self._http.post(
                self._url(table),
                params={"on_conflict": on_conflict},
                headers=self._headers(token, "resolution=merge-duplicates,return=minimal"),
                json=rows,
                timeout=30.0,
            )
        except httpx.TransportError as exc:
            raise HTTPException(status_code=502, detail="cloud storage is unreachable") from exc
        if resp.status_code >= 300:
            self._fail(resp, f"upsert {table}")
        return len(rows)

    async def delete(self, table: str, filters: dict[str, str], token: str) -> None:
        self._require()
        if not filters:
            raise ValueError("refusing to delete without a filter")
        try:
            resp = await self._http.delete(
                self._url(table), params=filters, headers=self._headers(token, "return=minimal"), timeout=30.0
            )
        except httpx.TransportError as exc:
            raise HTTPException(status_code=502, detail="cloud storage is unreachable") from exc
        if resp.status_code >= 300:
            self._fail(resp, f"delete {table}")

    async def select(self, table: str, params: dict[str, str], token: str) -> list[dict[str, Any]]:
        self._require()
        try:
            resp = await self._http.get(self._url(table), params=params, headers=self._headers(token), timeout=20.0)
        except httpx.TransportError as exc:
            raise HTTPException(status_code=502, detail="cloud storage is unreachable") from exc
        if resp.status_code >= 300:
            self._fail(resp, f"select {table}")
        data = resp.json()
        return data if isinstance(data, list) else []
