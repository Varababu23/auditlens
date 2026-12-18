"""Automated storage maintenance: periodic Parquet chat export, abandoned-upload timeout, and retention purge."""
import asyncio
import logging
import time
from typing import Any, Dict, List

from app.core import db
from app.core.config import get_settings
from app.core.storage import s3
from app.core.storage.keys import incoming_key
from app.modules.communication import archive

log = logging.getLogger("auditlens.storage.jobs")


def run_parquet_export() -> List[str]:
    """Exports unarchived chat messages to S3 Parquet files, skipping cleanly if already locked or S3 is unconfigured."""
    try:
        s3.location()
        return archive.export()
    except s3.StorageNotConfigured:
        return []
    except RuntimeError as exc:
        if "Another export is running" in str(exc):
            log.debug("Parquet export skipped: another worker holds the advisory lock")
            return []
        log.warning("Parquet export aborted: %s", exc)
        return []
    except s3.StorageError as exc:
        log.warning("Parquet export failed talking to S3: %s", exc.__cause__ or exc)
        return []


def fail_abandoned_uploads(older_than_hours: int = 24) -> int:
    """Marks timed-out pending/scanning uploads as failed and discards leftover _incoming/ objects."""
    with db.tx() as conn:
        rows = conn.execute(
            """UPDATE document_schema.document_versions
                  SET upload_status = 'failed', updated_at = now(), row_version = row_version + 1
                WHERE upload_status IN ('pending', 'scanning')
                  AND updated_at < now() - make_interval(hours => %s)
               RETURNING version_id, document_id, version_number""",
            (older_than_hours,),
        ).fetchall()
        first_docs = [r["document_id"] for r in rows if r["version_number"] == 1]
        if first_docs:
            conn.execute(
                """UPDATE document_schema.documents
                      SET upload_status = 'failed',
                          upload_error = COALESCE(upload_error, 'Upload timed out before completion'),
                          updated_at = now(),
                          row_version = row_version + 1
                    WHERE document_id = ANY(%s) AND upload_status IN ('pending', 'scanning')""",
                (first_docs,),
            )

    if rows:
        try:
            s3.location()
            for r in rows:
                s3.discard(incoming_key(r["version_id"]))
        except s3.StorageNotConfigured:
            pass
    return len(rows)


def purge_expired_documents(limit: int = 100) -> int:
    """Removes S3 objects for soft-deleted documents past retention_until and records purged_at."""
    try:
        s3.location()
    except s3.StorageNotConfigured:
        return 0

    with db.tx() as conn:
        docs = conn.execute(
            """SELECT document_id
                 FROM document_schema.documents
                WHERE is_deleted
                  AND purged_at IS NULL
                  AND storage_bucket IS NOT NULL
                  AND retention_until IS NOT NULL
                  AND retention_until <= CURRENT_DATE
                ORDER BY retention_until, document_id
                LIMIT %s""",
            (limit,),
        ).fetchall()
        if not docs:
            return 0
        doc_ids = [d["document_id"] for d in docs]
        versions = conn.execute(
            """SELECT version_id, document_id, file_path
                 FROM document_schema.document_versions
                WHERE document_id = ANY(%s)
                  AND purged_at IS NULL
                  AND storage_bucket IS NOT NULL""",
            (doc_ids,),
        ).fetchall()

    by_doc: Dict[Any, List[Dict[str, Any]]] = {d_id: [] for d_id in doc_ids}
    for v in versions:
        by_doc.setdefault(v["document_id"], []).append(v)

    purged_docs: List[Any] = []
    purged_versions: List[Any] = []
    for doc_id, vers in by_doc.items():
        ok = True
        for v in vers:
            try:
                s3.delete(v["file_path"])
                purged_versions.append(v["version_id"])
            except s3.StorageError as exc:
                log.warning("Could not delete %s for purge: %s", v["file_path"], exc.__cause__ or exc)
                ok = False
                break
        if ok:
            purged_docs.append(doc_id)

    if purged_versions or purged_docs:
        with db.tx() as conn:
            if purged_versions:
                conn.execute(
                    """UPDATE document_schema.document_versions
                          SET purged_at = now(), updated_at = now(), row_version = row_version + 1
                        WHERE version_id = ANY(%s) AND purged_at IS NULL""",
                    (purged_versions,),
                )
            if purged_docs:
                conn.execute(
                    """UPDATE document_schema.documents
                          SET purged_at = now(), updated_at = now(), row_version = row_version + 1
                        WHERE document_id = ANY(%s) AND purged_at IS NULL""",
                    (purged_docs,),
                )
    return len(purged_docs)


def run_once(run_cleanup: bool = True) -> Dict[str, Any]:
    """Executes one full cycle of Parquet export and optional S3 retention/abandoned-upload cleanup."""
    settings = get_settings()
    exported = run_parquet_export()
    abandoned_failed = fail_abandoned_uploads(settings.abandoned_upload_hours) if run_cleanup else 0
    purged = purge_expired_documents() if run_cleanup else 0
    if exported or abandoned_failed or purged:
        log.info("Storage jobs: exported=%d parquet file(s), abandoned_failed=%d, purged=%d", len(exported), abandoned_failed, purged)
    return {"exported": exported, "abandoned_failed": abandoned_failed, "purged": purged}


async def scheduler_loop(stop_event: asyncio.Event, startup_delay_seconds: float = 5.0) -> None:
    """Runs Parquet export and S3 cleanup periodically until stop_event is set."""
    settings = get_settings()
    export_every = max(15, settings.parquet_export_interval_seconds)
    cleanup_every = max(60, settings.storage_cleanup_interval_seconds)
    last_cleanup = 0.0

    try:
        await asyncio.wait_for(stop_event.wait(), timeout=startup_delay_seconds)
        return
    except asyncio.TimeoutError:
        pass

    while not stop_event.is_set():
        now = time.monotonic()
        need_cleanup = (now - last_cleanup) >= cleanup_every
        try:
            await asyncio.to_thread(run_once, need_cleanup)
            if need_cleanup:
                last_cleanup = now
        except asyncio.CancelledError:
            raise
        except Exception:
            log.exception("Storage background job cycle failed")

        try:
            await asyncio.wait_for(stop_event.wait(), timeout=export_every)
        except asyncio.TimeoutError:
            continue


if __name__ == "__main__":
    logging.basicConfig(level=logging.INFO, format="%(asctime)s %(levelname)s %(name)s: %(message)s")
    try:
        print(run_once(run_cleanup=True))
    finally:
        db.close_pool()
