"""File storage, end to end against a local S3 stand-in."""
import base64
import json
import re

import psycopg
from app.core.ids import to_number, to_uuid as U  # the API shows ids as numbers; SQL needs the stored uuid
import pytest

from tests.files import API, PDF, PNG, complete, download, office, send, start, upload


def me(client, h):
    return client.get(f"{API}/auth/me", headers=h).json()


def keys(bucket, part=""):
    return [o.key for o in bucket.objects.all() if part in o.key]


def row(pg_env, sql, *params):
    with psycopg.connect(pg_env) as c:
        return c.execute(sql, tuple(U(p) if isinstance(p, str) else p for p in params)).fetchone()  # text params here are API ids


def path(pg_env, doc_id, version=1):
    return row(pg_env, "select file_path from document_schema.document_versions where document_id=%s and version_number=%s", U(doc_id), version)[0]


def run(pg_env, sql, *params):
    with psycopg.connect(pg_env, autocommit=True) as c:
        c.execute(sql, tuple(U(p) if isinstance(p, str) else p for p in params))  # digit-only text here is an API id


# ---------------- upload, key layout, download ----------------
def test_upload_and_download(client, admin, two, bucket, pg_env):
    book = office()
    d = upload(client, admin, client_id=two[0], module="gst", category="import", file_name="Sales June.xlsx", content=book, financial_year="2026-27")
    key = f"/FY_2026_2027/clients/Storage_One_{int(two[0][-12:])}/documents/gst/sales_june_001.xlsx"
    assert d["upload_status"] == "available" and d["original_file_name"] == "Sales June.xlsx" and len(d["checksum_sha256"]) == 64
    assert "storage_bucket" not in d and "storage_key" not in d                       # S3 locations are not exposed
    assert len(keys(bucket, key)) == 1 and keys(bucket, key)[0].startswith("AuditLens/AuditLens_Demo") and d["file_name"] == "sales_june_001.xlsx"
    key = keys(bucket, key)[0]
    assert not keys(bucket, "incoming/")           # moved into place, nothing left behind
    assert row(pg_env, "select file_path, storage_uri from document_schema.documents where document_id=%s", d["id"]) == (key, f"s3://auditlens-test/{key}")
    r = download(client, admin, d["id"])
    assert r.status_code == 200 and r.content == book
    assert "response-content-disposition=attachment" in str(r.url) and "X-Amz-Expires=300" in str(r.url)  # the stand-in ignores this header; S3 applies it
    assert [x["id"] for x in client.get(f"{API}/documents", headers=admin, params={"client_id": two[0], "module": "gst"}).json()] == [d["id"]]


def test_link_limits_key_type_and_size(client, admin, two):
    link = start(client, admin, client_id=two[0]).json()["upload"]
    conditions = json.loads(base64.b64decode(link["fields"]["policy"]))["conditions"]
    assert ["content-length-range", 1, 50 * 1024 * 1024] in conditions and {"Content-Type": "application/pdf"} in conditions
    assert {"key": link["fields"]["key"]} in conditions and link["expires_in"] == 600
    assert "testing" not in json.dumps({k: v for k, v in link["fields"].items() if k != "x-amz-credential"})  # secret never sent


def test_same_name_never_overwrites(client, admin, two, bucket):
    a = upload(client, admin, client_id=two[0], file_name="invoice.pdf", content=PDF + b"one")
    b = upload(client, admin, client_id=two[0], file_name="invoice.pdf", content=PDF + b"two")
    assert a["id"] != b["id"] and "duplicate_of" not in b
    assert download(client, admin, a["id"]).content.endswith(b"one") and download(client, admin, b["id"]).content.endswith(b"two")
    c = upload(client, admin, client_id=two[0], file_name="copy.pdf", content=PDF + b"one")
    assert c["duplicate_of"]["id"] == a["id"]


