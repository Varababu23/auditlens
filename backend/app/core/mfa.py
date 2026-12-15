"""Two-step login (approval A3, 12 Dec 2026): 6-digit time-based codes (RFC 6238, the same as Google / Microsoft
Authenticator), built with the standard library only (no extra package).

* Switched on or off for the whole server with TWO_STEP_LOGIN in backend/.env (off for now). While off, login asks
  for the password only, nobody can set it up, and existing set-ups are kept for later.
* When on: required for the platform owner and every firm's Super Admin; anyone else may switch it on.
* Someone who must use it and has not set it up does so at the next login (nobody is locked out).
* The secret is stored encrypted with the server key PORTAL_SECRET_KEY (backend/.env); 10 one-time recovery codes are
  stored only as SHA-256. A code is never accepted twice (last_step).
"""
import base64
import hashlib
import hmac
import secrets
import struct
import time
from typing import Any, Dict, List, Optional, Tuple
from urllib.parse import quote

from cryptography.fernet import Fernet, InvalidToken
from fastapi import HTTPException, status

from app.core.config import get_settings

REQUIRED_ROLES = ("platform_owner", "super_admin")
ISSUER = "AuditLens"
STEP = 30
DIGITS = 6


def switched_on() -> bool:
    return get_settings().two_step_login


def required(role: str) -> bool:
    return switched_on() and role in REQUIRED_ROLES


def must_be_on() -> None:
    if not switched_on():
        raise HTTPException(status.HTTP_409_CONFLICT, "Two-step login is switched off on this server for now.")


def _fernet() -> Fernet:
    key = get_settings().portal_secret_key
    if key is None or not key.get_secret_value():
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "Two-step login cannot be set up: the server key PORTAL_SECRET_KEY is missing. Ask your administrator.")
    return Fernet(key.get_secret_value().encode())


def new_secret() -> str:
    return base64.b32encode(secrets.token_bytes(20)).decode()  # 160 bits, the usual size


def lock(secret: str) -> str:
    return _fernet().encrypt(secret.encode()).decode()


def unlock(token: str) -> str:
    try:
        return _fernet().decrypt(token.encode()).decode()
    except InvalidToken:
        raise HTTPException(status.HTTP_503_SERVICE_UNAVAILABLE, "The two-step login key on the server has changed. Ask your administrator to reset your two-step login.")


def code_at(secret: str, step: int) -> str:
    mac = hmac.new(base64.b32decode(secret), struct.pack(">Q", step), hashlib.sha1).digest()
    o = mac[-1] & 0x0F
    return str((struct.unpack(">I", mac[o:o + 4])[0] & 0x7FFFFFFF) % 10 ** DIGITS).zfill(DIGITS)


