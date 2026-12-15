"""Spins up a private, throwaway PostgreSQL cluster (unix socket only), loads the schema + migrations, and points the app at it.
Needs PostgreSQL binaries (initdb, pg_ctl, psql). Set PG_BIN if they are not in /Library/PostgreSQL/18/bin."""
import os
import shutil
import subprocess
import tempfile
from pathlib import Path

import psycopg
import pytest

from app.core.ids import to_number, to_uuid as U  # the API shows ids as numbers; SQL needs the stored uuid

PG_BIN = os.environ.get("PG_BIN", "/Library/PostgreSQL/18/bin")
ROOT = Path(__file__).resolve().parents[1]
PORT = "55440"
S3_PORT = 55441
_TWO_STEP = {}  # e-mail -> the authenticator secret each test person was given (like the app on their phone)


def sign_in(client, email, password):
    """Logs in the way a person does, including the two-step code for roles that need it (A3). Returns the last answer."""
    import time
    from app.core import mfa
    r = client.post("/api/v1/auth/login", json={"email": email, "password": password})
    if r.status_code != 200 or "mfa" not in r.json():
        return r
    step, token = r.json()["mfa"], r.json()["mfa_token"]
    if step == "setup":
        secret = client.post("/api/v1/auth/login/mfa-setup", json={"mfa_token": token}).json()["secret"].replace(" ", "")
        _TWO_STEP[email.lower()] = secret
        return client.post("/api/v1/auth/login/mfa-setup/confirm", json={"mfa_token": token, "code": mfa.code_at(secret, int(time.time() // 30))})
    with psycopg.connect(os.environ["DATABASE_URL"], autocommit=True) as c:  # tests log in many times a minute; a person waits for the next code
        c.execute("UPDATE core_schema.user_mfa SET last_step = NULL WHERE user_id = (SELECT user_id FROM core_schema.users WHERE lower(email) = lower(%s))", (email,))
    return client.post("/api/v1/auth/login/mfa", json={"mfa_token": token, "code": mfa.code_at(_TWO_STEP[email.lower()], int(time.time() // 30))})


def _run(*args, **kw):
    return subprocess.run(args, check=True, capture_output=True, text=True, **kw)


@pytest.fixture(scope="session", autouse=True)
def pg_env():
    if not Path(PG_BIN, "initdb").exists():
        pytest.skip("PostgreSQL binaries not found (set PG_BIN)")
    tmp = tempfile.mkdtemp(prefix="al_pg_")
    data = os.path.join(tmp, "data")
    _run(f"{PG_BIN}/initdb", "-D", data, "-U", "test", "--auth=trust", "-E", "UTF8")
    _run(f"{PG_BIN}/pg_ctl", "-D", data, "-o", f"-p {PORT} -k {tmp} -c listen_addresses=''", "-l", os.path.join(tmp, "log"), "-w", "start")
    try:
        _run(f"{PG_BIN}/createdb", "-h", tmp, "-p", PORT, "-U", "test", "auditlens_test")
        url = f"postgresql://test@/auditlens_test?host={tmp}&port={PORT}"
        for f in sorted((ROOT.parent / "database").glob("*.sql")):
            subprocess.run([f"{PG_BIN}/psql", url, "-v", "ON_ERROR_STOP=1", "-q", "-f", str(f)], check=True, capture_output=True, text=True)
        # Every storage setting is overridden, so a real .env can never be used by the tests.
        os.environ.update(DATABASE_URL=url, JWT_SECRET="test-secret-test-secret-test-secret-1234", ENV="development", TWO_STEP_LOGIN="true",
                          AWS_REGION="ap-south-2", AWS_STORAGE_BUCKET_NAME="auditlens-test", AWS_ACCESS_KEY_ID="testing",
                          AWS_SECRET_ACCESS_KEY="testing", S3_ENDPOINT_URL=f"http://127.0.0.1:{S3_PORT}",
                          PORTAL_SECRET_KEY=os.environ.get("PORTAL_SECRET_KEY") or __import__("cryptography.fernet", fromlist=["Fernet"]).Fernet.generate_key().decode())
        yield url
    finally:
        from app.core import db
        db.close_pool()
        subprocess.run([f"{PG_BIN}/pg_ctl", "-D", data, "-m", "fast", "stop"], capture_output=True)
        shutil.rmtree(tmp, ignore_errors=True)


@pytest.fixture(scope="session")
def bucket(pg_env):
    """A local S3 stand-in (moto). Nothing here reaches AWS."""
    import boto3
    from moto.server import ThreadedMotoServer
    server = ThreadedMotoServer(ip_address="127.0.0.1", port=S3_PORT, verbose=False)
    server.start()
    s3 = boto3.resource("s3", region_name="ap-south-2", endpoint_url=f"http://127.0.0.1:{S3_PORT}",
                        aws_access_key_id="testing", aws_secret_access_key="testing")
    b = s3.create_bucket(Bucket="auditlens-test", CreateBucketConfiguration={"LocationConstraint": "ap-south-2"})
    yield b
    server.stop()


@pytest.fixture(scope="session")
def client(pg_env, bucket):
    from fastapi.testclient import TestClient
    from app.main import app
    with TestClient(app) as c:
        assert c.post("/api/v1/auth/seed-demo").status_code == 200
        yield c


def _login(client, email, password):
    r = sign_in(client, email, password)
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


@pytest.fixture(scope="session")
def sa(client):
    return _login(client, "superadmin@auditlens.demo", "super@123")


@pytest.fixture(scope="session")
def admin(client):
    return _login(client, "admin@auditlens.demo", "admin@123")


@pytest.fixture(scope="session")
def article(client):
    return _login(client, "article@auditlens.demo", "article@123")


@pytest.fixture(scope="session")
def clientuser(client):
    return _login(client, "client@auditlens.demo", "client@123")


@pytest.fixture(scope="session")
def two(client, sa, clientuser, pg_env):
    """Two clients of the firm; the client-role user is linked to the first one only."""
    out = []
    for name, pan in (("Storage One", "STOAA1111A"), ("Storage Two", "STOBB2222B")):
        r = client.post("/api/v1/clients", headers=sa, json={"legal_name": name, "pan": pan, "contact_name": "x", "contact_email": "x@x.test", "contact_phone": "12345"})
        assert r.status_code == 201, r.text
        out.append(r.json()["id"])
    u = client.get("/api/v1/auth/me", headers=clientuser).json()
    with psycopg.connect(pg_env, autocommit=True) as c:
        c.execute("insert into core_schema.user_organizations (tenant_id,user_id,organization_id,is_primary) values (%s,%s,%s,false)", (U(u["firm_id"]), U(u["id"]), U(out[0])))
    return out


@pytest.fixture(scope="session")
def other_firm(client, pg_env):
    from app.core.security import hash_password
    with psycopg.connect(pg_env, autocommit=True) as c:
        t = c.execute("""insert into core_schema.tenants (tenant_code,company_name,company_email,company_mobile,subscription_plan,max_users,storage_limit_gb,is_active)
                         values ('T3','Third','t3@o.test','9000000033','basic',5,1,true) returning tenant_id""").fetchone()[0]
        c.execute("""insert into core_schema.users (tenant_id,role_id,first_name,full_name,email,mobile,password_hash,failed_login_attempts,email_verified,mobile_verified,mfa_enabled,is_active)
                     values (%s,(select role_id from core_schema.roles where role_code='super_admin'),'T','T','t3@o.test','9000000034',%s,0,true,true,false,true)""", (t, hash_password("Other@12345")))
    r = sign_in(client, "t3@o.test", "Other@12345")
    client.cookies.clear()
    return {"Authorization": f"Bearer {r.json()['access_token']}"}