def test_large_file(client, admin, two):
    big = PDF + b"x" * (7 * 1024 * 1024)  # larger than the in-memory limit
    d = upload(client, admin, client_id=two[0], content=big)
    assert d["file_size_bytes"] == len(big) and download(client, admin, d["id"]).content == big


# ---------------- refused files ----------------
@pytest.mark.parametrize("fields", [
    dict(file_name="run.exe"), dict(file_name="book.xlsm"), dict(file_name="noextension"), dict(file_name="page.html"),
    dict(file_name="big.pdf", size=51 * 1024 * 1024), dict(file_name="../../x.pdf"), dict(module="nope"), dict(module="tds", category="fvu", file_name="a.pdf"),
    dict(module="gst", category="import", owner_scope="firm", file_name="a.csv"), dict(client_id=None)])
def test_bad_requests_refused(client, admin, two, fields):
    assert start(client, admin, **{"client_id": two[0], **fields}).status_code == 422


@pytest.mark.parametrize("name,content", [
    ("fake.pdf", b"MZ\x90\x00 program"), ("fake.png", PDF), ("fake.xlsx", b"PK\x03\x04 broken"), ("word.xlsx", office("word")),
    ("macro.xlsx", office(macros=True)), ("binary.csv", b"a,b\x00\x01")])
def test_disguised_files_rejected(client, admin, two, bucket, pg_env, name, content):
    s = start(client, admin, client_id=two[0], file_name=name, content=content).json()
    send(s["upload"], content)
    assert complete(client, admin, s["document_id"]).status_code == 422
    assert path(pg_env, s["document_id"]) not in keys(bucket) and not keys(bucket, "incoming/")
    assert row(pg_env, "select upload_status from document_schema.documents where document_id=%s", s["document_id"])[0] == "rejected"
    assert client.get(f"{API}/documents/{s['document_id']}/download-url", headers=admin).status_code == 409


def test_real_size_is_checked(client, admin, two, monkeypatch):
    """The stand-in does not enforce the link's size limit, so this proves the server's own check."""
    from app.core.storage import policies
    s = start(client, admin, client_id=two[0], size=10).json()
    send(s["upload"], PDF + b"x" * 5000)
    key = ("general", "document")
    monkeypatch.setitem(policies.POLICIES, key, policies.Policy(policies.OFFICE, 1000))
    r = complete(client, admin, s["document_id"])
    assert r.status_code == 422 and "too large" in r.json()["detail"]


# ---------------- failure and retry ----------------
def test_complete_before_file_arrives_then_retry(client, admin, two):
    s = start(client, admin, client_id=two[0]).json()
    assert complete(client, admin, s["document_id"]).status_code == 409
    assert s["document_id"] not in [d["id"] for d in client.get(f"{API}/documents", headers=admin).json()]
    send(s["upload"], PDF)
    assert complete(client, admin, s["document_id"]).status_code == 200
    assert complete(client, admin, s["document_id"]).status_code == 200  # repeating is harmless


def test_s3_failure_is_recoverable(client, admin, two, monkeypatch):
    from app.core.storage import s3
    s = start(client, admin, client_id=two[0]).json()
    send(s["upload"], PDF)

    def down(*_):
        raise s3.StorageError()
    with monkeypatch.context() as m:
        m.setattr(s3, "store", down)
        assert complete(client, admin, s["document_id"]).status_code == 503
    assert complete(client, admin, s["document_id"]).status_code == 200


def test_swapped_file_is_not_accepted(client, admin, two, monkeypatch):
    """Uploading a different file between the check and the final save must not get through."""
    from app.core.storage import policies
    s = start(client, admin, client_id=two[0]).json()
    send(s["upload"], PDF)
    real = policies.content_problem

    def swap(ext, f):
        send(s["upload"], b"MZ evil")
        return real(ext, f)
    with monkeypatch.context() as m:
        m.setattr(policies, "content_problem", swap)
        assert complete(client, admin, s["document_id"]).status_code == 200
    assert download(client, admin, s["document_id"]).content == PDF  # exactly the checked bytes were saved


