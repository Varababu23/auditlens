"""Saves everything else the onboarding form collects: address, contacts, branches, registrations, portal logins and choices."""
from typing import Dict, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException
from psycopg import errors as pgerr
from psycopg.types.json import Jsonb

from app.core.deps import CurrentUser
from app.core.secrets import encrypt


def _branch(conn, actor, oid: UUID, name: str, code: str, state_code: str, d, **extra) -> UUID:
    return conn.execute("""INSERT INTO core_schema.branches (tenant_id, organization_id, branch_name, branch_code, gstin, state_code, pan_number, branch_address, is_gst_applicable, is_tds_applicable, is_audit_applicable, is_active, created_by)
                           VALUES (%s,%s,%s, %s || ltrim(right(%s::text, 12), '0'), %s,%s,%s,%s,%s,%s,%s,true,%s) RETURNING branch_id""",
                        (actor.tenant_id, oid, name, code + "-", oid, extra.get("gstin"), state_code, extra.get("pan"), extra.get("address"), d.gst_enabled, d.tds_enabled, d.audit_enabled, actor.id)).fetchone()["branch_id"]


def save(conn: psycopg.Connection, actor: CurrentUser, oid: UUID, d) -> None:
    o = d.details
    if o is None:
        return
    try:
        _save(conn, actor, oid, d, o)
    except pgerr.UniqueViolation as e:
        what = {"uq_branches_tenant_gstin": "this GSTIN", "uq_gst_registrations_tenant_gstin": "this GSTIN", "uq_tds_configurations_tenant_tan": "this TAN", "uq_organizations_tenant_cin": "this CIN",
                "uq_organizations_tenant_llpin": "this LLPIN"}.get(e.diag.constraint_name or "", "these details")
        raise HTTPException(409, f"Another client already uses {what}")


