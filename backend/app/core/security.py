import hashlib
import secrets
from datetime import datetime, timedelta, timezone
from typing import Any, Dict

import bcrypt
import jwt

from app.core.config import get_settings


def hash_password(plain: str) -> str:
    return bcrypt.hashpw(plain.encode("utf-8"), bcrypt.gensalt()).decode("utf-8")


def verify_password(plain: str, hashed: str) -> bool:
    try:
        return bcrypt.checkpw(plain.encode("utf-8"), hashed.encode("utf-8"))
    except ValueError:
        return False


def create_access_token(user_id: str, tenant_id: str, role: str, mfa: bool = False) -> str:
    """mfa = the person passed the two-step login in this session (required for the platform owner and Super Admins)."""
    s = get_settings()
    now = datetime.now(timezone.utc)
    payload = {
        "sub": str(user_id),
        "tid": str(tenant_id),
        "role": role,
        "mfa": mfa,
        "iat": now,
        "exp": now + timedelta(minutes=s.access_token_minutes),
        "typ": "access",
    }
    return jwt.encode(payload, s.jwt_secret, algorithm="HS256")


def create_mfa_token(user_id: str, tenant_id: str, step: str) -> str:
    """Proof that the password was right, valid 5 minutes, good only for the code step ("verify") or the set-up ("setup")."""
    s = get_settings()
    now = datetime.now(timezone.utc)
    return jwt.encode({"sub": str(user_id), "tid": str(tenant_id), "step": step, "iat": now, "exp": now + timedelta(minutes=5), "typ": "mfa_pending"},
                      s.jwt_secret, algorithm="HS256")


def decode_mfa_token(token: str, step: str) -> Dict[str, Any]:
    payload = jwt.decode(token, get_settings().jwt_secret, algorithms=["HS256"])
    if payload.get("typ") != "mfa_pending" or payload.get("step") != step:
        raise jwt.InvalidTokenError("wrong token type")
    return payload


def decode_access_token(token: str) -> Dict[str, Any]:
    payload = jwt.decode(token, get_settings().jwt_secret, algorithms=["HS256"])
    if payload.get("typ") != "access":
        raise jwt.InvalidTokenError("wrong token type")
    return payload


def new_refresh_token() -> str:
    return secrets.token_urlsafe(48)


def hash_token(token: str) -> str:
    """SHA-256 hex digest. Only the hash is ever stored (never the raw refresh token)."""
    return hashlib.sha256(token.encode("utf-8")).hexdigest()
