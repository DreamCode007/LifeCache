"""Environment-driven settings. Nothing secret has a default."""
from __future__ import annotations

from functools import lru_cache

from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_env: str = "production"  # production | development | test
    auth_mode: str = "jwt"  # jwt | disabled (only honoured when app_env != production)

    groq_api_key: str = ""
    groq_base_url: str = "https://api.groq.com/openai/v1"
    groq_model_primary: str = "llama-3.3-70b-versatile"
    groq_model_fast: str = "llama-3.1-8b-instant"
    groq_timeout_s: float = 45.0
    groq_max_retries: int = 3

    supabase_url: str = ""
    supabase_anon_key: str = ""
    supabase_jwt_secret: str = ""  # HS256 projects
    supabase_jwks_url: str = ""  # asymmetric-key projects (RS256 / ES256)

    cors_origins: str = ""  # comma separated; empty = no browser origins allowed
    rate_limit_per_minute: int = 60
    max_sync_rows: int = 500

    @property
    def cors_origin_list(self) -> list[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

    @property
    def auth_disabled(self) -> bool:
        return self.auth_mode == "disabled" and self.app_env != "production"

    def validate_for_startup(self) -> None:
        if self.auth_mode == "disabled" and self.app_env == "production":
            raise RuntimeError("AUTH_MODE=disabled is not allowed when APP_ENV=production")


@lru_cache
def get_settings() -> Settings:
    return Settings()