def test_two_checks_at_once(client, admin, two, pg_env):
    s = start(client, admin, client_id=two[0]).json()
    send(s["upload"], PDF)
    run(pg_env, "update document_schema.document_versions set upload_status='scanning', updated_at=now() where document_id=%s", s["document_id"])
    assert complete(client, admin, s["document_id"]).status_code == 409
    run(pg_env, "update document_schema.document_versions set updated_at=now()-interval '6 minutes' where document_id=%s", s["document_id"])
    assert complete(client, admin, s["document_id"]).status_code == 200  # picked up again after a crash


# ---------------- replace and delete ----------------
def test_replace_keeps_old_version(client, admin, two, bucket, pg_env):
    d = upload(client, admin, client_id=two[0], module="audit", category="evidence", content=PDF + b"v1")
    r = client.post(f"{API}/documents/{d['id']}/versions", headers=admin, json={"file_name": "bad.png", "file_size_bytes": 5}).json()
    send(r["upload"], PDF)
    assert complete(client, admin, d["id"]).status_code == 422                        # a bad replacement ...
    assert download(client, admin, d["id"]).content.endswith(b"v1")                   # ... leaves the current file in use
    r = client.post(f"{API}/documents/{d['id']}/versions", headers=admin, json={"file_name": "new.png", "file_size_bytes": len(PNG)}).json()
    assert r["version"] == 3
    send(r["upload"], PNG)
    done = complete(client, admin, d["id"]).json()
    assert done["original_file_name"] == "new.png" and done["mime_type"] == "image/png"
    assert download(client, admin, d["id"]).content == PNG and download(client, admin, d["id"], version=1).content.endswith(b"v1")
    assert [v["version"] for v in client.get(f"{API}/documents/{d['id']}/versions", headers=admin).json()] == [3, 1]
    first = path(pg_env, d["id"], 1)
    folder = first.rsplit("/", 1)[0]
    assert first.endswith(".pdf") and path(pg_env, d["id"], 3) == f"{folder}/new_001.png" and {first, f"{folder}/new_001.png"} <= set(keys(bucket))


def test_delete_hides_but_keeps_file(client, admin, two, bucket, pg_env):
    d = upload(client, admin, client_id=two[0])
    run(pg_env, "update document_schema.documents set is_locked=true where document_id=%s", d["id"])
    assert client.delete(f"{API}/documents/{d['id']}", headers=admin).status_code == 409
    run(pg_env, "update document_schema.documents set is_locked=false where document_id=%s", d["id"])
    assert client.delete(f"{API}/documents/{d['id']}", headers=admin).status_code == 204
    assert client.get(f"{API}/documents/{d['id']}", headers=admin).status_code == 404
    assert client.get(f"{API}/documents/{d['id']}/download-url", headers=admin).status_code == 404
    assert path(pg_env, d["id"]) in keys(bucket)


# ---------------- folders and names: see test_storage_layout.py ----------------
def test_an_existing_file_is_never_replaced(bucket):
    import hashlib
    import io
    from app.core.storage import s3
    save = lambda data: s3.store("dev/keep/me.txt", io.BytesIO(data), hashlib.sha256(data).hexdigest(), "text/plain")  # noqa: E731
    save(b"first")
    save(b"first")  # repeating after an interruption is harmless
    with pytest.raises(s3.StorageError):
        save(b"second")
    assert bucket.Object("dev/keep/me.txt").get()["Body"].read() == b"first"
    bucket.Object("dev/keep/me.txt").delete()


