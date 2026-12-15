"""The one-file script plus the sample data, in a database of its own."""
import subprocess
from pathlib import Path

import psycopg
import pytest
from psycopg.rows import dict_row

from tests.conftest import PG_BIN

DB = Path(__file__).resolve().parents[2] / "database"


@pytest.fixture(scope="module")
def sample(pg_env):
    with psycopg.connect(pg_env, autocommit=True) as c:
        c.execute("CREATE DATABASE auditlens_sample")
    url = pg_env.replace("/auditlens_test?", "/auditlens_sample?")
    for f in ("full/AuditLens_Create_All.sql", "seed/AuditLens_Sample_Data.sql"):  # the second file checks all 111 tables itself
        r = subprocess.run([f"{PG_BIN}/psql", url, "-v", "ON_ERROR_STOP=1", "-q", "-f", str(DB / f)], capture_output=True, text=True)
        assert r.returncode == 0, r.stderr
    assert "111 tables" in r.stderr
    return url


def actor(conn, email):
    from app.core.deps import CurrentUser
    return CurrentUser(**conn.execute("""SELECT u.user_id AS id, u.tenant_id, r.role_code AS role, u.email, u.full_name FROM core_schema.users u
                                           JOIN core_schema.roles r ON r.role_id = u.role_id WHERE u.email = %s""", (email,)).fetchone())


def test_runs_only_once(sample):
    r = subprocess.run([f"{PG_BIN}/psql", sample, "-v", "ON_ERROR_STOP=1", "-q", "-f", str(DB / "seed/AuditLens_Sample_Data.sql")], capture_output=True, text=True)
    assert r.returncode != 0 and "already contains data" in r.stderr


def test_demo_passwords_work(sample):
    from app.core.security import verify_password
    from app.modules.auth.service import DEMO
    with psycopg.connect(sample) as c:
        for email, password, *_ in DEMO:
            assert verify_password(password, c.execute("SELECT password_hash FROM core_schema.users WHERE email = %s", (email,)).fetchone()[0])


def test_every_screen_gets_its_data(sample):
    from app.modules.alerts import service as alerts
    from app.modules.clients import service as clients
    from app.modules.communication import service as chat
    from app.modules.dashboard import service as dashboard
    from app.modules.document_requests import service as requests
    from app.modules.documents import service as documents
    from app.modules.tasks import service as tasks
    with psycopg.connect(sample, row_factory=dict_row) as c:
        admin, client = actor(c, "admin@auditlens.demo"), actor(c, "client@auditlens.demo")
        assert len(clients.list_clients(c, admin)) == 4 and all(x["gstin"] and x["assigned_article"] for x in clients.list_clients(c, admin))
        assert [x["trade_name"] for x in clients.list_clients(c, client)] == ["Sunrise Textiles"]
        assert len(tasks.list_tasks(c, admin)) == 6 and len(tasks.list_tasks(c, client)) == 2
        assert dashboard.get_dashboard(c, admin)["stats"]["total_clients"] == 4
        assert len(alerts.list_alerts(c, admin, True)) == 2
        mine = clients.list_clients(c, client)[0]["id"]
        docs = documents.list_documents(c, client, None, None, None)
        assert docs and {d["client_id"] for d in docs} == {mine}
        assert {i["client_id"] for i in requests.list_items(c, client)} == {mine}
        threads = chat.list_threads(c, admin)
        assert {t["other_user_name"] for t in threads} == {"Arjun Mehta", "Rohan Verma", "Sneha Iyer", "Rahul Desai", "Ananya Krishnan"}
        assert all(len(t["participants"]) == 2 for t in threads)


def test_everyone_is_linked_to_the_right_people(sample):
    from app.modules.communication import service as chat
    team = {"client@": {"Priya Sharma", "Rohan Verma"}, "client2@": {"Priya Sharma", "Sneha Iyer"},
            "client3@": {"Karthik Rao", "Aditya Nair"}, "client4@": {"Karthik Rao", "Pooja Gupta"}}
    with psycopg.connect(sample, row_factory=dict_row) as c:
        for login, people in team.items():
            who = actor(c, login + "auditlens.demo")
            assert {x["full_name"] for x in chat.list_contacts(c, who)} == people | {"Arjun Mehta"}
            assert {t["other_user_name"] for t in chat.list_threads(c, who)} == people
        rows = c.execute("""SELECT a.full_name AS article, ca.full_name AS ca FROM core_schema.users a JOIN core_schema.users ca ON ca.user_id = a.reports_to""").fetchall()
        assert {r["article"]: r["ca"] for r in rows} == {"Rohan Verma": "Priya Sharma", "Sneha Iyer": "Priya Sharma", "Aditya Nair": "Karthik Rao", "Pooja Gupta": "Karthik Rao"}


