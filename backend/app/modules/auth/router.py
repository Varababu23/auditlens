import ipaddress
from typing import Optional

from fastapi import APIRouter, Cookie, Depends, HTTPException, Request, Response, status

from app.core import db
from app.core.config import get_settings
from app.core.deps import CurrentUser, get_current_user
from app.modules.auth import service
from app.core import links
from app.modules.auth.schemas import CodeIn, LinkIn, LinkUseIn, LoginIn, MfaLoginIn, MfaOffIn, MfaTokenIn, PasswordIn
from app.modules.users import service as users_service

router = APIRouter(prefix="/auth", tags=["auth"])
COOKIE = "refresh_token"


def _set_cookie(resp: Response, token: str) -> None:
    s = get_settings()
    resp.set_cookie(COOKIE, token, httponly=True, secure=s.cookie_secure, samesite="lax",
                    max_age=s.refresh_token_days * 86400, path="/api/v1/auth")


def _ip(request: Request) -> Optional[str]:
    ip = request.client.host if request.client else None
    try:
        ipaddress.ip_address(ip or "")
    except ValueError:
        ip = None  # inet column only accepts real IPs
    return ip


def _answer(response: Response, out: dict) -> dict:
    """A finished login sets the refresh cookie; the refresh token itself never goes into the answer."""
    if "refresh" in out:
        _set_cookie(response, out.pop("refresh"))
    return out


@router.post("/login")
def login(body: LoginIn, request: Request, response: Response):
    with db.tx() as conn:
        out = service.login(conn, body.email, body.password, _ip(request), request.headers.get("user-agent"))
    return _answer(response, out)


@router.post("/login/mfa")
def login_mfa(body: MfaLoginIn, request: Request, response: Response):
    """Step 2 of the login: the 6-digit code from the app, or a recovery code."""
    with db.tx() as conn:
        out = service.login_code(conn, body.mfa_token, body.code, _ip(request), request.headers.get("user-agent"))
    return _answer(response, out)


@router.post("/login/mfa-setup")
def login_mfa_setup(body: MfaTokenIn):
    """For someone who must use two-step login and has not set it up: a new setup key for the authenticator app."""
    with db.tx() as conn:
        return service.login_setup_start(conn, body.mfa_token)


@router.post("/login/mfa-setup/confirm")
def login_mfa_setup_confirm(body: MfaLoginIn, request: Request, response: Response):
    with db.tx() as conn:
        out = service.login_setup_confirm(conn, body.mfa_token, body.code, _ip(request), request.headers.get("user-agent"))
    return _answer(response, out)


@router.post("/link/check")
def link_check(body: LinkIn):
    """Who an activation or password-reset link is for (shown on the page before the new password is typed)."""
    with db.tx() as conn:
        return links.check(conn, body.token)


@router.post("/link/use", status_code=204)
def link_use(body: LinkUseIn):
    with db.tx() as conn:
        links.use(conn, body.token, body.new_password)


@router.get("/mfa")
def my_mfa(actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.my_mfa(conn, actor)


@router.post("/mfa/setup")
def my_mfa_setup(actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.my_mfa_start(conn, actor)


@router.post("/mfa/confirm")
def my_mfa_confirm(body: CodeIn, actor: CurrentUser = Depends(get_current_user), refresh_token: Optional[str] = Cookie(default=None)):
    with db.tx() as conn:
        return service.my_mfa_confirm(conn, actor, body.code, refresh_token)


@router.post("/mfa/off", status_code=204)
def my_mfa_off(body: MfaOffIn, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        service.my_mfa_off(conn, actor, body.password, body.code)


@router.post("/mfa/recovery-codes")
def my_recovery_codes(body: CodeIn, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return {"recovery_codes": service.my_recovery_codes(conn, actor, body.code)}


@router.post("/refresh")
def refresh(response: Response, refresh_token: Optional[str] = Cookie(default=None)):
    with db.tx() as conn:
        access, new = service.refresh(conn, refresh_token)
    _set_cookie(response, new)
    return {"access_token": access}


@router.post("/logout")
def logout(response: Response, refresh_token: Optional[str] = Cookie(default=None)):
    with db.tx() as conn:
        service.logout(conn, refresh_token)
    response.delete_cookie(COOKIE, path="/api/v1/auth")
    return {"message": "Logged out"}


@router.get("/me")
def me(actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return {**users_service.get_user(conn, actor.tenant_id, actor.id), "two_step": service.my_mfa(conn, actor)}


@router.post("/change-password", status_code=204)
def change_password(body: PasswordIn, actor: CurrentUser = Depends(get_current_user), refresh_token: Optional[str] = Cookie(default=None)):
    with db.tx() as conn:
        service.change_password(conn, actor.id, body.current_password, body.new_password, refresh_token)


@router.post("/seed-demo")
def seed_demo():
    if not get_settings().is_dev:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Demo seeding is disabled outside development")
    with db.tx() as conn:
        if conn.execute("SELECT 1 FROM core_schema.users LIMIT 1").fetchone():  # only ever in an empty database
            return {"message": "Demo users already exist", "users": []}
        users = service.seed_demo(conn)
    return {"message": "Demo users created" if users else "Demo users already exist", "users": users}