# ---------------- access ----------------
def test_client_user_access(client, admin, clientuser, two):
    theirs = upload(client, admin, client_id=two[0])
    evidence = upload(client, admin, client_id=two[0], module="audit", category="evidence")
    others = upload(client, admin, client_id=two[1])
    assert client.get(f"{API}/documents/{theirs['id']}/download-url", headers=clientuser).status_code == 200
    for d in (evidence, others):
        assert client.get(f"{API}/documents/{d['id']}", headers=clientuser).status_code == 404
        assert client.get(f"{API}/documents/{d['id']}/download-url", headers=clientuser).status_code == 404
        assert complete(client, clientuser, d["id"]).status_code == 404
        assert client.post(f"{API}/documents/{d['id']}/versions", headers=clientuser, json={"file_name": "a.pdf", "file_size_bytes": 1}).status_code == 404
    seen = {d["id"] for d in client.get(f"{API}/documents", headers=clientuser).json()}
    assert theirs["id"] in seen and not seen & {evidence["id"], others["id"]}
    assert client.post(f"{API}/documents/{theirs['id']}/versions", headers=clientuser, json={"file_name": "a.pdf", "file_size_bytes": 1}).status_code == 403
    # uploading: only to their own client, only where clients may upload
    assert upload(client, clientuser, client_id=two[0], module="tasks", category="requested")["upload_status"] == "available"
    assert start(client, clientuser, client_id=two[1], module="tasks", category="requested").status_code == 404
    assert start(client, clientuser, client_id=two[0], module="gst", category="import", file_name="a.csv").status_code == 403
    assert start(client, clientuser, owner_scope="staff", module="communication", category="attachment").status_code == 403


def test_old_hole_is_closed(client, clientuser, two):
    """A caller can no longer register a storage key of their choice."""
    body = {"client_id": two[0], "original_file_name": "a.pdf", "mime_type": "application/pdf", "file_size_bytes": 5,
            "storage_bucket": "auditlens-test", "storage_key": "dev/tenants/someone/else.pdf"}
    assert client.post(f"{API}/documents", headers=clientuser, json=body).status_code == 405
    r = client.post(f"{API}/documents/uploads", headers=clientuser, json={**body, "file_name": "a.pdf", "module": "tasks", "category": "requested"})
    assert r.status_code == 201 and "someone" not in r.json()["upload"]["fields"]["key"]


def test_personal_and_firm_files(client, sa, admin, article, clientuser, bucket, pg_env):
    d = upload(client, article, owner_scope="staff", module="staff", category="document")
    assert re.search(r"/common/articles/\w+_\d+/documents/general/a_\d{3}\.pdf$", path(pg_env, d["id"])) and path(pg_env, d["id"]) in keys(bucket)
    assert client.get(f"{API}/documents/{d['id']}", headers=sa).status_code == 200
    for h in (admin, clientuser):
        assert client.get(f"{API}/documents/{d['id']}", headers=h).status_code == 404
    assert start(client, article, owner_scope="firm", module="onboarding", category="bulk_import", file_name="a.csv").status_code == 403
    f = upload(client, admin, owner_scope="firm", module="onboarding", category="bulk_import", file_name="a.csv", content=b"name\nx\n")
    assert re.search(r"/common/super_admin/\w+_\d+/firm_documents/client_import/a_001\.csv$", path(pg_env, f["id"]))
    assert client.get(f"{API}/documents/{f['id']}", headers=article).status_code == 404


def test_chat_files_only_for_the_two_people(client, sa, admin, article, clientuser, two):
    d = upload(client, admin, owner_scope="staff", module="communication", category="attachment")
    assert client.get(f"{API}/documents/{d['id']}", headers=article).status_code == 404
    th = client.post(f"{API}/communications/threads", headers=admin, json={"participant_ids": [me(client, article)["id"]]}).json()["id"]
    assert client.post(f"{API}/communications/threads/{th}/messages", headers=article, json={"attachments": [{"document_id": d["id"]}]}).status_code == 422  # cannot attach what you cannot see
    assert client.post(f"{API}/communications/threads/{th}/messages", headers=admin, json={"attachments": [{"document_id": d["id"]}]}).status_code == 201
    assert download(client, article, d["id"]).content == PDF
    assert client.delete(f"{API}/documents/{d['id']}", headers=article).status_code == 403
    for h in (sa, clientuser):
        assert client.get(f"{API}/documents/{d['id']}", headers=h).status_code == 404
    pending = start(client, admin, client_id=two[0]).json()["document_id"]
    assert client.post(f"{API}/communications/threads/{th}/messages", headers=admin, json={"attachments": [{"document_id": pending}]}).status_code == 422


