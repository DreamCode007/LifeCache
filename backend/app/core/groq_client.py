"""Async Groq (OpenAI-compatible) client with retry and streaming."""
from __future__ import annotations

import asyncio
import json
import logging
from typing import AsyncIterator, Optional

import httpx

from ..config import Settings

log = logging.getLogger("lifecache.groq")
_RETRY_STATUS = {429, 500, 502, 503, 504}


class LLMUnavailable(Exception):
    """The LLM is not configured or failed after retries."""


class GroqClient:
    def __init__(self, settings: Settings, http: httpx.AsyncClient) -> None:
        self._s = settings
        self._http = http

    @property
    def available(self) -> bool:
        return bool(self._s.groq_api_key)

    def _headers(self) -> dict[str, str]:
        return {"Authorization": f"Bearer {self._s.groq_api_key}", "Content-Type": "application/json"}

    def _body(self, messages: list[dict[str, str]], model: Optional[str], temperature: float, max_tokens: int, stream: bool) -> dict:
        return {
            "model": model or self._s.groq_model_primary,
            "messages": messages,
            "temperature": temperature,
            "max_tokens": max_tokens,
            "stream": stream,
        }

    @staticmethod
    def _delay(attempt: int, resp: Optional[httpx.Response]) -> float:
        if resp is not None:
            ra = resp.headers.get("retry-after")
            if ra:
                try:
                    return min(float(ra), 10.0)
                except ValueError:
                    pass
        return min(2.0 ** attempt, 8.0)

    async def chat(
        self,
        messages: list[dict[str, str]],
        *,
        model: Optional[str] = None,
        temperature: float = 0.2,
        max_tokens: int = 700,
    ) -> str:
        if not self.available:
            raise LLMUnavailable("GROQ_API_KEY is not configured")
        url = f"{self._s.groq_base_url}/chat/completions"
        last: Optional[Exception] = None
        for attempt in range(self._s.groq_max_retries):
            resp: Optional[httpx.Response] = None
            try:
                resp = await self._http.post(
                    url,
                    headers=self._headers(),
                    json=self._body(messages, model, temperature, max_tokens, False),
                    timeout=self._s.groq_timeout_s,
                )
                if resp.status_code in _RETRY_STATUS:
                    last = LLMUnavailable(f"upstream status {resp.status_code}")
                elif resp.status_code >= 400:
                    raise LLMUnavailable(f"upstream status {resp.status_code}")
                else:
                    data = resp.json()
                    return str(data["choices"][0]["message"]["content"] or "")
            except (httpx.TransportError, KeyError, IndexError, ValueError) as exc:
                last = exc
            if attempt < self._s.groq_max_retries - 1:
                await asyncio.sleep(self._delay(attempt, resp))
        log.warning("groq chat failed: %s", type(last).__name__)
        raise LLMUnavailable("the language model is temporarily unavailable")

    async def stream(
        self,
        messages: list[dict[str, str]],
        *,
        model: Optional[str] = None,
        temperature: float = 0.3,
        max_tokens: int = 700,
    ) -> AsyncIterator[str]:
        """Yield content deltas. Retries only happen before the first byte is received."""
        if not self.available:
            raise LLMUnavailable("GROQ_API_KEY is not configured")
        url = f"{self._s.groq_base_url}/chat/completions"
        for attempt in range(self._s.groq_max_retries):
            started = False
            try:
                async with self._http.stream(
                    "POST",
                    url,
                    headers=self._headers(),
                    json=self._body(messages, model, temperature, max_tokens, True),
                    timeout=self._s.groq_timeout_s,
                ) as resp:
                    if resp.status_code in _RETRY_STATUS:
                        if attempt < self._s.groq_max_retries - 1:
                            await asyncio.sleep(self._delay(attempt, resp))
                            continue
                        raise LLMUnavailable(f"upstream status {resp.status_code}")
                    if resp.status_code >= 400:
                        raise LLMUnavailable(f"upstream status {resp.status_code}")
                    async for line in resp.aiter_lines():
                        if not line.startswith("data:"):
                            continue
                        chunk = line[5:].strip()
                        if chunk == "[DONE]":
                            return
                        try:
                            delta = json.loads(chunk)["choices"][0]["delta"].get("content")
                        except (ValueError, KeyError, IndexError):
                            continue
                        if delta:
                            started = True
                            yield delta
                    return
            except httpx.TransportError as exc:
                if started or attempt >= self._s.groq_max_retries - 1:
                    log.warning("groq stream failed: %s", type(exc).__name__)
                    raise LLMUnavailable("the language model is temporarily unavailable") from exc
                await asyncio.sleep(self._delay(attempt, None))
