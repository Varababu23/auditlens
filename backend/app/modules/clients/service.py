from typing import Any, Dict, List
from uuid import UUID

import psycopg
from fastapi import HTTPException, status
from psycopg import errors as pgerr

from app.core import subscriptions
from app.core.audit import log_activity
from app.core.deps import CurrentUser, require_right
from app.modules.clients import onboarding
from app.modules.users import service as users_service

# Client (FE type) is assembled from: organizations + head-office branch (gstin) + registered address.
_CLIENT_SQL = """
SELECT o.organization_id AS id, o.tenant_id AS firm_id, o.legal_name, o.trade_name, hq.gstin, o.pan_number AS pan,
       o.primary_contact_name AS contact_name, o.primary_contact_email AS contact_email, o.primary_contact_mobile AS contact_phone,
       ad.address, ad.state, o.relationship_manager_id AS assigned_admin_id, o.assigned_article_id,
       o.gst_enabled, o.tds_enabled, o.audit_enabled, o.is_active, o.created_at, o.updated_at
  FROM core_schema.organizations o
  LEFT JOIN LATERAL (SELECT b.gstin FROM core_schema.branches b WHERE b.organization_id = o.organization_id AND NOT b.is_deleted
                      ORDER BY b.created_at, b.branch_id LIMIT 1) hq ON true
  LEFT JOIN LATERAL (SELECT concat_ws(', ', NULLIF(a.address_line_1,''), NULLIF(a.city,''), NULLIF(a.state,'')) AS address, a.state
                       FROM core_schema.organization_addresses a WHERE a.organization_id = o.organization_id AND NOT a.is_deleted
                      ORDER BY a.created_at, a.address_id LIMIT 1) ad ON true
 WHERE o.tenant_id = %s AND NOT o.is_deleted
"""


def _scope(conn, actor: CurrentUser):
    """Staff see every client of the tenant; a client user only sees linked clients."""
    if actor.role == "client":
        ids = [r["organization_id"] for r in conn.execute(
            "SELECT organization_id FROM core_schema.user_organizations WHERE user_id=%s AND NOT is_deleted", (actor.id,)).fetchall()]
        return " AND o.organization_id = ANY(%s)", [ids]
    return "", []


def _expand(conn, tenant_id, rows: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    ids = {r[k] for r in rows for k in ("assigned_admin_id", "assigned_article_id") if r.get(k)}
    users = {}
    for uid in ids:
        try:
            users[uid] = users_service.get_user(conn, tenant_id, uid)
        except HTTPException:
            pass
    for r in rows:
        for k, out in (("assigned_admin_id", "assigned_admin"), ("assigned_article_id", "assigned_article")):
            if r.get(k) and r[k] in users:
                u = dict(users[r[k]]); u.pop("permissions", None); r[out] = u
        for k in ("trade_name", "gstin", "pan", "address", "state", "assigned_admin_id", "assigned_article_id"):
            if r.get(k) is None:
                r.pop(k, None)
    return rows


def list_clients(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    extra, params = _scope(conn, actor)
    rows = conn.execute(_CLIENT_SQL + extra + " ORDER BY o.created_at DESC", [actor.tenant_id] + params).fetchall()
    return _expand(conn, actor.tenant_id, rows)


def get_client(conn: psycopg.Connection, actor: CurrentUser, client_id: UUID) -> Dict[str, Any]:
    extra, params = _scope(conn, actor)
    row = conn.execute(_CLIENT_SQL + " AND o.organization_id = %s" + extra, [actor.tenant_id, client_id] + params).fetchone()
    if row is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Client not found")
    return _expand(conn, actor.tenant_id, [row])[0]


def _check_people(conn, tenant_id, ca, article):
    for uid, roles, name in ((ca, ["admin", "super_admin"], "CA"), (article, ["article"], "article")):
        if uid and conn.execute("""SELECT 1 FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                                    WHERE u.user_id=%s AND u.tenant_id=%s AND r.role_code = ANY(%s) AND u.is_active AND NOT u.is_deleted""", (uid, tenant_id, roles)).fetchone() is None:
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, f"Choose an active {name} of this firm")


def _unique_name(conn, tenant_id, name: str, pan, client_id=None) -> None:
    """Two clients of a firm with the same legal name (spaces and capitals ignored) must both have a PAN; the PANs then tell
    them apart (two people can share a name). Without a PAN it is taken as the same client. The lock stops two saves at the same moment."""
    key = " ".join(name.split()).lower()
    conn.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"client-name:{tenant_id}:{key}",))
    other = conn.execute("""SELECT organization_id FROM core_schema.organizations WHERE tenant_id = %s AND NOT is_deleted
                              AND lower(regexp_replace(btrim(legal_name), '[[:space:]]+', ' ', 'g')) = %s AND organization_id IS DISTINCT FROM %s AND (pan_number IS NULL OR %s::text IS NULL)""", (tenant_id, key, client_id, pan)).fetchone()
    if other:
        raise HTTPException(status.HTTP_409_CONFLICT, "A client with this legal name already exists. If it is a different client, enter the PAN of both.")


