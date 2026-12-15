"""Empty folders for every user and client."""
import psycopg

from tests.files import upload


def test_every_user_and_client_gets_folders(client, article, two, bucket, pg_env, capsys):
    from scripts import check_storage, create_folders as tool
    files = lambda: {o.key: o.size for o in bucket.objects.all()}  # noqa: E731
    names = lambda: psycopg.connect(pg_env, autocommit=True).execute("SELECT count(*) FROM core_schema.users WHERE storage_folder IS NULL").fetchone()[0]  # noqa: E731
    before, unnamed = files(), names()
    assert tool.main(False) == 0 and files() == before and names() == unnamed  # only lists
    assert tool.main(True) == 0
    new = {k: v for k, v in files().items() if k not in before}
    assert new and all(k.endswith("/") and v == 0 for k, v in new.items()) and before.items() <= files().items()
    with psycopg.connect(pg_env) as c:
        staff = c.execute("SELECT u.storage_folder FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE r.role_code <> 'client' AND u.is_active AND NOT u.is_deleted").fetchall()
        firms = c.execute("SELECT storage_folder FROM core_schema.organizations WHERE is_active AND NOT is_deleted").fetchall()
    for (folder,) in staff + firms:
        assert folder and any("/common/" in k and f"/{folder}/" in k for k in files())
    with psycopg.connect(pg_env) as c:
        years = [r[0] for r in c.execute("SELECT year_code FROM core_schema.financial_years JOIN core_schema.tenants USING (tenant_id) WHERE tenant_code = 'DEMO' AND starts_on <= current_date")]
        demo = [r[0] for r in c.execute("SELECT o.storage_folder FROM core_schema.organizations o JOIN core_schema.tenants t USING (tenant_id) WHERE t.tenant_code = 'DEMO' AND o.is_active AND NOT o.is_deleted")]
    assert len(years) > 2 and all(any(f"/FY_{y[:4]}_{int(y[:4]) + 1}/clients/{f}/documents/" in k for k in files()) for y in years for f in demo)  # every year that has begun
    assert tool.main(True) == 0 and len(files()) == len(before) + len(new)  # a second run adds nothing
    d = upload(client, article, owner_scope="staff", module="communication", category="attachment")  # uploads go on as before
    assert d["upload_status"] == "available"
    capsys.readouterr()
    check_storage.main(False)
    assert not [line for line in capsys.readouterr().out.splitlines() if line.startswith("NOT IN THE DATABASE") and line.endswith("/")]