def check_code(secret: str, code: str, last_step: Optional[int], now: Optional[float] = None) -> Optional[int]:
    """The step of a valid code (one step of clock difference is allowed either way), or None. An old or reused code is refused."""
    code = "".join(c for c in (code or "") if c.isdigit())
    if len(code) != DIGITS:
        return None
    t = int((time.time() if now is None else now) // STEP)
    for step in (t, t - 1, t + 1):
        if (last_step is None or step > last_step) and hmac.compare_digest(code_at(secret, step), code):
            return step
    return None


def setup_uri(secret: str, email: str) -> str:
    label = quote(f"{ISSUER}:{email}", safe=":@")
    return f"otpauth://totp/{label}?secret={secret}&issuer={ISSUER}&algorithm=SHA1&digits={DIGITS}&period={STEP}"


def _norm_recovery(code: str) -> str:
    return "".join(c for c in (code or "").upper() if c.isalnum())


def new_recovery_codes() -> Tuple[List[str], List[str]]:
    """10 codes like 7KQ2-M9XD (shown once) and their hashes (stored)."""
    abc = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"  # no 0/O, 1/I
    codes = ["".join(secrets.choice(abc) for _ in range(8)) for _ in range(10)]
    return [f"{c[:4]}-{c[4:]}" for c in codes], [hashlib.sha256(c.encode()).hexdigest() for c in codes]


def recovery_hash(code: str) -> str:
    return hashlib.sha256(_norm_recovery(code).encode()).hexdigest()


def row(conn, user_id) -> Optional[Dict[str, Any]]:
    return conn.execute("SELECT * FROM core_schema.user_mfa WHERE user_id = %s FOR UPDATE", (user_id,)).fetchone()


def verify(conn, user_id, code: str) -> str:
    """Checks a 6-digit code or a recovery code for someone who has two-step login on. Returns 'code' or 'recovery'.
    A used recovery code is removed; the step of an accepted 6-digit code is remembered so it cannot be used again."""
    r = row(conn, user_id)
    if r is None or r["enabled_at"] is None:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Two-step login is not set up")
    step = check_code(unlock(r["secret_encrypted"]), code, r["last_step"])
    if step is not None:
        conn.execute("UPDATE core_schema.user_mfa SET last_step = %s, updated_at = now() WHERE user_id = %s", (step, user_id))
        return "code"
    h = recovery_hash(code)
    if len(_norm_recovery(code)) == 8 and h in r["recovery_hashes"]:
        conn.execute("UPDATE core_schema.user_mfa SET recovery_hashes = array_remove(recovery_hashes, %s), updated_at = now() WHERE user_id = %s", (h, user_id))
        return "recovery"
    return ""


def start(conn, tenant_id, user_id, email: str) -> Dict[str, str]:
    """A new secret, not yet active until a code from the app confirms it."""
    r = row(conn, user_id)
    if r is not None and r["enabled_at"] is not None:
        raise HTTPException(status.HTTP_409_CONFLICT, "Two-step login is already on")
    secret = new_secret()
    conn.execute("""INSERT INTO core_schema.user_mfa (tenant_id, user_id, secret_encrypted) VALUES (%s, %s, %s)
                    ON CONFLICT (user_id) DO UPDATE SET secret_encrypted = EXCLUDED.secret_encrypted, last_step = NULL, recovery_hashes = '{}', updated_at = now()""",
                 (tenant_id, user_id, lock(secret)))
    return {"secret": " ".join(secret[i:i + 4] for i in range(0, len(secret), 4)), "uri": setup_uri(secret, email)}


def confirm(conn, user_id, code: str) -> List[str]:
    """Switches two-step login on when the code from the app is right; returns the recovery codes (shown once)."""
    r = row(conn, user_id)
    if r is None:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "Start the set-up first")
    if r["enabled_at"] is not None:
        raise HTTPException(status.HTTP_409_CONFLICT, "Two-step login is already on")
    step = check_code(unlock(r["secret_encrypted"]), code, None)
    if step is None:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "The code is not correct. Check the time on your phone and try the newest code.")
    codes, hashes = new_recovery_codes()
    conn.execute("UPDATE core_schema.user_mfa SET enabled_at = now(), last_step = %s, recovery_hashes = %s, updated_at = now() WHERE user_id = %s",
                 (step, hashes, user_id))
    conn.execute("UPDATE core_schema.users SET mfa_enabled = true, updated_at = now() WHERE user_id = %s", (user_id,))
    return codes


def new_recovery(conn, user_id) -> List[str]:
    codes, hashes = new_recovery_codes()
    conn.execute("UPDATE core_schema.user_mfa SET recovery_hashes = %s, updated_at = now() WHERE user_id = %s", (hashes, user_id))
    return codes


def remove(conn, user_id) -> None:
    """Switches two-step login off (by the person, or a reset by the Super Admin / platform owner) and signs them out everywhere."""
    conn.execute("DELETE FROM core_schema.user_mfa WHERE user_id = %s", (user_id,))
    conn.execute("UPDATE core_schema.users SET mfa_enabled = false, updated_at = now() WHERE user_id = %s", (user_id,))
    conn.execute("UPDATE core_schema.user_sessions SET is_active = false, revoked_at = now() WHERE user_id = %s AND revoked_at IS NULL", (user_id,))


def status_of(conn, user_id, role: str) -> Dict[str, Any]:
    r = conn.execute("SELECT enabled_at, cardinality(recovery_hashes) AS left_ FROM core_schema.user_mfa WHERE user_id = %s", (user_id,)).fetchone()
    on = bool(r and r["enabled_at"])
    return {"switched_on": switched_on(), "enabled": on, "required": required(role), "recovery_codes_left": r["left_"] if on else 0, "enabled_at": r["enabled_at"] if on else None}
