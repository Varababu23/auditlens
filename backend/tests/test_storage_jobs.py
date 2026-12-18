"""Unit tests for automated storage background jobs (Parquet export, abandoned uploads, retention purge)."""
import asyncio
import os
from contextlib import contextmanager
from uuid import UUID

os.environ.setdefault("DATABASE_URL", "postgresql://test:test@localhost:5432/test")
os.environ.setdefault("JWT_SECRET", "test-secret-test-secret-test-secret-1234")

from app.core.storage import jobs, s3
from app.core.storage.keys import incoming_key


class _FakeResult:
    def __init__(self, rows=None):
        self._rows = rows or []

    def fetchall(self):
        return self._rows


class _FakeConn:
    def __init__(self, handler):
        self._handler = handler
        self.calls = []

    def execute(self, sql, params=()):
        self.calls.append((sql, params))
        return _FakeResult(self._handler(sql, params))


def _patch_tx(monkeypatch, handlers):
    conns = []

    @contextmanager
    def fake_tx():
        idx = len(conns)
        fn = handlers[idx] if idx < len(handlers) else (lambda *_: [])
        c = _FakeConn(fn)
        conns.append(c)
        yield c

    monkeypatch.setattr(jobs.db, "tx", fake_tx)
    return conns


def test_run_parquet_export_handles_unconfigured_locked_and_errors(monkeypatch):
    monkeypatch.setattr(s3, "location", lambda: (_ for _ in ()).throw(s3.StorageNotConfigured()))
    assert jobs.run_parquet_export() == []

    monkeypatch.setattr(s3, "location", lambda: ("ap-south-1", "auditlens2"))
    monkeypatch.setattr(jobs.archive, "export", lambda: (_ for _ in ()).throw(RuntimeError("Another export is running")))
    assert jobs.run_parquet_export() == []

    monkeypatch.setattr(jobs.archive, "export", lambda: (_ for _ in ()).throw(s3.StorageError("ClientError")))
    assert jobs.run_parquet_export() == []

    expected = ["AuditLens/Acer_Private_Ltd_2/FY_2026_2027/clients/ACER_Client_02_2/communication/parquet/messages/part-000001.parquet"]
    monkeypatch.setattr(jobs.archive, "export", lambda: expected)
    assert jobs.run_parquet_export() == expected


def test_fail_abandoned_uploads_marks_only_v1_parent_and_discards_outside_tx(monkeypatch):
    v1 = UUID("00000000-0000-0000-0000-000000000010")
    v2 = UUID("00000000-0000-0000-0000-000000000011")
    d1 = UUID("00000000-0000-0000-0000-000000000001")
    d2 = UUID("00000000-0000-0000-0000-000000000002")

    in_tx = False
    discarded = []

    @contextmanager
    def fake_tx():
        nonlocal in_tx
        in_tx = True

        def handler(sql, params):
            if "FROM document_schema.document_versions" in sql or "UPDATE document_schema.document_versions" in sql:
                return [
                    {"version_id": v1, "document_id": d1, "version_number": 1},
                    {"version_id": v2, "document_id": d2, "version_number": 2},
                ]
            return []

        yield _FakeConn(handler)
        in_tx = False

    monkeypatch.setattr(jobs.db, "tx", fake_tx)
    monkeypatch.setattr(s3, "location", lambda: ("ap-south-1", "auditlens2"))
    monkeypatch.setattr(s3, "discard", lambda k: (assert_not_in_tx(in_tx), discarded.append(k)))

    assert jobs.fail_abandoned_uploads(24) == 2
    assert discarded == [incoming_key(v1), incoming_key(v2)]


def assert_not_in_tx(in_tx: bool) -> None:
    assert in_tx is False


def test_purge_expired_documents_respects_s3_errors(monkeypatch):
    d_ok = UUID("00000000-0000-0000-0000-000000000001")
    d_err = UUID("00000000-0000-0000-0000-000000000002")
    v_ok = UUID("00000000-0000-0000-0000-000000000010")
    v_err = UUID("00000000-0000-0000-0000-000000000011")

    def select_handler(sql, _params):
        if "FROM document_schema.documents" in sql:
            return [{"document_id": d_ok}, {"document_id": d_err}]
        return [
            {"version_id": v_ok, "document_id": d_ok, "file_path": "AuditLens/ok.pdf"},
            {"version_id": v_err, "document_id": d_err, "file_path": "AuditLens/denied.pdf"},
        ]

    conns = _patch_tx(monkeypatch, [select_handler, lambda *_: []])
    monkeypatch.setattr(s3, "location", lambda: ("ap-south-1", "auditlens2"))

    deleted = []

    def fake_delete(key):
        if "denied" in key:
            raise s3.StorageError("AccessDenied")
        deleted.append(key)

    monkeypatch.setattr(s3, "delete", fake_delete)

    assert jobs.purge_expired_documents() == 1
    assert deleted == ["AuditLens/ok.pdf"]
    update_calls = conns[1].calls
    assert update_calls[0][1] == ([v_ok],)
    assert update_calls[1][1] == ([d_ok],)


def test_run_once_and_scheduler_loop(monkeypatch):
    calls = []
    monkeypatch.setattr(jobs, "run_parquet_export", lambda: (calls.append("export"), ["k1.parquet"])[1])
    monkeypatch.setattr(jobs, "fail_abandoned_uploads", lambda _hrs: (calls.append("abandoned"), 1)[1])
    monkeypatch.setattr(jobs, "purge_expired_documents", lambda: (calls.append("purge"), 2)[1])

    out_no_cleanup = jobs.run_once(run_cleanup=False)
    assert out_no_cleanup == {"exported": ["k1.parquet"], "abandoned_failed": 0, "purged": 0}
    assert calls == ["export"]

    calls.clear()
    out_full = jobs.run_once(run_cleanup=True)
    assert out_full == {"exported": ["k1.parquet"], "abandoned_failed": 1, "purged": 2}
    assert calls == ["export", "abandoned", "purge"]

    async def drive():
        stop = asyncio.Event()
        task = asyncio.create_task(jobs.scheduler_loop(stop, startup_delay_seconds=0.01))
        await asyncio.sleep(0.05)
        stop.set()
        await task

    calls.clear()
    asyncio.run(drive())
    assert "export" in calls
