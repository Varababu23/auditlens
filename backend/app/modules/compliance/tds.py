"""Preparing a TDS return: create a draft, enter challans and deductees, send for review, mark as filed."""
from datetime import date
from typing import Any, Dict, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException
from psycopg import errors as pgerr

from app.core.audit import log_activity
from app.core.deps import CurrentUser

LEADS = ("admin", "super_admin")


def _detail(conn, actor, rid):
    from app.modules.compliance import service
    return service.get_tds(conn, actor, rid)


def _open(conn: psycopg.Connection, actor: CurrentUser, rid: UUID) -> Dict[str, Any]:
    r = conn.execute("SELECT * FROM compliance_schema.tds_returns WHERE tds_return_id = %s AND tenant_id = %s FOR UPDATE", (rid, actor.tenant_id)).fetchone()
    if r is None:
        raise HTTPException(404, "TDS return not found")
    if r["status"] == "filed":
        raise HTTPException(409, "This return is already filed and cannot be changed")
    return r


def create(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    conf = conn.execute("""SELECT c.* FROM compliance_schema.tds_configurations c JOIN core_schema.organizations o USING (organization_id)
                            WHERE c.organization_id = %s AND c.tenant_id = %s AND NOT c.is_deleted AND c.is_active AND NOT o.is_deleted ORDER BY c.tds_configuration_id LIMIT 1 FOR UPDATE OF c""", (d.client_id, actor.tenant_id)).fetchone()
    if conf is None:
        raise HTTPException(422, "This client has no TAN yet. Add it when you onboard the client.")
    if conn.execute("SELECT 1 FROM compliance_schema.tds_returns WHERE organization_id = %s AND tan = %s AND form_type = %s AND quarter = %s AND financial_year = %s",
                    (d.client_id, conf["tan_number"], d.return_type, d.quarter, d.financial_year)).fetchone():
        raise HTTPException(409, "This return already exists")
    rid = conn.execute("""INSERT INTO compliance_schema.tds_returns (tenant_id, organization_id, branch_id, tan, form_type, quarter, financial_year, status, assigned_to, tds_configuration_id)
                          VALUES (%s,%s,%s,%s,%s,%s,%s,'draft',%s,%s) RETURNING tds_return_id""",
                       (actor.tenant_id, d.client_id, conf["branch_id"], conf["tan_number"], d.return_type, d.quarter, d.financial_year, actor.id, conf["tds_configuration_id"])).fetchone()["tds_return_id"]
    log_activity(conn, actor.tenant_id, actor.id, "tds_return", rid, "create", None, {"form": d.return_type, "quarter": d.quarter, "financial_year": d.financial_year})
    return _detail(conn, actor, rid)


def set_status(conn: psycopg.Connection, actor: CurrentUser, rid: UUID, d) -> Dict[str, Any]:
    before = _open(conn, actor, rid)
    if d.status == "filed":
        if actor.role not in LEADS:
            raise HTTPException(403, "Only a CA can mark a return as filed")
        if not (d.acknowledgement_number or "").strip():
            raise HTTPException(422, "Enter the acknowledgement number")
        if d.filed_date and d.filed_date > date.today():
            raise HTTPException(422, "The filing date cannot be in the future")
    conn.execute("UPDATE compliance_schema.tds_returns SET status = %s, ack_no = %s, filing_date = %s, updated_at = now(), row_version = row_version + 1 WHERE tds_return_id = %s",
                 (d.status, d.acknowledgement_number.strip() if d.status == "filed" else None, (d.filed_date or date.today()) if d.status == "filed" else None, rid))
    log_activity(conn, actor.tenant_id, actor.id, "tds_return", rid, "update", {"status": before["status"]}, {"status": d.status})
    return _detail(conn, actor, rid)


def add_challan(conn: psycopg.Connection, actor: CurrentUser, rid: UUID, d) -> Dict[str, Any]:
    _open(conn, actor, rid)
    conn.execute("""INSERT INTO compliance_schema.tds_challans (tds_return_id, bsr_code, challan_date, challan_no, tds_amount, interest, late_fee, deposit_amount, payment_mode, minor_head) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,'online',%s)""",
                 (rid, d.bsr_code, d.challan_date, d.challan_no, d.tds_amount, d.interest, d.late_fee, d.tds_amount + d.interest + d.late_fee, d.minor_head))
    log_activity(conn, actor.tenant_id, actor.id, "tds_return", rid, "update", None, {"added_challan": d.challan_no})
    return _detail(conn, actor, rid)


def add_deductee(conn: psycopg.Connection, actor: CurrentUser, rid: UUID, d) -> Dict[str, Any]:
    _open(conn, actor, rid)
    if d.challan_id and conn.execute("SELECT 1 FROM compliance_schema.tds_challans WHERE tds_challan_id = %s AND tds_return_id = %s", (d.challan_id, rid)).fetchone() is None:
        raise HTTPException(404, "Challan not found")
    if d.tds_deducted > d.amount_paid:
        raise HTTPException(422, "The TDS cannot be more than the amount paid")
    rate = round(d.tds_deducted * 100 / d.amount_paid, 2) if d.amount_paid else None
    conn.execute("INSERT INTO compliance_schema.tds_deductee_details (tds_return_id, tds_challan_id, deductee_name, pan, amount_paid, tds_deducted, tds_rate, section_code) VALUES (%s,%s,%s,%s,%s,%s,%s,%s)",
                 (rid, d.challan_id, d.deductee_name.strip(), d.pan, d.amount_paid, d.tds_deducted, rate, d.section_code.strip()))
    log_activity(conn, actor.tenant_id, actor.id, "tds_return", rid, "update", None, {"added_deductee": d.deductee_name})
    return _detail(conn, actor, rid)


def delete_line(conn: psycopg.Connection, actor: CurrentUser, rid: UUID, kind: str, line_id: UUID) -> Dict[str, Any]:
    _open(conn, actor, rid)
    table, pk = {"challans": ("tds_challans", "tds_challan_id"), "deductees": ("tds_deductee_details", "deductee_id")}[kind]
    try:
        n = conn.execute(f"DELETE FROM compliance_schema.{table} WHERE {pk} = %s AND tds_return_id = %s", (line_id, rid)).rowcount
    except pgerr.ForeignKeyViolation:
        raise HTTPException(409, "Deductees are linked to this challan. Delete them first.")
    if n == 0:
        raise HTTPException(404, "Row not found")
    log_activity(conn, actor.tenant_id, actor.id, "tds_return", rid, "update", {f"deleted_{kind}": str(line_id)})
    return _detail(conn, actor, rid)