def _save(conn, actor, oid, d, o) -> None:
    conn.execute("""UPDATE core_schema.organizations SET display_name = COALESCE(%s, display_name), organization_type = %s, nature_of_business = %s, industry_type = %s, pan_holder_name = %s, cin_number = %s, llpin = %s, aadhaar_number = %s,
                           incorporation_date = %s, authorized_capital = %s, paid_up_capital = %s, communication_preferences = %s, compliance_configuration = %s, onboarding_status = 'active', activation_ready = true WHERE organization_id = %s""",
                 (o.display_name, o.organization_type, o.nature_of_business, o.industry, o.pan_holder_name, o.cin, o.llpin, o.aadhaar, o.incorporation_date, o.authorized_capital, o.paid_up_capital,
                  Jsonb(o.communication), Jsonb(o.compliance), oid))
    home = conn.execute("SELECT branch_id, gstin, state_code FROM core_schema.branches WHERE organization_id = %s ORDER BY created_at LIMIT 1", (oid,)).fetchone()["branch_id"]
    conn.execute("UPDATE core_schema.branches SET state_code = CASE WHEN state_code = '00' THEN %s ELSE state_code END, branch_address = %s WHERE branch_id = %s", (o.state_code, d.address, home))
    conn.execute("DELETE FROM core_schema.organization_addresses WHERE organization_id = %s", (oid,))  # written again below, with every part of the address

    def address(kind: str, branch: UUID, a, state_code: str) -> None:
        conn.execute("""INSERT INTO core_schema.organization_addresses (organization_id, branch_id, address_type, address_line_1, city, state, state_code, country, pincode, is_active, created_by) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,true,%s)""",
                     (oid, branch, kind, a.address or "", a.city or "", a.state or "", state_code, a.country or "India", a.pincode or "", actor.id))
    address("registered", home, o.place, o.state_code)

    # state code -> branch that has no GSTIN yet
    free: Dict[str, UUID] = {}
    for i, b in enumerate(o.branches, 1):
        bid = _branch(conn, actor, oid, f"Branch {i}" + (f", {b.city}" if b.city else ""), f"BR{i}", b.state_code, d, pan=b.pan, address=b.address)
        address("branch", bid, b, b.state_code)
        free.setdefault(b.state_code, bid)
    for i, g in enumerate(o.gst):
        code = g.gstin[:2]
        branch: Optional[UUID] = home if i == 0 else free.pop(code, None)
        if branch is None:
            branch = _branch(conn, actor, oid, f"GST {code}", f"GST{i + 1}", code, d, gstin=g.gstin)
        else:
            conn.execute("UPDATE core_schema.branches SET gstin = %s, state_code = %s WHERE branch_id = %s", (g.gstin, code, branch))
        secret = encrypt(g.password) if g.password else None
        conn.execute("""INSERT INTO compliance_schema.gst_registrations (tenant_id, organization_id, branch_id, gstin_number, gst_registration_type, legal_name, trade_name, gst_filing_frequency, return_types, e_invoicing_applicable, lut_applicable,
                               export_applicable, reverse_charge_applicable, hsn_summary_required, is_sez_taxpayer, gst_username, encrypted_gst_password, status, created_by) VALUES (%s,%s,%s,%s,%s,%s,%s,%s,%s,false,false,false,false,true,false,%s,%s,'active',%s)""",
                     (actor.tenant_id, oid, branch, g.gstin, g.registration_type, d.legal_name, d.trade_name, g.frequency, Jsonb(["GSTR-1", "GSTR-3B", "GSTR-9"]), g.username, secret, actor.id))
        _registration(conn, actor, oid, branch, "GST", g.gstin, {"type": g.registration_type, "filing_frequency": g.frequency})
        if g.username and g.password:
            _login(conn, actor, oid, branch, "GST", g.username, secret)
    if d.pan:
        _registration(conn, actor, oid, None, "PAN", d.pan, {})
    for r in o.registrations:
        _registration(conn, actor, oid, None, r.type, r.number, r.details)
        if r.type == "TAN" and r.number:
            conn.execute("""INSERT INTO compliance_schema.tds_configurations (tenant_id, organization_id, branch_id, tan_number, salary_tds_applicable, vendor_tds_applicable, contractor_tds_applicable, tds_filing_frequency, payroll_integration, rule_configuration, status, created_by)
                            VALUES (%s,%s,%s,%s,true,true,true,'quarterly',false,'{}','active',%s)""", (actor.tenant_id, oid, home, r.number, actor.id))
        if r.username and r.password:
            _login(conn, actor, oid, home, "TRACES" if r.type == "TAN" else r.type, r.username, encrypt(r.password))
    if o.designation:
        conn.execute("UPDATE core_schema.organization_contacts SET designation = %s WHERE organization_id = %s AND is_primary", (o.designation, oid))
    for c in o.contacts:
        conn.execute("INSERT INTO core_schema.organization_contacts (tenant_id, organization_id, contact_type, name, email, phone, is_primary, designation) VALUES (%s,%s,%s,%s,%s,%s,false,%s)",
                     (actor.tenant_id, oid, c.type, c.name, c.email, c.phone, c.designation))
    conn.execute("""UPDATE core_schema.onboarding_status SET profile_completion_percentage = 100, gst_setup_completed = %s, tds_setup_completed = %s, audit_setup_completed = %s, activation_ready = true, onboarding_stage = 'completed', onboarding_owner = %s
                     WHERE organization_id = %s""", (bool(o.gst), any(r.type == "TAN" and r.number for r in o.registrations), d.audit_enabled, actor.id, oid))


def _registration(conn, actor, oid, branch, kind, number, details) -> None:
    conn.execute("INSERT INTO core_schema.organization_registrations (tenant_id, organization_id, branch_id, registration_type, registration_number, details, created_by) VALUES (%s,%s,%s,%s,%s,%s,%s)",
                 (actor.tenant_id, oid, branch, kind, number, Jsonb(details), actor.id))


def _login(conn, actor, oid, branch, portal, username, secret) -> None:
    conn.execute("""INSERT INTO compliance_schema.portal_credentials (tenant_id, organization_id, branch_id, portal_type, portal_username, encrypted_password, encryption_key_reference, otp_required, credential_status, is_active, created_by)
                    VALUES (%s,%s,%s,%s,%s,%s,'PORTAL_SECRET_KEY',true,'unverified',true,%s)""", (actor.tenant_id, oid, branch, portal, username, secret, actor.id))
