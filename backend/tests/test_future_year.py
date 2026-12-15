"""A financial year that has not started yet: no uploads into it and no empty S3 folders for it (12 Dec 2026)."""
import psycopg
from psycopg.rows import dict_row

from tests.files import start, upload

FUTURE = "2027-28"


def _year(pg_env, sql, *params):
    with psycopg.connect(pg_env, autocommit=True) as c:
        c.execute(sql, params)


def test_future_year_is_refused_until_it_starts(client, admin, two, bucket, pg_env, monkeypatch):
    from datetime import date
    from app.core import financial_years
    from scripts import create_folders
    _year(pg_env, """INSERT INTO core_schema.financial_years (tenant_id, year_code, starts_on, ends_on)
                     SELECT tenant_id, %s, '2027-04-01', '2028-03-31' FROM core_schema.tenants WHERE tenant_code = 'DEMO'""", FUTURE)

    def folders():  # what scripts/create_folders.py would add (it is not run here, so test_folders still sees an empty bucket)
        with psycopg.connect(pg_env, row_factory=dict_row) as c:
            return create_folders.wanted(c)

    try:
        before = {o.key for o in bucket.objects.all()}
        r = start(client, admin, client_id=two[0], module="gst", category="acknowledgement", financial_year=FUTURE)
        assert r.status_code == 409 and "starts on 01 Apr 2027" in r.json()["detail"], r.text
        assert {o.key for o in bucket.objects.all()} == before  # nothing was stored, not even in _incoming/
        assert upload(client, admin, client_id=two[0], module="gst", category="acknowledgement", financial_year="2026-27")["upload_status"] == "available"  # the current year works

        assert not [f for f in folders() if "/FY_2027_2028/" in f]  # no folders made too early

        # rollover: once the year has begun it is used like any other year, and gets its folders
        monkeypatch.setattr(financial_years, "today", lambda: date(2027, 4, 1))
        with psycopg.connect(pg_env, row_factory=dict_row) as c:
            firm = c.execute("SELECT tenant_id FROM core_schema.tenants WHERE tenant_code = 'DEMO'").fetchone()["tenant_id"]
            assert financial_years.require_open(c, firm, FUTURE) is None  # uploads into it are allowed now
        assert [f for f in folders() if "/FY_2027_2028/clients/" in f]
    finally:  # the next tests see only the sample years again (no document was saved in it)
        _year(pg_env, "DELETE FROM core_schema.financial_years WHERE year_code = %s", FUTURE)
