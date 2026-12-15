from dataclasses import dataclass
from typing import Callable
from uuid import UUID

import jwt
from fastapi import Depends, HTTPException, Request, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from app.core import db, mfa
from app.core.security import decode_access_token

_bearer = HTTPBearer(auto_error=False)


@dataclass
class CurrentUser:
    id: UUID
    tenant_id: UUID
    role: str
    email: str
    full_name: str


def get_current_user(request: Request, cred: HTTPAuthorizationCredentials = Depends(_bearer)) -> CurrentUser:
    if cred is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Not authenticated")
    try:
        payload = decode_access_token(cred.credentials)
    except jwt.PyJWTError:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Invalid or expired token")
    with db.tx() as conn:
        row = conn.execute(
            """SELECT u.user_id, u.tenant_id, u.email, u.full_name, r.role_code
                 FROM core_schema.users u JOIN core_schema.roles r ON r.role_id = u.role_id
                 JOIN core_schema.tenants t ON t.tenant_id = u.tenant_id AND t.is_active AND NOT t.is_deleted  -- a switched-off firm is out at once
                WHERE u.user_id = %s AND u.tenant_id = %s AND u.is_active AND NOT u.is_deleted""",
            (payload["sub"], payload["tid"]),
        ).fetchone()
    if row is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "User not found or inactive")
    if mfa.required(row["role_code"]) and not payload.get("mfa"):  # a session from before two-step login was required ends here
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Two-step login is required. Please sign in again.")
    # the platform owner manages firms, but never opens the clients, files or messages inside a firm
    if row["role_code"] == "platform_owner" and not request.url.path.startswith(("/api/v1/platform/", "/api/v1/auth/")):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "The platform owner works only in the Platform screens")
    return CurrentUser(row["user_id"], row["tenant_id"], row["role_code"], row["email"], row["full_name"])


def require_roles(*roles: str) -> Callable[[CurrentUser], CurrentUser]:
    def checker(user: CurrentUser = Depends(get_current_user)) -> CurrentUser:
        if user.role not in roles:
            raise HTTPException(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
        return user

    return checker


def may_open(conn, user_id: UUID, screen: str) -> bool:
    """False when the right to open this screen was taken away from the person (User Management > Permissions)."""
    return conn.execute("SELECT 1 FROM core_schema.user_permissions WHERE user_id = %s AND screen = %s AND NOT is_deleted AND NOT can_view", (user_id, screen)).fetchone() is None


def may_do(conn, user: CurrentUser, screen: str, action: str) -> bool:
    """False when User Management > Permissions took this right away (action: create, edit or delete). The super admin keeps every right."""
    assert action in ("create", "edit", "delete")
    return user.role == "super_admin" or conn.execute(
        f"SELECT 1 FROM core_schema.user_permissions WHERE user_id = %s AND screen = %s AND NOT is_deleted AND NOT can_{action}", (user.id, screen)).fetchone() is None


def require_right(conn, user: CurrentUser, screen: str, action: str) -> None:
    if not may_do(conn, user, screen, action):
        words = {"create": "add", "edit": "change", "delete": "delete"}[action]
        raise HTTPException(status.HTTP_403_FORBIDDEN, f"You do not have the right to {words} in {screen.capitalize()} (User Management > Permissions)")


def require_screen(screen: str) -> Callable[[CurrentUser], CurrentUser]:
    def checker(user: CurrentUser = Depends(get_current_user)) -> CurrentUser:
        with db.tx() as conn:
            if not may_open(conn, user.id, screen):
                raise HTTPException(status.HTTP_403_FORBIDDEN, "You do not have permission to open this screen")
        return user

    return checker


STAFF = ("super_admin", "admin", "article")
