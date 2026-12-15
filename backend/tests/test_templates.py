"""The firm's template library in S3."""
import importlib.util
from pathlib import Path


from tests.files import API, PDF, start, upload

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("upload_templates", ROOT / "scripts" / "upload_templates.py")
tool = importlib.util.module_from_spec(spec)
spec.loader.exec_module(tool)
SA = ["--user", "superadmin@auditlens.demo"]


def listed(client, h, module):
    return client.get(f"{API}/documents", headers=h, params={"module": module}).json()


def test_library_is_stored_once(client, sa, article, clientuser, bucket):
    assert tool.main(SA) == 0
    docs = listed(client, article, "templates")
    assert len(docs) == 56 and {d["document_type"] for d in docs} >= {"Bank Audit", "Trust & NGO", "GST"}
    assert len(listed(client, article, "checklists")) == 1
    keys = [o.key for o in bucket.objects.all() if "/AuditLens_Demo" in o.key and not o.key.endswith("/") and "/firm_documents/templates/" in o.key]
    assert len(keys) == 56 and all("/FY_" in k and "/super_admin/" in k for k in keys)
    assert len([o for o in bucket.objects.all() if "/AuditLens_Demo" in o.key and not o.key.endswith("/") and "/firm_documents/checklists/" in o.key and "my_list" not in o.key]) == 1
    # a second run adds nothing, and a client sees nothing
    before = len(list(bucket.objects.all()))
    assert tool.main(SA) == 0 and len(list(bucket.objects.all())) == before
    assert listed(client, clientuser, "templates") == []


def test_changed_file_becomes_a_version(client, sa, tmp_path):
    folder = tmp_path / "templates" / "Version_Test"
    folder.mkdir(parents=True)
    f = folder / "01_Letter.pdf"
    f.write_bytes(PDF)
    assert tool.main(SA, tmp_path) == 0
    f.write_bytes(PDF + b"\n% changed")
    assert tool.main(SA, tmp_path) == 0
    doc = [d for d in listed(client, sa, "templates") if d["document_type"] == "Version Test"]
    assert len(doc) == 1 and doc[0]["name"] == "Letter"
    assert len(client.get(f"{API}/documents/{doc[0]['id']}/versions", headers=sa).json()) == 2


def test_only_admins_change_the_library(client, admin, article):
    body = dict(owner_scope="firm", module="templates", category="document", document_type="../../x", file_name="a.pdf")
    assert start(client, article, **body).status_code == 403
    d = upload(client, admin, content=PDF, **body)
    assert d["document_type"] == "../../x" and d["file_name"] == "a_001.pdf"  # the type never becomes part of the path
