"""TDS, audit, notices, portal logins, firm details and the compliance score."""
from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException

from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.modules.compliance import gst

CLIENT = "COALESCE(o.trade_name, o.legal_name)"
LEADS = ("admin", "super_admin")
NATURE = {"192": "Salary", "194C": "Payments to contractors", "194J": "Professional or technical services", "194I": "Rent", "194H": "Commission or brokerage", "195": "Payments to non-residents"}


def list_tds(conn: psycopg.Connection, actor: CurrentUser, where: str = "", params: Optional[list] = None) -> List[Dict[str, Any]]:
    # Due dates: 31 July, 31 October and 31 January; 31 May for the last quarter.
    return conn.execute(f"""SELECT x.*, CASE WHEN x.raw_status <> 'filed' AND x.due_date < current_date THEN 'overdue' ELSE x.raw_status END AS status FROM (
        SELECT r.tds_return_id AS id, r.organization_id AS client_id, {CLIENT} AS client_name, o.legal_name, r.tan, r.form_type AS return_type, r.quarter || ' FY ' || r.financial_year AS quarter,
               r.quarter AS quarter_code, r.financial_year, r.status AS raw_status, r.filing_date AS filed_date, r.ack_no, u.full_name AS assigned_to,
               (left(r.financial_year, 4)::int + CASE WHEN r.quarter IN ('Q3', 'Q4') THEN 1 ELSE 0 END || CASE r.quarter WHEN 'Q1' THEN '-07-31' WHEN 'Q2' THEN '-10-31' WHEN 'Q3' THEN '-01-31' ELSE '-05-31' END)::date AS due_date,
               (SELECT count(*) FROM compliance_schema.tds_deductee_details d WHERE d.tds_return_id = r.tds_return_id) AS deductees,
               (SELECT COALESCE(sum(d.tds_deducted), 0) FROM compliance_schema.tds_deductee_details d WHERE d.tds_return_id = r.tds_return_id) AS total_tds
          FROM compliance_schema.tds_returns r JOIN core_schema.organizations o USING (organization_id) LEFT JOIN core_schema.users u ON u.user_id = r.assigned_to
         WHERE r.tenant_id = %s AND NOT o.is_deleted {where}) x ORDER BY x.due_date DESC, x.client_name""", [actor.tenant_id] + (params or [])).fetchall()


def get_tds(conn: psycopg.Connection, actor: CurrentUser, rid: UUID) -> Dict[str, Any]:
    rows = list_tds(conn, actor, " AND r.tds_return_id = %s", [rid])
    if not rows:
        raise HTTPException(404, "TDS return not found")
    r = rows[0]
    r["deductor"] = conn.execute("""SELECT o.legal_name AS name, o.organization_type AS category, o.pan_number AS pan, concat_ws(', ', a.address_line_1, a.city, a.state) AS address FROM core_schema.organizations o
                                     LEFT JOIN LATERAL (SELECT * FROM core_schema.organization_addresses x WHERE x.organization_id = o.organization_id AND NOT x.is_deleted ORDER BY x.created_at LIMIT 1) a ON true
                                    WHERE o.organization_id = %s""", (r["client_id"],)).fetchone()
    r["challans"] = conn.execute("""SELECT tds_challan_id AS id, bsr_code, challan_date, challan_no, minor_head, tds_amount, interest, late_fee, deposit_amount FROM compliance_schema.tds_challans
                                     WHERE tds_return_id = %s ORDER BY challan_date""", (rid,)).fetchall()
    r["deductee_rows"] = conn.execute("""SELECT d.deductee_id AS id, d.deductee_name, d.pan, d.section_code, d.amount_paid, d.tds_deducted, d.tds_rate, c.challan_no FROM compliance_schema.tds_deductee_details d
                                          LEFT JOIN compliance_schema.tds_challans c USING (tds_challan_id) WHERE d.tds_return_id = %s ORDER BY d.deductee_name""", (rid,)).fetchall()
    sections: Dict[str, Dict[str, Any]] = {}
    for d in r["deductee_rows"]:
        s = sections.setdefault(d["section_code"], {"section": d["section_code"], "nature": NATURE.get(d["section_code"] or "", "Other payments"), "amount": 0, "tds": 0, "rate": d["tds_rate"]})
        s["amount"] += d["amount_paid"] or 0
        s["tds"] += d["tds_deducted"] or 0
    r["sections"] = list(sections.values())
    r["total_amount"] = sum(s["amount"] for s in r["sections"])
    r["total_deposited"] = sum(c["deposit_amount"] or 0 for c in r["challans"])
    return r


