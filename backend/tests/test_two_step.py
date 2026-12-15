"""A3 (12 Dec 2026): two-step login (6-digit codes) and one-time links to set a password."""
import time

import psycopg
import pytest

from tests.conftest import _TWO_STEP, sign_in

API = "/api/v1"


def code(email, step=0):
    from app.core import mfa
    return mfa.code_at(_TWO_STEP[email], int(time.time() // 30) + step)


def head(r):
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def sql(pg_env, q, *a):
    with psycopg.connect(pg_env, autocommit=True) as c:
        cur = c.execute(q, a)
        return cur.fetchall() if cur.description else None


@pytest.fixture(scope="module")
def owner(client):
    from app.core import db
    from scripts import platform_owner
    with db.tx() as conn:
        platform_owner.make(conn, "Two Step Owner", "owner2@platform.test", "Owner@12345")
    for code_, name in (("professional", "Professional"),):
        client.post(f"{API}/platform/plans", headers=head(sign_in(client, "owner2@platform.test", "Owner@12345")),
                    json={"code": code_, "name": name, "billing_cycle": "annual", "max_clients": 5, "max_users": 5, "storage_gb": 5, "price": 1})
    client.cookies.clear()
    return head(sign_in(client, "owner2@platform.test", "Owner@12345"))


@pytest.fixture(scope="module")
def lily(client, owner):
    """A firm made with no password typed by anyone: its Super Admin gets an activation link."""
    r = client.post(f"{API}/platform/firms", headers=owner, json={"code": "LILY", "name": "Lily & Co", "email": "office@lily.test", "mobile": "9822200011",
                                                                   "plan": "professional", "admin_name": "Lata Lily", "admin_email": "lata@lily.test"})
    assert r.status_code == 201, r.text
    return r.json()


def test_owner_needed_the_code_and_tokens_say_so(client, owner, pg_env):
    import jwt
    from app.core.config import get_settings
    assert jwt.decode(owner["Authorization"][7:], get_settings().jwt_secret, algorithms=["HS256"])["mfa"] is True
    row = sql(pg_env, """SELECT m.secret_encrypted, m.recovery_hashes, u.mfa_enabled FROM core_schema.user_mfa m JOIN core_schema.users u USING (user_id)
                          WHERE u.email = 'owner2@platform.test'""")[0]
    assert row[0].startswith("gAAAAA") and _TWO_STEP["owner2@platform.test"] not in row[0]   # stored encrypted, never plain
    assert len(row[1]) == 10 and all(len(h) == 64 for h in row[1]) and row[2] is True        # 10 recovery codes, hashes only


def test_activation_link_sets_the_first_password(client, lily, pg_env):
    link = lily["activation_link"]["link"]
    assert link.startswith("/activate#") and lily["activation_link"]["purpose"] == "activation"
    token = link.split("#", 1)[1]
    assert sql(pg_env, "SELECT count(*) FROM core_schema.user_invitations WHERE token_hash = %s", token) == [(0,)]  # only the hash is kept
    assert client.post(f"{API}/auth/login", json={"email": "lata@lily.test", "password": "anything123"}).status_code == 401  # no password yet
    info = client.post(f"{API}/auth/link/check", json={"token": token}).json()
    assert (info["purpose"], info["email"]) == ("activation", "lata@lily.test")
    assert client.post(f"{API}/auth/link/use", json={"token": token, "new_password": "short"}).status_code == 422
    assert client.post(f"{API}/auth/link/use", json={"token": token, "new_password": "Lata@12345"}).status_code == 204
    assert client.post(f"{API}/auth/link/use", json={"token": token, "new_password": "Other@12345"}).status_code == 404  # once only
    r = client.post(f"{API}/auth/login", json={"email": "lata@lily.test", "password": "Lata@12345"})
    assert r.json()["mfa"] == "setup" and "access_token" not in r.json()                   # a Super Admin must set up two-step login


def test_setup_step_and_wrong_codes(client, lily):
    r = client.post(f"{API}/auth/login", json={"email": "lata@lily.test", "password": "Lata@12345"})
    token = r.json()["mfa_token"]
    assert client.get(f"{API}/auth/me", headers={"Authorization": f"Bearer {token}"}).status_code == 401   # not a session
    assert client.post(f"{API}/auth/login/mfa", json={"mfa_token": token, "code": "123456"}).status_code == 401  # a set-up token is not a code token
    setup = client.post(f"{API}/auth/login/mfa-setup", json={"mfa_token": token}).json()
    assert setup["uri"].startswith("otpauth://totp/AuditLens:") and len(setup["secret"].replace(" ", "")) == 32
    _TWO_STEP["lata@lily.test"] = setup["secret"].replace(" ", "")
    assert client.post(f"{API}/auth/login/mfa-setup/confirm", json={"mfa_token": token, "code": "000000"}).status_code == 400
    r = client.post(f"{API}/auth/login/mfa-setup/confirm", json={"mfa_token": token, "code": code("lata@lily.test")})
    assert r.status_code == 200 and len(r.json()["recovery_codes"]) == 10
    me = client.get(f"{API}/auth/me", headers=head(r)).json()
    assert me["two_step"] == {**me["two_step"], "enabled": True, "required": True, "recovery_codes_left": 10}


def test_code_step_reuse_recovery_and_lockout(client, lily, pg_env):
    client.cookies.clear()
    email = "lata@lily.test"
    tok = lambda: client.post(f"{API}/auth/login", json={"email": email, "password": "Lata@12345"}).json()["mfa_token"]  # noqa: E731
    sql(pg_env, "UPDATE core_schema.user_mfa SET last_step = NULL WHERE user_id = (SELECT user_id FROM core_schema.users WHERE email = %s)", email)
    c = code(email)
    assert client.post(f"{API}/auth/login/mfa", json={"mfa_token": tok(), "code": c}).status_code == 200
    assert client.post(f"{API}/auth/login/mfa", json={"mfa_token": tok(), "code": c}).status_code == 401      # the same code twice
    # a recovery code works once
    from app.core import mfa
    shown, hashes = mfa.new_recovery_codes()
    sql(pg_env, "UPDATE core_schema.user_mfa SET recovery_hashes = %s WHERE user_id = (SELECT user_id FROM core_schema.users WHERE email = %s)", hashes, email)
    r = client.post(f"{API}/auth/login/mfa", json={"mfa_token": tok(), "code": shown[0].lower()})
    assert r.status_code == 200 and "9 recovery" in r.json()["notice"]
    assert client.post(f"{API}/auth/login/mfa", json={"mfa_token": tok(), "code": shown[0]}).status_code == 401
    # five wrong codes lock the account like five wrong passwords
    t = tok()
    for _ in range(5):
        client.post(f"{API}/auth/login/mfa", json={"mfa_token": t, "code": "000000"})
    assert client.post(f"{API}/auth/login", json={"email": email, "password": "Lata@12345"}).status_code == 423
    sql(pg_env, "UPDATE core_schema.users SET account_locked_until = NULL, failed_login_attempts = 0 WHERE email = %s", email)


def test_old_sessions_of_required_roles_end(client, lily, pg_env):
    """A token or refresh cookie made with the password only (as before A3) no longer works for a Super Admin."""
    from app.core import db
    from app.core.security import create_access_token
    from app.modules.auth import service
    uid, tid = sql(pg_env, "SELECT user_id, tenant_id FROM core_schema.users WHERE email = 'lata@lily.test'")[0]
    assert client.get(f"{API}/auth/me", headers={"Authorization": f"Bearer {create_access_token(uid, tid, 'super_admin')}"}).status_code == 401
    with db.tx() as conn:
        old = service._create_session(conn, tid, uid, None, "before A3")
        conn.execute("UPDATE core_schema.user_sessions SET login_at = now() - interval '1 day' WHERE refresh_token_hash = encode(sha256(%s::bytea), 'hex')", (old.encode(),))
    client.cookies.clear()
    client.cookies.set("refresh_token", old, path="/api/v1/auth")
    assert client.post(f"{API}/auth/refresh").status_code == 401
    client.cookies.clear()


def test_others_may_switch_it_on_and_off(client, sa, pg_env):
    from tests.conftest import _login
    art = _login(client, "article@auditlens.demo", "article@123")
    assert client.get(f"{API}/auth/mfa", headers=art).json() == {"switched_on": True, "enabled": False, "required": False, "recovery_codes_left": 0, "enabled_at": None}
    s = client.post(f"{API}/auth/mfa/setup", headers=art).json()
    _TWO_STEP["article@auditlens.demo"] = s["secret"].replace(" ", "")
    r = client.post(f"{API}/auth/mfa/confirm", headers=art, json={"code": code("article@auditlens.demo")})
    assert r.status_code == 200 and len(r.json()["recovery_codes"]) == 10
    assert client.post(f"{API}/auth/login", json={"email": "article@auditlens.demo", "password": "article@123"}).json()["mfa"] == "verify"
    art = head(sign_in(client, "article@auditlens.demo", "article@123"))
    sql(pg_env, "UPDATE core_schema.user_mfa SET last_step = NULL WHERE user_id = (SELECT user_id FROM core_schema.users WHERE email = 'article@auditlens.demo')")
    assert client.post(f"{API}/auth/mfa/off", headers=art, json={"password": "wrong", "code": code("article@auditlens.demo")}).status_code == 400
    sql(pg_env, "UPDATE core_schema.users SET failed_login_attempts = 0 WHERE email = 'article@auditlens.demo'")
    assert client.post(f"{API}/auth/mfa/off", headers=art, json={"password": "article@123", "code": code("article@auditlens.demo")}).status_code == 204
    assert "access_token" in client.post(f"{API}/auth/login", json={"email": "article@auditlens.demo", "password": "article@123"}).json()
    assert client.post(f"{API}/auth/mfa/off", headers=sa, json={"password": "super@123", "code": "000000"}).status_code == 403  # required role


def test_super_admin_resets_staff_and_owner_resets_super_admin(client, sa, owner, lily, pg_env):
    from tests.conftest import _login
    users = {u["email"]: u["id"] for u in client.get(f"{API}/users", headers=sa).json()}
    r = client.post(f"{API}/users/{users['article@auditlens.demo']}/password-link", headers=sa)
    assert r.status_code == 201 and r.json()["purpose"] == "password_reset"
    r2 = client.post(f"{API}/users/{users['article@auditlens.demo']}/password-link", headers=sa)
    assert client.post(f"{API}/auth/link/check", json={"token": r.json()["link"].split("#")[1]}).status_code == 404   # replaced by the newer link
    assert client.post(f"{API}/auth/link/check", json={"token": r2.json()["link"].split("#")[1]}).status_code == 200
    me_id = client.get(f"{API}/auth/me", headers=sa).json()["id"]
    assert client.post(f"{API}/users/{me_id}/reset-mfa", headers=sa).status_code == 400                         # not for oneself
    admin = _login(client, "admin@auditlens.demo", "admin@123")
    assert client.post(f"{API}/users/{users['article@auditlens.demo']}/password-link", headers=admin).status_code == 403
    # the owner resets a firm Super Admin's two-step login (lost phone); they set it up again at the next login
    lata = next(u["id"] for u in client.get(f"{API}/platform/firms/{lily['id']}/users", headers=owner).json() if u["email"] == "lata@lily.test")
    assert client.post(f"{API}/platform/users/{lata}/reset-mfa", headers=owner).status_code == 204
    assert client.post(f"{API}/auth/login", json={"email": "lata@lily.test", "password": "Lata@12345"}).json()["mfa"] == "setup"
    r = client.post(f"{API}/platform/users/{lata}/password-link", headers=owner)
    assert r.status_code == 201 and r.json()["purpose"] == "password_reset"
    assert {"two_step_login": "reset by the platform owner"}.items() <= next(
        a["details"] for a in client.get(f"{API}/platform/logs", headers=owner).json()["activity"] if (a["details"] or {}).get("two_step_login")).items()


def test_new_user_without_password_gets_a_link(client, sa):
    r = client.post(f"{API}/users", headers=sa, json={"email": "linked@auditlens.demo", "full_name": "Linked Person", "role": "article", "phone": "9877700001"})
    assert r.status_code == 201, r.text
    assert r.json()["activation_link"]["purpose"] == "activation" and "password" not in str(r.json()).lower().replace("password_", "")


def test_server_script_resets_the_owner(client, pg_env):
    from app.core import db
    from scripts import reset_mfa
    with db.tx() as conn:
        assert reset_mfa.reset(conn, "owner2@platform.test") == "reset"
        assert reset_mfa.reset(conn, "nobody@x.test").startswith("STOPPED")
    assert sql(pg_env, "SELECT count(*) FROM core_schema.user_mfa m JOIN core_schema.users u USING (user_id) WHERE u.email = 'owner2@platform.test'") == [(0,)]


def test_server_script_prints_a_password_link(client, pg_env):
    from app.core import db
    from scripts import password_link
    with db.tx() as conn:
        link = password_link.make(conn, "owner2@platform.test")
        assert password_link.make(conn, "nobody@x.test") == ""
    assert link.startswith("/activate#")
    assert client.post(f"{API}/auth/link/check", json={"token": link.split("#")[1]}).json()["purpose"] == "password_reset"


def test_switched_off_server_asks_for_the_password_only(client, owner, monkeypatch):
    """12 Dec 2026: two-step login is off for now (TWO_STEP_LOGIN unset). With the switch off the password alone signs in, old sessions keep working, and nobody can start a new set-up."""
    from app.core.config import get_settings
    monkeypatch.setattr(get_settings(), "two_step_login", False)
    client.cookies.clear()
    r = client.post(f"{API}/auth/login", json={"email": "owner2@platform.test", "password": "Owner@12345"})
    assert r.status_code == 200 and "mfa" not in r.json() and r.json()["access_token"], r.text
    me = {"Authorization": f"Bearer {r.json()['access_token']}"}
    assert client.get(f"{API}/platform/firms", headers=me).status_code == 200           # the owner is not sent back to the code step
    assert client.post(f"{API}/auth/refresh").status_code == 200                         # nor on token renewal
    st = client.get(f"{API}/auth/mfa", headers=me).json()
    assert st["switched_on"] is False and st["required"] is False
    r = client.post(f"{API}/auth/mfa/setup", headers=me)
    assert r.status_code == 409 and "switched off" in r.text
    client.cookies.clear()