def create_client(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    require_right(conn, actor, "clients", "create")
    _check_people(conn, actor.tenant_id, d.assigned_admin_id, d.assigned_article_id)
    _unique_name(conn, actor.tenant_id, d.legal_name, d.pan)
    try:
        org = conn.execute(
            """INSERT INTO core_schema.organizations
                 (tenant_id, display_name, legal_name, trade_name, organization_type, pan_number,
                  primary_contact_name, primary_contact_email, primary_contact_mobile,
                  relationship_manager_id, assigned_article_id, gst_enabled, tds_enabled, audit_enabled,
                  onboarding_status, activation_ready, is_active, created_by)
               VALUES (%s,%s,%s,%s,'other',%s,%s,%s,%s,%s,%s,%s,%s,%s,'draft',false,%s,%s) RETURNING organization_id""",
            (actor.tenant_id, d.trade_name or d.legal_name, d.legal_name, d.trade_name, d.pan,
             d.contact_name, d.contact_email, d.contact_phone, d.assigned_admin_id, d.assigned_article_id,
             d.gst_enabled, d.tds_enabled, d.audit_enabled, d.is_active, actor.id)).fetchone()
    except pgerr.UniqueViolation:
        raise HTTPException(status.HTTP_409_CONFLICT, "A client with this PAN already exists")
    oid = org["organization_id"]
    if d.is_active:  # a switched-on client takes a place of the firm's PAN limit (refused when full or expired)
        subscriptions.take_place(conn, actor.tenant_id, d.pan, oid, actor.id)
    state_code = d.gstin[:2] if d.gstin and d.gstin[:2].isdigit() else "00"
    try:
        conn.execute(
            """INSERT INTO core_schema.branches (tenant_id, organization_id, branch_name, branch_code, gstin, state_code,
                      is_gst_applicable, is_tds_applicable, is_audit_applicable, is_active, created_by)
               VALUES (%s,%s,'Head Office', 'HO-' || ltrim(right(%s::text, 12), '0'), %s,%s,%s,%s,%s,true,%s)""",
            (actor.tenant_id, oid, oid, d.gstin, state_code, d.gst_enabled, d.tds_enabled, d.audit_enabled, actor.id))
    except pgerr.UniqueViolation:
        raise HTTPException(status.HTTP_409_CONFLICT, "Another client already uses this GSTIN")
    if d.address or d.state:
        conn.execute(
            """INSERT INTO core_schema.organization_addresses (organization_id, address_type, address_line_1, city, state, state_code, country, pincode, is_active, created_by)
               VALUES (%s,'registered',%s,'',%s,%s,'India','',true,%s)""",
            (oid, d.address or "", d.state or "", state_code, actor.id))
    conn.execute(
        """INSERT INTO core_schema.organization_contacts (tenant_id, organization_id, contact_type, name, email, phone, is_primary)
           VALUES (%s,%s,'primary',%s,%s,%s,true)""", (actor.tenant_id, oid, d.contact_name, d.contact_email, d.contact_phone))
    conn.execute(
        """INSERT INTO core_schema.onboarding_status (organization_id, profile_completion_percentage, gst_setup_completed, tds_setup_completed,
                  audit_setup_completed, document_setup_completed, user_setup_completed, branch_setup_completed, engagement_setup_completed,
                  activation_ready, onboarding_stage, created_by)
           VALUES (%s,20,false,false,false,false,false,true,false,false,'profile',%s)""", (oid, actor.id))
    onboarding.save(conn, actor, oid, d)
    log_activity(conn, actor.tenant_id, actor.id, "organization", oid, "create", None, {"legal_name": d.legal_name})
    return get_client(conn, actor, oid)


_FIELD_MAP = {"legal_name": "legal_name", "trade_name": "trade_name", "pan": "pan_number", "contact_name": "primary_contact_name",
              "contact_email": "primary_contact_email", "contact_phone": "primary_contact_mobile",
              "assigned_admin_id": "relationship_manager_id", "assigned_article_id": "assigned_article_id",
              "gst_enabled": "gst_enabled", "tds_enabled": "tds_enabled", "audit_enabled": "audit_enabled", "is_active": "is_active"}


def _update_copies(conn, actor: CurrentUser, client_id: UUID, changed: set) -> None:
    """The main contact, the PAN and the module switches are also kept in other tables."""
    if {"contact_name", "contact_email", "contact_phone"} & changed:
        conn.execute("""UPDATE core_schema.organization_contacts c SET name=o.primary_contact_name, email=o.primary_contact_email, phone=o.primary_contact_mobile, updated_at=now(), row_version=c.row_version+1
                          FROM core_schema.organizations o WHERE o.organization_id=c.organization_id AND c.organization_id=%s AND c.is_primary AND NOT c.is_deleted""", (client_id,))
    if "pan" in changed:
        conn.execute("""UPDATE core_schema.organization_registrations r SET registration_number=o.pan_number, updated_by=%s, updated_at=now(), row_version=r.row_version+1
                          FROM core_schema.organizations o WHERE o.organization_id=r.organization_id AND r.organization_id=%s AND r.registration_type='PAN' AND NOT r.is_deleted""", (actor.id, client_id))
    if {"gst_enabled", "tds_enabled", "audit_enabled"} & changed:
        conn.execute("""UPDATE core_schema.branches b SET is_gst_applicable=o.gst_enabled, is_tds_applicable=o.tds_enabled, is_audit_applicable=o.audit_enabled, updated_at=now()
                          FROM core_schema.organizations o WHERE o.organization_id=b.organization_id AND b.organization_id=%s AND NOT b.is_deleted""", (client_id,))


def _recount(conn, actor: CurrentUser, client_id: UUID, before: Dict[str, Any], ch: Dict[str, Any]) -> None:
    """Switching a client off frees its place of the PAN limit; switching it on, or a new PAN, takes one (refused when full or expired)."""
    was_on, now_on = bool(before.get("is_active")), bool(before.get("is_active") if ch.get("is_active") is None else ch["is_active"])
    old_pan, new_pan = before.get("pan"), (ch["pan"] if "pan" in ch else before.get("pan"))
    if was_on and old_pan and (not now_on or new_pan != old_pan):
        subscriptions.free_place(conn, actor.tenant_id, client_id, "client switched off" if not now_on else "PAN changed")
    if now_on and new_pan and (not was_on or new_pan != old_pan):
        subscriptions.take_place(conn, actor.tenant_id, new_pan, client_id, actor.id)


def pan_limit(conn: psycopg.Connection, actor: CurrentUser) -> Dict[str, Any]:
    return subscriptions.usage(conn, actor.tenant_id)


def update_client(conn: psycopg.Connection, actor: CurrentUser, client_id: UUID, d) -> Dict[str, Any]:
    before = get_client(conn, actor, client_id)
    require_right(conn, actor, "clients", "edit")
    ch = d.model_dump(exclude_unset=True)
    if "pan" in ch and ch["pan"] is None and before.get("pan"):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "The PAN is required and cannot be removed")
    _check_people(conn, actor.tenant_id, ch.get("assigned_admin_id"), ch.get("assigned_article_id"))
    if ch.get("legal_name"):
        _unique_name(conn, actor.tenant_id, ch["legal_name"], ch["pan"] if "pan" in ch else before.get("pan"), client_id)
    sets, vals = [], []
    for k, v in ch.items():
        if k in ("legal_name", "contact_name", "contact_email", "contact_phone", "is_active", "gst_enabled", "tds_enabled", "audit_enabled") and v is None:
            continue
        sets.append(f"{_FIELD_MAP[k]}=%s"); vals.append(v)
    if "legal_name" in ch and ch["legal_name"] and not before.get("trade_name") and "trade_name" not in ch:
        sets.append("display_name=%s"); vals.append(ch["legal_name"])
    if sets:
        sets += ["updated_by=%s", "updated_at=now()", "row_version=row_version+1"]; vals.append(actor.id)
        try:
            conn.execute(f"UPDATE core_schema.organizations SET {', '.join(sets)} WHERE organization_id=%s AND tenant_id=%s", vals + [client_id, actor.tenant_id])
        except pgerr.UniqueViolation:
            raise HTTPException(status.HTTP_409_CONFLICT, "A client with this PAN already exists")
        _update_copies(conn, actor, client_id, set(ch))
        _recount(conn, actor, client_id, before, ch)
        log_activity(conn, actor.tenant_id, actor.id, "organization", client_id, "update",
                     {k: before.get(k) for k in ch}, ch)
    return get_client(conn, actor, client_id)


def client_activity(conn: psycopg.Connection, actor: CurrentUser, client_id: UUID) -> List[Dict[str, Any]]:
    get_client(conn, actor, client_id)
    return conn.execute(
        """SELECT a.activity_id AS id, a.action, a.user_id, u.full_name AS user_name, a.old_values, a.new_values, a.created_at
             FROM security_schema.activity_logs a LEFT JOIN core_schema.users u ON u.user_id = a.user_id
            WHERE a.tenant_id=%s AND a.entity_type='organization' AND a.entity_id=%s ORDER BY a.created_at DESC LIMIT 200""",
        (actor.tenant_id, client_id)).fetchall()