def portal_logins(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    """The password itself is never sent to the browser."""
    return conn.execute("""SELECT credential_id AS id, organization_id AS client_id, portal_type, portal_username AS username, encrypted_password IS NOT NULL AS has_password, credential_status AS status
                             FROM compliance_schema.portal_credentials WHERE tenant_id = %s AND NOT is_deleted ORDER BY credential_id""", (actor.tenant_id,)).fetchall()


def tans(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    return conn.execute("""SELECT organization_id AS client_id, tan_number AS tan FROM compliance_schema.tds_configurations c JOIN core_schema.organizations o USING (organization_id)
                            WHERE o.tenant_id = %s AND NOT c.is_deleted ORDER BY c.created_at""", (actor.tenant_id,)).fetchall()


# ---------------- notices ----------------
def list_notices(conn: psycopg.Connection, actor: CurrentUser, where: str = "", params: Optional[list] = None) -> List[Dict[str, Any]]:
    return conn.execute(f"""SELECT n.notice_id AS id, n.notice_no, n.organization_id AS client_id, {CLIENT} AS client_name, n.notice_type AS type, n.notice_sub_type AS sub_type, n.subject, n.notice_date AS received_date,
               n.response_due_date AS due_date, n.severity AS priority, n.issuing_authority AS authority, n.workflow_stage, u.full_name AS assigned_to,
               CASE WHEN n.status = 'closed' THEN 'closed' WHEN n.response_due_date < current_date THEN 'overdue' ELSE COALESCE(n.workflow_stage, n.status) END AS status
          FROM notice_schema.notices n JOIN core_schema.organizations o USING (organization_id) LEFT JOIN core_schema.users u ON u.user_id = n.assigned_to
         WHERE n.tenant_id = %s AND NOT n.is_deleted AND NOT o.is_deleted {where} ORDER BY n.response_due_date DESC""", [actor.tenant_id] + (params or [])).fetchall()


# ---------------- audit ----------------
_AUDIT = f"""SELECT a.audit_engagement_id AS id, a.organization_id AS client_id, {CLIENT} AS client_name, o.legal_name AS client, o.pan_number AS pan, o.cin_number AS cin, a.audit_code, a.audit_type AS type,
       a.financial_year, a.audit_period_from, a.audit_period_to, a.audit_status AS status, a.risk_level, a.target_completion_date AS due_date, a.completion_percentage AS progress,
       a.materiality_overall, a.materiality_performance, a.materiality_trivial, a.assigned_partner_id, a.assigned_manager_id, a.assigned_auditor_id,
       p.full_name AS partner, m.full_name AS manager, s.full_name AS auditor,
       (SELECT g.gstin_number FROM compliance_schema.gst_registrations g WHERE g.organization_id = a.organization_id AND NOT g.is_deleted ORDER BY g.gst_registration_id LIMIT 1) AS gstin,
       GREATEST(0, 100 - (SELECT COALESCE(sum(CASE b.severity WHEN 'critical' THEN 20 WHEN 'high' THEN 10 WHEN 'medium' THEN 5 ELSE 2 END), 0) FROM audit_schema.audit_observations b
                           WHERE b.audit_engagement_id = a.audit_engagement_id AND b.status <> 'resolved' AND NOT b.is_deleted)) AS health_score
  FROM audit_schema.audit_engagements a JOIN core_schema.organizations o USING (organization_id) LEFT JOIN core_schema.users p ON p.user_id = a.assigned_partner_id
  LEFT JOIN core_schema.users m ON m.user_id = a.assigned_manager_id LEFT JOIN core_schema.users s ON s.user_id = a.assigned_auditor_id
 WHERE a.tenant_id = %s AND NOT a.is_deleted AND NOT o.is_deleted"""


def list_audits(conn: psycopg.Connection, actor: CurrentUser, where: str = "", params: Optional[list] = None) -> List[Dict[str, Any]]:
    return conn.execute(_AUDIT + where + " ORDER BY a.audit_engagement_id", [actor.tenant_id] + (params or [])).fetchall()


def _audit(conn, actor, aid: UUID) -> Dict[str, Any]:
    rows = list_audits(conn, actor, " AND a.audit_engagement_id = %s", [aid])
    if not rows:
        raise HTTPException(404, "Audit not found")
    return rows[0]


def get_audit(conn: psycopg.Connection, actor: CurrentUser, aid: UUID) -> Dict[str, Any]:
    a = _audit(conn, actor, aid)
    q = lambda s, *p: conn.execute(s, p or (aid,)).fetchall()  # noqa: E731
    a["stages"] = q("SELECT stage_id AS id, stage_name AS name, status FROM audit_schema.audit_stages WHERE audit_engagement_id = %s ORDER BY stage_order")
    a["clauses"] = q("""SELECT c.clause_id AS id, c.clause_number AS no, c.clause_title AS title, c.audit_area AS area, c.risk_category AS risk, c.clause_status AS status, c.completion_percentage AS pct, c.remarks AS comment,
                               (SELECT count(*) FROM audit_schema.audit_evidence e WHERE e.clause_id = c.clause_id) AS evidence,
                               (SELECT count(*) FROM audit_schema.audit_observations b WHERE b.clause_id = c.clause_id AND NOT b.is_deleted) AS observations
                          FROM audit_schema.audit_clauses c WHERE c.audit_engagement_id = %s AND NOT c.is_deleted ORDER BY c.clause_id""")
    a["observations"] = q("""SELECT b.observation_id AS id, b.observation_number AS no, b.observation_title AS title, b.observation_description AS description, b.severity, b.audit_area AS area, b.status,
                                    COALESCE(b.management_response, '') AS response, b.target_resolution_date AS due, u.full_name AS owner
                               FROM audit_schema.audit_observations b LEFT JOIN core_schema.users u ON u.user_id = b.assigned_to WHERE b.audit_engagement_id = %s AND NOT b.is_deleted ORDER BY b.observation_number""")
    a["risks"] = q("SELECT assessment_id AS id, area, likelihood, impact, risk_score AS score, overall_risk, inherent_risk, control_risk, detection_risk, COALESCE(remarks, '') AS comment FROM audit_schema.audit_risk_assessments WHERE audit_engagement_id = %s ORDER BY risk_score DESC")
    a["papers"] = q("""SELECT w.paper_id AS id, w.paper_ref AS ref, w.title, w.description, w.status, p.full_name AS preparer, r.full_name AS reviewer, w.document_id, d.document_name
                         FROM audit_schema.audit_working_papers w LEFT JOIN core_schema.users p ON p.user_id = w.prepared_by LEFT JOIN core_schema.users r ON r.user_id = w.reviewed_by
                         LEFT JOIN document_schema.documents d USING (document_id) WHERE w.audit_engagement_id = %s ORDER BY w.paper_ref""")
    a["sign_offs"] = q("SELECT s.sign_off_id AS id, s.sign_off_level AS level, u.full_name AS name, s.signed_at, s.comments FROM audit_schema.audit_sign_offs s JOIN core_schema.users u ON u.user_id = s.signed_by WHERE s.audit_engagement_id = %s ORDER BY s.signed_at")
    a["answers"] = q("""SELECT n.questionnaire_id AS id, n.section, n.question_text AS question, n.question_type AS type, r.response_value AS answer, r.documentation, r.location, r.remarks, u.full_name AS answered_by, r.responded_at
                          FROM audit_schema.audit_questionnaires n LEFT JOIN LATERAL (SELECT * FROM audit_schema.audit_questionnaire_responses x WHERE x.questionnaire_id = n.questionnaire_id ORDER BY x.responded_at DESC LIMIT 1) r ON true
                          LEFT JOIN core_schema.users u ON u.user_id = r.responded_by WHERE n.audit_engagement_id = %s ORDER BY n.questionnaire_id""")
    a["documents"] = q("""SELECT i.item_id AS id, i.document_name AS name, i.is_received AS received, i.document_id, r.due_date, r.title AS request, u.full_name AS contact FROM document_schema.document_request_items i
                            JOIN document_schema.document_requests r USING (request_id) LEFT JOIN core_schema.users u ON u.user_id = r.requested_by
                           WHERE r.audit_engagement_id = %s AND NOT r.is_deleted ORDER BY i.item_id""")
    # ids start at 1 in every table, so each kind of record is matched on its own
    found = [("audit_engagement", aid)] + [(t, x["id"]) for t, k in (("audit_clause", "clauses"), ("audit_observation", "observations"), ("audit_paper", "papers")) for x in a[k]]
    a["activity"] = conn.execute("""SELECT l.action, l.entity_type, l.new_values, l.created_at, u.full_name AS name FROM security_schema.activity_logs l
                                      JOIN unnest(%s::text[], %s::uuid[]) f(kind, id) ON f.kind = l.entity_type AND f.id = l.entity_id LEFT JOIN core_schema.users u USING (user_id)
                                     WHERE l.tenant_id = %s ORDER BY l.created_at DESC LIMIT 10""", ([t for t, _ in found], [i for _, i in found], actor.tenant_id)).fetchall()
    return a


def add_observation(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, d) -> Dict[str, Any]:
    _open_audit(conn, actor, aid)
    if d.clause_id and conn.execute("SELECT 1 FROM audit_schema.audit_clauses WHERE clause_id = %s AND audit_engagement_id = %s", (d.clause_id, aid)).fetchone() is None:
        raise HTTPException(404, "Clause not found")
    conn.execute("SELECT pg_advisory_xact_lock(hashtext('observation_number'))")
    n = conn.execute("SELECT COALESCE(max(substring(observation_number FROM '[0-9]+$')::int), 0) + 1 AS n FROM audit_schema.audit_observations WHERE observation_number ~ '^OBS-[0-9]{4}-[0-9]+$'").fetchone()["n"]
    oid = conn.execute("""INSERT INTO audit_schema.audit_observations (tenant_id, audit_engagement_id, clause_id, observation_number, observation_title, observation_description, observation_type, severity, risk_rating,
                                 status, audit_area, assigned_to, target_resolution_date, created_by)
                          VALUES (%s,%s,%s,'OBS-' || to_char(now(), 'YYYY') || '-' || lpad(%s::text, 3, '0'),%s,%s,'finding',%s,%s,'open',%s,%s,%s,%s) RETURNING observation_id""",
                       (actor.tenant_id, aid, d.clause_id, n, d.title, d.description or d.title, d.severity, "high" if d.severity == "critical" else d.severity, d.area, actor.id, d.due, actor.id)).fetchone()["observation_id"]
    log_activity(conn, actor.tenant_id, actor.id, "audit_observation", oid, "create", None, {"title": d.title})
    return get_audit(conn, actor, aid)


def update_observation(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, oid: UUID, d) -> Dict[str, Any]:
    _open_audit(conn, actor, aid)
    row = conn.execute("""UPDATE audit_schema.audit_observations SET management_response = COALESCE(%s, management_response), status = COALESCE(%s, status), updated_by = %s, updated_at = now(), row_version = row_version + 1,
                                 actual_resolution_date = CASE WHEN COALESCE(%s, status) = 'resolved' THEN COALESCE(actual_resolution_date, current_date) END
                           WHERE observation_id = %s AND audit_engagement_id = %s AND NOT is_deleted RETURNING observation_title""", (d.response, d.status, actor.id, d.status, oid, aid)).fetchone()
    if row is None:
        raise HTTPException(404, "Observation not found")
    log_activity(conn, actor.tenant_id, actor.id, "audit_observation", oid, "update", None, {"title": row["observation_title"], **d.model_dump(exclude_none=True)})
    return get_audit(conn, actor, aid)


def update_clause(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, cid: UUID, d) -> Dict[str, Any]:
    _open_audit(conn, actor, aid)
    pct = {"completed": 100, "not_applicable": 100, "pending": 0}.get(d.status or "")
    row = conn.execute("""UPDATE audit_schema.audit_clauses SET clause_status = COALESCE(%s, clause_status), remarks = COALESCE(%s, remarks), completion_percentage = COALESCE(%s, completion_percentage), updated_at = now()
                           WHERE clause_id = %s AND audit_engagement_id = %s AND NOT is_deleted RETURNING clause_title""", (d.status, d.comment, pct, cid, aid)).fetchone()
    if row is None:
        raise HTTPException(404, "Clause not found")
    log_activity(conn, actor.tenant_id, actor.id, "audit_clause", cid, "update", None, {"title": row["clause_title"], **d.model_dump(exclude_none=True)})
    return get_audit(conn, actor, aid)


def add_paper(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, d) -> Dict[str, Any]:
    a = _open_audit(conn, actor, aid)
    n = conn.execute("SELECT count(*) + 1 AS n FROM audit_schema.audit_working_papers WHERE audit_engagement_id = %s", (aid,)).fetchone()["n"]
    pid = conn.execute("""INSERT INTO audit_schema.audit_working_papers (audit_engagement_id, stage_id, paper_ref, title, description, prepared_by, reviewed_by, status)
                          VALUES (%s, (SELECT stage_id FROM audit_schema.audit_stages WHERE audit_engagement_id = %s AND stage_name = 'Working Papers'), 'WP-' || lpad(%s::text, 2, '0'), %s, %s, %s, %s, 'draft') RETURNING paper_id""",
                       (aid, aid, n, d.title, d.description, actor.id, a["assigned_manager_id"])).fetchone()["paper_id"]
    log_activity(conn, actor.tenant_id, actor.id, "audit_paper", pid, "create", None, {"title": d.title})
    return get_audit(conn, actor, aid)


def save_answer(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, d) -> Dict[str, Any]:
    _open_audit(conn, actor, aid)
    q = conn.execute("SELECT questionnaire_id FROM audit_schema.audit_questionnaires WHERE audit_engagement_id = %s AND section = %s AND question_text = %s", (aid, d.section, d.question)).fetchone()
    qid = q["questionnaire_id"] if q else conn.execute("INSERT INTO audit_schema.audit_questionnaires (audit_engagement_id, section, question_text, question_type) VALUES (%s,%s,%s,%s) RETURNING questionnaire_id",
                                                       (aid, d.section, d.question, d.type)).fetchone()["questionnaire_id"]
    values = (d.answer, d.documentation or None, d.location or None, d.remarks or None, actor.id)
    if conn.execute("UPDATE audit_schema.audit_questionnaire_responses SET response_value = %s, documentation = %s, location = %s, remarks = %s, responded_by = %s, responded_at = now() WHERE questionnaire_id = %s", (*values, qid)).rowcount == 0 and any(values[:4]):
        conn.execute("INSERT INTO audit_schema.audit_questionnaire_responses (questionnaire_id, audit_engagement_id, response_value, documentation, location, remarks, responded_by, responded_at) VALUES (%s,%s,%s,%s,%s,%s,%s,now())", (qid, aid, *values))
    return get_audit(conn, actor, aid)


def sign_off(conn: psycopg.Connection, actor: CurrentUser, aid: UUID, comments: Optional[str]) -> Dict[str, Any]:
    a = _open_audit(conn, actor, aid)
    level = "partner" if actor.id == a["assigned_partner_id"] else "manager" if actor.id == a["assigned_manager_id"] else "auditor" if actor.id == a["assigned_auditor_id"] else None
    if level is None:
        raise HTTPException(403, "Only the partner, manager or auditor of this audit can sign it")
    done = {s["sign_off_level"] for s in conn.execute("SELECT sign_off_level FROM audit_schema.audit_sign_offs WHERE audit_engagement_id = %s", (aid,)).fetchall()}
    if level in done:
        raise HTTPException(409, "You have already signed this audit")
    if level == "partner" and "manager" not in done:
        raise HTTPException(409, "The manager must sign before the partner")
    conn.execute("INSERT INTO audit_schema.audit_sign_offs (audit_engagement_id, signed_by, sign_off_level, signed_at, comments) VALUES (%s,%s,%s,now(),%s)", (aid, actor.id, level, comments))
    log_activity(conn, actor.tenant_id, actor.id, "audit_engagement", aid, "update", None, {"title": f"Signed by {level}"})
    return get_audit(conn, actor, aid)


def complete(conn: psycopg.Connection, actor: CurrentUser, aid: UUID) -> Dict[str, Any]:
    _open_audit(conn, actor, aid)
    a = get_audit(conn, actor, aid)
    if "manager" not in {s["level"] for s in a["sign_offs"]}:  # the firm's rule: the CA's signature is enough, the partner's is optional
        raise HTTPException(409, "The manager (CA) must sign before the audit can be completed" if a["assigned_manager_id"] else "Choose a manager (CA) for this audit first. The manager must sign it.")
    left = [b for b in a["observations"] if b["status"] != "resolved"]
    if left:
        raise HTTPException(409, f"{len(left)} observation(s) are still open")
    conn.execute("UPDATE audit_schema.audit_engagements SET audit_status = 'completed', completion_percentage = 100, actual_completion_date = current_date, updated_at = now() WHERE audit_engagement_id = %s", (aid,))
    conn.execute("UPDATE audit_schema.audit_stages SET status = 'completed', completed_by = COALESCE(completed_by, %s), completed_at = COALESCE(completed_at, now()) WHERE audit_engagement_id = %s AND status <> 'na'", (actor.id, aid))
    log_activity(conn, actor.tenant_id, actor.id, "audit_engagement", aid, "update", None, {"title": "Audit completed"})
    return get_audit(conn, actor, aid)


def _open_audit(conn, actor, aid: UUID) -> Dict[str, Any]:
    a = _audit(conn, actor, aid)
    if a["status"] == "completed":
        raise HTTPException(409, "This audit is completed and can no longer be changed")
    return a


# ---------------- one client, firm, score ----------------
def client_filings(conn: psycopg.Connection, actor: CurrentUser, client_id: UUID) -> Dict[str, Any]:
    return {"gst": gst.list_returns(conn, actor, " AND o.organization_id = %s", [client_id]), "tds": list_tds(conn, actor, " AND o.organization_id = %s", [client_id]),
            "audits": list_audits(conn, actor, " AND a.organization_id = %s", [client_id]), "notices": list_notices(conn, actor, " AND n.organization_id = %s", [client_id])}


def firm(conn: psycopg.Connection, actor: CurrentUser) -> Dict[str, Any]:
    return conn.execute("""SELECT t.company_name AS name, t.company_email AS email, t.max_users, t.storage_limit_gb AS max_storage_gb, s.plan_name AS plan, s.renewal_date, s.expiry_date, s.max_organizations AS max_pans,
               s.amount_paid, s.billing_frequency, s.subscription_status AS plan_status,
               (SELECT count(*) FROM core_schema.organizations o WHERE o.tenant_id = t.tenant_id AND NOT o.is_deleted) AS used_pans,
               (SELECT count(*) FROM core_schema.users u WHERE u.tenant_id = t.tenant_id AND u.is_active AND NOT u.is_deleted) AS active_users,
               (SELECT round(COALESCE(sum(v.file_size_bytes), 0) / 1073741824.0, 3) FROM document_schema.document_versions v JOIN document_schema.documents d USING (document_id) WHERE d.tenant_id = t.tenant_id AND v.storage_bucket IS NOT NULL) AS used_storage_gb
          FROM core_schema.tenants t LEFT JOIN LATERAL (SELECT * FROM billing_schema.subscriptions x WHERE x.tenant_id = t.tenant_id AND NOT x.is_deleted ORDER BY x.start_date DESC LIMIT 1) s ON true
         WHERE t.tenant_id = %s""", (actor.tenant_id,)).fetchone()


def invoices(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    return conn.execute("SELECT invoice_id AS id, invoice_no, amount, status, due_date, paid_at FROM billing_schema.subscription_invoices WHERE tenant_id = %s ORDER BY due_date DESC", (actor.tenant_id,)).fetchall()


def health(conn: psycopg.Connection, actor: CurrentUser) -> Dict[str, Any]:
    """Score = share of a client's returns, notices and work that is not overdue."""
    scores: Dict[UUID, List[int]] = {}
    names = {o["organization_id"]: o["name"] for o in conn.execute(f"SELECT organization_id, {CLIENT} AS name FROM core_schema.organizations o WHERE tenant_id = %s AND NOT is_deleted", (actor.tenant_id,)).fetchall()}
    rows = [*gst.list_returns(conn, actor), *list_tds(conn, actor), *list_notices(conn, actor)]
    rows += conn.execute("""SELECT organization_id AS client_id, CASE WHEN status <> 'done' AND due_date < current_date THEN 'overdue' ELSE status END AS status FROM workflow_schema.tasks
                             WHERE tenant_id = %s AND organization_id IS NOT NULL AND NOT is_deleted""", (actor.tenant_id,)).fetchall()
    for r in rows:
        scores.setdefault(r["client_id"], []).append(0 if r["status"] == "overdue" else 100)
    return {"client_scores": [{"client_id": c, "client_name": names[c], "score": round(sum(v) / len(v))} for c, v in scores.items() if c in names]}
