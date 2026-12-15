"""Starting an audit and keeping its plan, stages, risks, clauses, papers and document requests up to date."""
from typing import Any, Dict, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException

from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.modules.compliance import service as s

STAGES = ["Planning", "Risk Assessment", "Working Papers", "Observations", "Reporting", "Final Sign-off"]
NAMES = {"statutory": "Statutory audit", "tax": "Tax audit", "internal": "Internal audit", "stock": "Stock audit", "gst": "GST audit",
         "transfer_pricing": "Transfer pricing audit", "concurrent": "Concurrent audit", "special_purpose": "Special purpose audit"}
# Starting lists only. The CA must check them against the current law and add what is missing.
CLAUSES = {
    "statutory": [("3(i)(a)", "Fixed Assets — Proper Records"), ("3(ii)(a)", "Inventory — Physical Verification"), ("3(iii)", "Loans — Granted to Parties"),
                  ("3(iv)", "Loans, Investments, Guarantees — Sec 185/186"), ("3(vi)", "Cost Records — Sec 148(1)"), ("3(vii)(a)", "Statutory Dues — Regular Deposit")],
    "tax": [("Cl. 9", "Books of Account — Mode of Maintenance"), ("Cl. 11", "Method of Accounting — Sec 145"), ("Cl. 12", "Method of Valuation of Stock"), ("Cl. 13", "Capital Asset Converted to Stock-in-Trade"),
            ("Cl. 16", "Amounts Credited to P&L but Chargeable u/s 28 to 44D"), ("Cl. 17", "Amount Admissible under Sec 32AC/33AB/33ABA/35"), ("Cl. 18", "Expenditure Debited to P&L — Personal / Capital Nature"),
            ("Cl. 19", "Deductions Allowable u/s 32 — Depreciation"), ("Cl. 21(a)", "Amounts Inadmissible u/s 40A(2) — Related Party Payments"), ("Cl. 21(b)", "Cash Payments Exceeding ₹10,000 — Sec 40A(3)"),
            ("Cl. 26", "Payments to Specified Persons — Sec 40A(2)(b)"), ("Cl. 34(a)", "TDS — Deduction, Deposit and Return Filing"), ("Cl. 34(b)", "Tax Collected at Source — Compliance"),
            ("Cl. 36B", "GST — Turnover Reconciliation"), ("Cl. 44", "GST Expenses — Breakup of Total Expenditure")],
}


def _person(conn, actor, uid: Optional[UUID], roles: str) -> None:
    if uid and conn.execute("SELECT 1 FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.user_id = %s AND u.tenant_id = %s AND u.is_active AND NOT u.is_deleted AND r.role_code = ANY(%s)",
                            (uid, actor.tenant_id, roles.split())).fetchone() is None:
        raise HTTPException(404, "This person cannot be put on the audit")


