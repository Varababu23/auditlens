"""Two more firms: every role, every kind of upload, and nothing visible across firms."""
from tests.conftest import sign_in  # noqa: E402
import httpx

from tests.files import API, PDF, start


def test_two_firms_with_every_role_and_upload(client, admin, bucket, pg_env, tmp_path, monkeypatch, capsys):
    import psycopg
    from app.core.storage.policies import POLICIES
    from scripts import add_sample_firms as tool
    monkeypatch.setattr(tool, "LOGINS", tmp_path / "logins")
    files = lambda: {o.key for o in bucket.objects.all()}  # noqa: E731
    before = files()
    assert tool.main(False) == 0 and files() == before
    # an interruption in the middle, then again
    real, n = tool.send, []

    def breaks(*a):
        n.append(1)
        if len(n) == 20:
            raise RuntimeError("network")
        real(*a)
    monkeypatch.setattr(tool, "send", breaks)
    try:
        tool.main(True)
        raise AssertionError("should have stopped")
    except RuntimeError:
        pass
    monkeypatch.setattr(tool, "send", real)
    assert tool.main(True) == 0
    done = files()
    assert tool.main(True) == 0 and files() == done  # a third run adds nothing
    assert (tmp_path / "logins").stat().st_mode & 0o77 == 0
    logins = dict(line.split() for line in (tmp_path / "logins").read_text().splitlines())
    assert len(logins) == 8
    with psycopg.connect(pg_env) as c:
        for code, folder in (("LOTUS", "Lotus_Associates"), ("BANYAN", "Banyan_Associates")):
            kinds = {tuple(r) for r in c.execute("SELECT DISTINCT d.module, d.document_category FROM document_schema.documents d JOIN core_schema.tenants t USING (tenant_id) WHERE t.tenant_code=%s AND d.upload_status='available'", (code,))}
            assert kinds == set(POLICIES)
            assert sorted(r[0] for r in c.execute("SELECT role_code FROM core_schema.users JOIN core_schema.roles USING (role_id) JOIN core_schema.tenants t USING (tenant_id) WHERE tenant_code=%s", (code,))) == ["admin", "article", "client", "super_admin"]
            mine = [k for k in done if f"/{folder}_" in k]
            assert len(mine) == 37 and len([k for k in mine if k.endswith(".parquet")]) == 3  # 33 documents, 1 second version, 3 chat files
            assert {k.split("/")[3] for k in mine} == {"super_admin", "admins", "articles", "clients"}
    docs, ok = {}, ("/dashboard", "/clients", "/users", "/alerts", "/communications/threads", "/communications/contacts", "/document-requests", "/compliance/firm", "/compliance/gst-returns",
                    "/compliance/tds-returns", "/compliance/audits", "/compliance/notices", "/compliance/health", "/planner/events", "/planner/checklists", "/workcenter")
    heads = {}
    for mail, pw in logins.items():
        client.cookies.clear()
        r = sign_in(client, mail, pw)
        assert r.status_code == 200
        h = heads[mail] = {"Authorization": f"Bearer {r.json()['access_token']}"}
        for p in ok:
            assert client.get(API + p, headers=h).status_code in ((200, 403, 404) if mail.startswith(("client", "article")) else (200,)), (mail, p)
        docs[mail] = {d["id"] for d in client.get(f"{API}/documents", headers=h).json()}
        for i in docs[mail]:
            assert httpx.get(client.get(f"{API}/documents/{i}/download-url", headers=h).json()["url"]).status_code == 200
    client.cookies.clear()
    everyone = lambda d: set().union(*(v for k, v in docs.items() if k.endswith(d)))  # noqa: E731
    assert not everyone("lotus.demo") & everyone("banyan.demo") and len(everyone("lotus.demo")) == len(everyone("banyan.demo")) > 20
    for mine, other in (("lotus.demo", "banyan.demo"), ("banyan.demo", "lotus.demo")):
        for mail, h in heads.items():
            if mail.endswith(mine):
                assert all(client.get(f"{API}/documents/{i}/download-url", headers=h).status_code == 404 for i in everyone(other))
    theirs = client.get(f"{API}/clients", headers=heads["superadmin@banyan.demo"]).json()
    assert len(theirs) == 1 and start(client, heads["superadmin@lotus.demo"], client_id=theirs[0]["id"], content=PDF).status_code == 404
    assert not {d["id"] for d in client.get(f"{API}/documents", headers=admin).json()} & (everyone("lotus.demo") | everyone("banyan.demo"))