@pytest.mark.parametrize("table, key, change", [
    ("workflow_schema.tasks", "task_code = 'TSK-2612-001'", "branch_id = (SELECT branch_id FROM core_schema.branches WHERE branch_code = 'GRN-HO')"),
    ("audit_schema.audit_observations", "observation_number = 'OBS-2026-001'", "clause_id = (SELECT clause_id FROM audit_schema.audit_clauses WHERE clause_number = '14')"),
    ("compliance_schema.tds_deductee_details", "deductee_name = 'Swift Logistics'", "tds_challan_id = (SELECT tds_challan_id FROM compliance_schema.tds_challans WHERE challan_no = '00121')"),
])
def test_records_of_two_clients_cannot_be_mixed(sample, table, key, change):
    with psycopg.connect(sample) as c, pytest.raises(psycopg.errors.ForeignKeyViolation):
        c.execute(f"UPDATE {table} SET {change} WHERE {key}")


def test_ids_count_from_one(sample):
    with psycopg.connect(sample) as c:
        c.execute("SET default_transaction_read_only = on")
        tables = c.execute("""SELECT n.nspname || '.' || r.relname, a.attname FROM pg_class r JOIN pg_namespace n ON n.oid = r.relnamespace
                                JOIN pg_constraint p ON p.conrelid = r.oid AND p.contype = 'p' AND cardinality(p.conkey) = 1 JOIN pg_attribute a ON a.attrelid = r.oid AND a.attnum = p.conkey[1]
                               WHERE n.nspname LIKE '%\\_schema' AND n.nspname <> 'information_schema' AND a.atttypid = 'uuid'::regtype""").fetchall()
        assert len(tables) == 109
        for t, pk in tables:
            ids = sorted(int(r[0].hex) for r in c.execute(f"SELECT {pk} FROM {t}").fetchall())
            assert ids == list(range(1, len(ids) + 1)), t


def test_every_document_gets_a_real_file(sample, bucket, monkeypatch):
    from contextlib import contextmanager
    from app.core import db
    from scripts import store_sample_files as tool

    @contextmanager
    def tx():
        with psycopg.connect(sample, row_factory=dict_row) as c:
            yield c
    monkeypatch.setattr(db, "tx", tx)
    before = {o.key for o in bucket.objects.all()}
    assert tool.main() == 0
    stored = {o.key: o for o in bucket.objects.all() if o.key not in before}
    with tx() as c:
        rows = c.execute("SELECT file_path, file_size_bytes, checksum_sha256, storage_bucket FROM document_schema.document_versions").fetchall()
        docs = c.execute("SELECT file_path FROM document_schema.documents").fetchall()
        rows += c.execute("SELECT storage_key AS file_path, file_size_bytes, checksum_sha256, storage_bucket FROM document_schema.parquet_files").fetchall()
    assert {r["file_path"] for r in rows} == set(stored) and {d["file_path"] for d in docs} <= set(stored)
    import hashlib
    for r in rows:
        body = stored[r["file_path"]].get()["Body"].read()
        assert r["storage_bucket"] == "auditlens-test" and len(body) == r["file_size_bytes"] and hashlib.sha256(body).hexdigest() == r["checksum_sha256"]
    assert tool.main() == 0 and len([o for o in bucket.objects.all() if o.key not in before]) == len(stored)  # running again changes nothing

    # the chats: every message once, in the year it was sent, with the client or with the person who started the chat
    import io
    import re
    import pyarrow.parquet as pq
    archives = [k for k in stored if k.endswith(".parquet")]
    out = []
    for k in archives:
        rows = pq.read_table(io.BytesIO(stored[k].get()["Body"].read())).to_pylist()
        assert re.fullmatch(r"AuditLens/\w+_1/FY_2026_2027/(clients|admins|super_admin)/\w+_\d+/communication/parquet/messages/part-\d{6}\.parquet", k) and len({r["client_id"] for r in rows}) == 1
        assert ("/clients/" in k) == (rows[0]["client_id"] is not None) and {r["financial_year"] for r in rows} == {"2026-27"}
        out += rows
    with tx() as c:
        known = {r["id"]: r for r in c.execute("""SELECT m.message_id::text AS id, m.content, m.sent_at, m.sender_id::text FROM communication_schema.messages m
                                                   JOIN communication_schema.conversations c USING (conversation_id) WHERE c.status <> 'unassigned'""").fetchall()}
        waiting = c.execute("SELECT count(*) AS n FROM communication_schema.messages m JOIN communication_schema.conversations c USING (conversation_id) WHERE c.status = 'unassigned'").fetchone()["n"]
    # 28 chat messages + 3 WhatsApp; the e-mail of an unknown sender waits until it is assigned to a client (M024)
    assert sorted(r["message_id"] for r in out) == sorted(known) and len(known) == 31 and waiting == 1
    assert all((r["content"], r["sent_at"], r["sender_id"]) == (known[r["message_id"]]["content"], known[r["message_id"]]["sent_at"], known[r["message_id"]]["sender_id"]) for r in out)
    assert all(r["recipient_id"] and r["recipient_id"] != r["sender_id"] for r in out) and sum(len(r["attachments"]) for r in out) == 2


