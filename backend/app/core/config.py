from functools import lru_cache
from typing import List, Optional

from pydantic import SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    env: str = "development"
    database_url: str
    jwt_secret: str
    access_token_minutes: int = 30
    refresh_token_days: int = 7
    cookie_secure: bool = False
    cors_origins: str = "http://localhost:5173"
    aws_region: Optional[str] = None
    aws_storage_bucket_name: Optional[str] = None
    # Optional: leave empty to use the standard AWS chain (`aws configure`, or an IAM role on a server).
    aws_access_key_id: Optional[SecretStr] = None
    aws_secret_access_key: Optional[SecretStr] = None
    # Two-step login (authenticator codes). Off for now (owner's decision, 12 Dec 2026): login asks for the password only.
    # To switch it on later, add TWO_STEP_LOGIN=true to backend/.env and restart the API. The code and table stay.
    two_step_login: bool = False
    portal_secret_key: Optional[SecretStr] = None  # locks saved portal passwords (scripts/make_portal_key.py)
    s3_endpoint_url: Optional[str] = None  # only for a local S3 stand-in (tests)
    storage_jobs_enabled: bool = True
    parquet_export_interval_seconds: int = 300
    storage_cleanup_interval_seconds: int = 3600
    abandoned_upload_hours: int = 24
    # WhatsApp Business Platform (Cloud API). Empty = only the test channel works. See docs/AuditLens_Communication_Module_2026-12-12.md
    whatsapp_token: Optional[SecretStr] = None
    whatsapp_phone_number_id: Optional[str] = None
    whatsapp_app_secret: Optional[SecretStr] = None    # checks that a webhook call really comes from Meta
    whatsapp_verify_token: Optional[SecretStr] = None  # the word you type in Meta's webhook setup
    whatsapp_api_version: str = "v20.0"
    # Gmail API (OAuth 2.0 of the firm's mailbox). Empty = only the test channel works.
    gmail_client_id: Optional[str] = None
    gmail_client_secret: Optional[SecretStr] = None
    gmail_refresh_token: Optional[SecretStr] = None
    gmail_sender: Optional[str] = None

    @property
    def cors_list(self) -> List[str]:
        return [o.strip() for o in self.cors_origins.split(",") if o.strip()]

    @property
    def is_dev(self) -> bool:
        return self.env == "development"


@lru_cache
def get_settings() -> Settings:
    s = Settings()
    if not s.is_dev and (len(s.jwt_secret) < 32 or s.jwt_secret.startswith("replace")):
        raise RuntimeError("JWT_SECRET must be a strong secret (>=32 chars) outside development")
    return s