def test_other_firm_sees_nothing(client, admin, two, other_firm):
    d = upload(client, admin, client_id=two[0])
    assert client.get(f"{API}/documents", headers=other_firm).json() == []
    assert client.get(f"{API}/documents/{d['id']}", headers=other_firm).status_code == 404
    assert client.get(f"{API}/documents/{d['id']}/download-url", headers=other_firm).status_code == 404
    assert client.delete(f"{API}/documents/{d['id']}", headers=other_firm).status_code == 404
    assert start(client, other_firm, client_id=two[0]).status_code == 404


# ---------------- consistency ----------------
def test_database_and_bucket_agree(client, bucket, pg_env):
    with psycopg.connect(pg_env) as c:
        db_keys = {r[0] for r in c.execute("select file_path from document_schema.document_versions where upload_status='available'")}
    assert db_keys and db_keys == {k for k in keys(bucket) if not k.endswith("/")}


def test_old_paths_get_the_new_names(client, admin, two, bucket, pg_env, capsys):
    import importlib.util
    from pathlib import Path
    f = Path(__file__).resolve().parents[1] / "scripts" / "rename_stored_files.py"
    spec = importlib.util.spec_from_file_location("rename_stored_files", f)
    tool = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(tool)
    d = upload(client, admin, client_id=two[0], module="gst", category="acknowledgement", financial_year="2023-24", content=PDF + b"old place")
    new, old = path(pg_env, d["id"]), f"dev/tenants/{d['firm_id']}/clients/{two[0]}/gst/acknowledgement/{d['id']}/v1_abc.pdf"
    bucket.Object(old).copy({"Bucket": bucket.name, "Key": new})
    bucket.Object(new).delete()
    for t in ("document_versions", "documents"):
        run(pg_env, f"update document_schema.{t} set file_path=%s where document_id=%s", old, d["id"])
    assert tool.rename(False) == 0 and path(pg_env, d["id"]) == old and new not in keys(bucket)       # only shows the names
    assert tool.delete_old(True) == 1 and old in keys(bucket)                                             # refuses: still in use
    assert tool.rename(True) == 0 and path(pg_env, d["id"]) == new and {old, new} <= set(keys(bucket))
    assert download(client, admin, d["id"]).content.endswith(b"old place") and "/FY_2023_2024/" in new and "a_001.pdf" in str(download(client, admin, d["id"]).url)
    stray = "dev/tenants/x/stray.pdf"
    bucket.put_object(Key=stray, Body=b"known to nobody")
    assert tool.delete_old(False) == 0 and old in keys(bucket)                                        # only lists
    assert tool.delete_old(True) == 0 and old not in keys(bucket) and new in keys(bucket) and stray in keys(bucket)  # no new copy of it: kept
    bucket.Object(stray).delete()


def test_not_configured(client, admin, two, monkeypatch):
    from app.core.config import get_settings
    monkeypatch.setattr(get_settings(), "aws_storage_bucket_name", None)
    assert start(client, admin, client_id=two[0]).status_code == 503
    assert client.get(f"{API}/documents", headers=admin).status_code == 200  # the rest keeps working


def test_secrets_are_not_printed():
    from app.core.config import Settings
    assert "topsecret" not in repr(Settings(database_url="x", jwt_secret="x", aws_secret_access_key="topsecret"))