def test_export_again_and_after_an_interruption(sample, bucket, monkeypatch):
    from contextlib import contextmanager
    from app.core import db
    from app.core.storage import s3
    from app.modules.communication import archive

    @contextmanager
    def tx():
        with psycopg.connect(sample, row_factory=dict_row) as c:
            yield c
    monkeypatch.setattr(db, "tx", tx)
    files = lambda: {o.key for o in bucket.objects.all() if o.key.endswith(".parquet")}  # noqa: E731
    before = files()
    assert archive.export() == [] and files() == before  # nothing new, nothing written
    with tx() as c:
        first = c.execute("SELECT conversation_id, tenant_id, sender_id FROM communication_schema.messages ORDER BY message_id LIMIT 1").fetchone()
        for at in ("2026-12-20 10:00+05:30", "2025-03-31 18:31+00"):  # the second one is already 1 April 2025 in India
            c.execute("INSERT INTO communication_schema.messages (conversation_id, tenant_id, sender_id, content, message_type, source, sent_at, is_read) VALUES (%s,%s,%s,'later','text','internal',%s,false)",
                      (first["conversation_id"], first["tenant_id"], first["sender_id"], at))
    real = s3.store
    monkeypatch.setattr(s3, "store", lambda *a: (_ for _ in ()).throw(s3.StorageError("network")))
    with pytest.raises(s3.StorageError):
        archive.export()
    with tx() as c:
        assert c.execute("SELECT count(*) AS n FROM document_schema.parquet_files WHERE storage_status = 'pending'").fetchone()["n"] == 2 and archive.waiting(c) == ({}, 0)
        c.execute("SELECT pg_advisory_xact_lock(hashtextextended('export_messages', 0))")
        with pytest.raises(RuntimeError):  # never two at the same time
            archive.export()
    monkeypatch.setattr(s3, "store", real)
    new = archive.export()
    assert len(new) == 2 and files() - before == set(new) and sorted(k.split("/")[2] for k in new) == ["FY_2025_2026", "FY_2026_2027"] and archive.export() == []
    with tx() as c:
        assert c.execute("""SELECT count(*) AS n FROM communication_schema.messages m JOIN communication_schema.conversations c USING (conversation_id)
                             WHERE c.status <> 'unassigned'""").fetchone()["n"] == 33 == c.execute("SELECT count(DISTINCT message_id) AS n FROM document_schema.parquet_record_refs").fetchone()["n"]


def test_storage_check_finds_problems(sample, bucket, monkeypatch, capsys):
    from contextlib import contextmanager
    from app.core import db
    from scripts import check_storage

    @contextmanager
    def tx():
        with psycopg.connect(sample, row_factory=dict_row) as c:
            yield c
    monkeypatch.setattr(db, "tx", tx)
    check_storage.main(True)  # the stand-in bucket also holds files of the other test database
    said = capsys.readouterr().out
    assert "MISSING" not in said and "DIFFERENT" not in said and "WRONG" not in said and " documents " not in said and "messages exported" not in said
    with tx() as c:
        a, b = [r["file_path"] for r in c.execute("SELECT file_path FROM document_schema.document_versions WHERE upload_status = 'available' ORDER BY version_id LIMIT 2").fetchall()]
    keep = [bucket.Object(k).get()["Body"].read() for k in (a, b)]
    bucket.Object(a).delete()
    bucket.put_object(Key=b, Body=b"x" * len(keep[1]))
    assert check_storage.main(True) == 1
    said = capsys.readouterr().out
    assert f"MISSING in S3: {a}" in said and f"DIFFERENT CONTENTS: {b}" in said
    for k, data in zip((a, b), keep):
        bucket.put_object(Key=k, Body=data)