def create(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    o = conn.execute("""SELECT o.organization_id, b.branch_id FROM core_schema.organizations o JOIN core_schema.branches b USING (organization_id)
                         WHERE o.organization_id = %s AND o.tenant_id = %s AND NOT o.is_deleted AND NOT b.is_deleted ORDER BY b.created_at, b.branch_id LIMIT 1""", (d.client_id, actor.tenant_id)).fetchone()
    if o is None:
        raise HTTPException(404, "Client not found")
    _person(conn, actor, d.manager_id, "admin super_admin")
    _person(conn, actor, d.auditor_id, "article admin super_admin")
    conn.execute("SELECT pg_advisory_xact_lock(hashtext('audit_code'))")
    if conn.execute("SELECT 1 FROM audit_schema.audit_engagements WHERE organization_id = %s AND audit_type = %s AND financial_year = %s AND NOT is_deleted", (d.client_id, d.audit_type, d.financial_year)).fetchone():
        raise HTTPException(409, "This client already has this audit for that year")
    y = int(d.financial_year[:4])
    if d.financial_year[5:] != f"{(y + 1) % 100:02d}":
        raise HTTPException(422, "The financial year must look like 2026-27")
    short, name = d.financial_year[2:4] + d.financial_year[5:], f"{NAMES[d.audit_type]} FY {d.financial_year}"
    code = lambda table, col, p: conn.execute(f"SELECT COALESCE(max(substring({col} FROM '[0-9]+$')::int), 0) + 1 AS n FROM {table} WHERE {col} ~ %s", (f"^{p}-{short}-[0-9]+$",)).fetchone()["n"]  # noqa: E731
    partner = conn.execute("SELECT u.user_id FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.tenant_id = %s AND r.role_code = 'super_admin' AND NOT u.is_deleted ORDER BY u.user_id LIMIT 1", (actor.tenant_id,)).fetchone()["user_id"]
    manager = d.manager_id or actor.id
    start, end = f"{y}-04-01", f"{y + 1}-03-31"
    eng = conn.execute("""INSERT INTO core_schema.engagements (organization_id, branch_id, engagement_code, engagement_name, engagement_type, service_line, financial_year, start_date, end_date, assigned_partner_id, engagement_status, priority_level, is_renewable, is_active, created_by, tenant_id)
                          VALUES (%s,%s,%s,%s,%s,'Audit',%s,%s,%s,%s,'active','medium',true,true,%s,%s) RETURNING engagement_id""",
                       (d.client_id, o["branch_id"], f"ENG-{short}-{code('core_schema.engagements', 'engagement_code', 'ENG'):03d}", name, f"{d.audit_type}_audit", d.financial_year, start, end, partner, actor.id, actor.tenant_id)).fetchone()["engagement_id"]
    aid = conn.execute("""INSERT INTO audit_schema.audit_engagements (tenant_id, organization_id, branch_id, engagement_id, audit_code, audit_name, audit_type, financial_year, audit_period_from, audit_period_to,
                                 internal_audit_required, statutory_audit_required, tax_audit_required, concurrent_audit_required, assigned_partner_id, assigned_manager_id, assigned_auditor_id,
                                 risk_level, audit_status, completion_percentage, review_status, start_date, target_completion_date, created_by)
                          VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,%s,'medium','planning',0,'pending',current_date,%s,%s) RETURNING audit_engagement_id""",
                       (actor.tenant_id, d.client_id, o["branch_id"], eng, f"AUD-{short}-{code('audit_schema.audit_engagements', 'audit_code', 'AUD'):03d}", name, d.audit_type, d.financial_year, start, end,
                        *[d.audit_type == t for t in ("internal", "statutory", "tax", "concurrent")], partner, manager, d.auditor_id, d.due_date, actor.id)).fetchone()["audit_engagement_id"]
    for i, stage in enumerate(STAGES, 1):
        conn.execute("INSERT INTO audit_schema.audit_stages (audit_engagement_id, stage_name, stage_order, status) VALUES (%s,%s,%s,%s)", (aid, stage, i, "in_progress" if i == 1 else "not_started"))
    for no, title in CLAUSES.get(d.audit_type, []):
        _clause(conn, actor, aid, no, title, title.split(" — ")[0][:100], "medium")
    log_activity(conn, actor.tenant_id, actor.id, "audit_engagement", aid, "create", None, {"title": name})
    return s.get_audit(conn, actor, aid)


def _clause(conn, actor, aid, no, title, area, risk) -> UUID:
    return conn.execute("""INSERT INTO audit_schema.audit_clauses (tenant_id, audit_engagement_id, clause_number, clause_title, audit_area, risk_category, mandatory_flag, clause_status, completion_percentage, created_by)
                           VALUES (%s,%s,%s,%s,%s,%s,true,'pending',0,%s) RETURNING clause_id""", (actor.tenant_id, aid, no, title, area, risk, actor.id)).fetchone()["clause_id"]


def add_clause(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, d) -> Dict[str, Any]:
    s._open_audit(conn, actor, aid)
    if conn.execute("SELECT 1 FROM audit_schema.audit_clauses WHERE audit_engagement_id = %s AND clause_number = %s AND NOT is_deleted", (aid, d.no)).fetchone():
        raise HTTPException(409, "This clause number is already in the list")
    cid = _clause(conn, actor, aid, d.no, d.title, d.area or "General", d.risk)
    log_activity(conn, actor.tenant_id, actor.id, "audit_clause", cid, "create", None, {"title": d.title})
    return s.get_audit(conn, actor, aid)


def update_plan(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, d) -> Dict[str, Any]:
    s._open_audit(conn, actor, aid)
    _person(conn, actor, d.assigned_manager_id, "admin super_admin")
    _person(conn, actor, d.assigned_auditor_id, "article admin super_admin")
    new = d.model_dump(exclude_unset=True)
    for col, value in new.items():  # the names come from AuditPlan, never from the request
        conn.execute(f"UPDATE audit_schema.audit_engagements SET {col} = %s, updated_by = %s, updated_at = now(), row_version = row_version + 1 WHERE audit_engagement_id = %s", (value, actor.id, aid))
    log_activity(conn, actor.tenant_id, actor.id, "audit_engagement", aid, "update", None, {"title": "Audit plan", **{k: str(v) for k, v in new.items()}})
    return s.get_audit(conn, actor, aid)


def set_stage(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, stage_id: UUID, status: str) -> Dict[str, Any]:
    s._open_audit(conn, actor, aid)
    row = conn.execute("""UPDATE audit_schema.audit_stages SET status = %s, completed_by = CASE WHEN %s = 'completed' THEN %s END, completed_at = CASE WHEN %s = 'completed' THEN now() END, updated_at = now(), row_version = row_version + 1
                           WHERE stage_id = %s AND audit_engagement_id = %s RETURNING stage_name""", (status, status, actor.id, status, stage_id, aid)).fetchone()
    if row is None:
        raise HTTPException(404, "Stage not found")
    conn.execute("""UPDATE audit_schema.audit_engagements SET audit_status = 'in_progress', updated_at = now(), completion_percentage =
                           (SELECT round(100.0 * sum(CASE status WHEN 'completed' THEN 1 WHEN 'in_progress' THEN 0.5 ELSE 0 END) / greatest(count(*), 1)) FROM audit_schema.audit_stages WHERE audit_engagement_id = %s AND status <> 'na')
                     WHERE audit_engagement_id = %s""", (aid, aid))
    log_activity(conn, actor.tenant_id, actor.id, "audit_engagement", aid, "update", None, {"title": f"{row['stage_name']}: {status.replace('_', ' ')}"})
    return s.get_audit(conn, actor, aid)


def add_risk(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, d) -> Dict[str, Any]:
    s._open_audit(conn, actor, aid)
    score = d.likelihood * d.impact
    overall = "critical" if score >= 20 else "high" if score >= 12 else "medium" if score >= 5 else "low"
    conn.execute("INSERT INTO audit_schema.audit_risk_assessments (audit_engagement_id, area, likelihood, impact, risk_score, overall_risk, remarks) VALUES (%s,%s,%s,%s,%s,%s,%s)", (aid, d.area, d.likelihood, d.impact, score, overall, d.comment))
    log_activity(conn, actor.tenant_id, actor.id, "audit_engagement", aid, "update", None, {"title": f"Risk added: {d.area}"})
    return s.get_audit(conn, actor, aid)


def _document(conn, a: Dict[str, Any], doc: Optional[UUID]) -> None:
    if doc and conn.execute("SELECT 1 FROM document_schema.documents WHERE document_id = %s AND organization_id = %s AND NOT is_deleted", (doc, a["client_id"])).fetchone() is None:
        raise HTTPException(404, "Document not found for this client")


def update_paper(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, pid: UUID, d) -> Dict[str, Any]:
    a = s._open_audit(conn, actor, aid)
    _document(conn, a, d.document_id)
    if d.status == "approved" and actor.role not in s.LEADS:
        raise HTTPException(403, "Only a CA can approve a working paper")
    row = conn.execute("""UPDATE audit_schema.audit_working_papers SET status = COALESCE(%s, status), document_id = COALESCE(%s, document_id), reviewed_by = CASE WHEN %s = 'approved' THEN %s ELSE reviewed_by END, updated_at = now(), row_version = row_version + 1
                           WHERE paper_id = %s AND audit_engagement_id = %s RETURNING title""", (d.status, d.document_id, d.status, actor.id, pid, aid)).fetchone()
    if row is None:
        raise HTTPException(404, "Working paper not found")
    log_activity(conn, actor.tenant_id, actor.id, "audit_paper", pid, "update", None, {"title": row["title"], "status": d.status})
    return s.get_audit(conn, actor, aid)


def ask_document(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, d) -> Dict[str, Any]:
    a = s._open_audit(conn, actor, aid)
    rid = conn.execute("""INSERT INTO document_schema.document_requests (tenant_id, organization_id, branch_id, requested_by, title, due_date, status, audit_engagement_id)
                          VALUES (%s,%s,(SELECT branch_id FROM audit_schema.audit_engagements WHERE audit_engagement_id = %s),%s,%s,%s,'pending',%s) RETURNING request_id""",
                       (actor.tenant_id, a["client_id"], aid, actor.id, d.name, d.due, aid)).fetchone()["request_id"]
    conn.execute("INSERT INTO document_schema.document_request_items (request_id, document_name, is_required, is_received) VALUES (%s,%s,true,false)", (rid, d.name))
    log_activity(conn, actor.tenant_id, actor.id, "audit_engagement", aid, "update", None, {"title": f"Asked for {d.name}"})
    return s.get_audit(conn, actor, aid)


def receive_document(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, item_id: UUID, doc: UUID) -> Dict[str, Any]:
    a = s._open_audit(conn, actor, aid)
    _document(conn, a, doc)
    row = conn.execute("""UPDATE document_schema.document_request_items i SET is_received = true, document_id = %s, received_at = now(), updated_at = now(), row_version = i.row_version + 1 FROM document_schema.document_requests r
                           WHERE i.request_id = r.request_id AND i.item_id = %s AND r.audit_engagement_id = %s RETURNING i.request_id, i.document_name""", (doc, item_id, aid)).fetchone()
    if row is None:
        raise HTTPException(404, "Request not found")
    conn.execute("""UPDATE document_schema.document_requests SET updated_at = now(), status = CASE WHEN EXISTS (SELECT 1 FROM document_schema.document_request_items WHERE request_id = %s AND NOT is_received) THEN 'partial' ELSE 'complete' END WHERE request_id = %s""", (row["request_id"], row["request_id"]))
    log_activity(conn, actor.tenant_id, actor.id, "audit_engagement", aid, "update", None, {"title": f"Received {row['document_name']}"})
    return s.get_audit(conn, actor, aid)
