"""GST: returns, the rows inside each return, and reconciliation."""
import re
from datetime import date
from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException
from psycopg import errors as pgerr
from psycopg import sql

from app.core.audit import log_activity
from app.core.deps import CurrentUser

# Every sheet on the screen: its table, its id column, the columns shown (in screen order) and the values that are always the same.
S = "compliance_schema"
_3B = lambda code, *cols: ("gst_return_3b_entries", "entry_id", ["line_label", *cols], {"section_code": code})  # noqa: E731
SHEETS = {
    "b2b": ("gst_return_b2b_invoices", "invoice_line_id", ["buyer_gstin", "receiver_name", "invoice_no", "invoice_date", "invoice_value", "place_of_supply", "rate", "taxable_value", "igst", "cgst", "sgst"], {}),
    "b2cl": ("gst_return_b2cl_invoices", "b2cl_id", ["invoice_no", "invoice_date", "invoice_value", "place_of_supply", "rate", "taxable_value", "igst"], {}),
    "b2cs": ("gst_return_b2cs_items", "b2cs_item_id", ["supply_type", "state_code", "rate", "taxable_value", "cgst", "sgst", "igst", "cess"], {}),
    "cdnr": ("gst_return_credit_debit_notes", "note_line_id", ["buyer_gstin", "receiver_name", "note_no", "note_date", "note_type", "place_of_supply", "taxable_value", "igst", "cgst", "sgst"], {"is_registered": True}),
    "cdnur": ("gst_return_credit_debit_notes", "note_line_id", ["ur_type", "note_no", "note_date", "note_type", "note_value", "place_of_supply", "rate", "taxable_value", "igst"], {"is_registered": False}),
    "exemp": ("gst_return_exempt_supplies", "exempt_id", ["description", "nature", "inter_state_value", "intra_state_value"], {}),
    "hsn": ("gst_return_hsn_summary", "hsn_summary_id", ["hsn_code", "description", "uom", "total_qty", "total_value", "rate", "taxable_value", "igst", "cgst", "sgst", "cess"], {}),
    "docs": ("gst_return_documents_issued", "doc_issued_id", ["nature_of_document", "sr_no_from", "sr_no_to", "total_issued", "cancelled"], {}),
    "3_1": _3B("3.1", "taxable_value", "igst", "cgst", "sgst", "cess"),
    "4": _3B("4", "igst", "cgst", "sgst", "cess"),
    "5": _3B("5", "inter_state_value", "intra_state_value"),
    "6_1": _3B("6.1", "tax_payable", "itc_paid", "cash_paid", "additional_cash_required"),
    "annual": ("gst_return_annual_entries", "annual_entry_id", ["particulars", "books_value", "returns_value"], {}),
}
BY_TYPE = {"GSTR-1": ["b2b", "b2cl", "b2cs", "cdnr", "cdnur", "exemp", "hsn", "docs"], "GSTR-3B": ["3_1", "4", "5", "6_1"], "GSTR-9": ["annual"], "GSTR-9C": ["annual"]}
BY_TYPE["GSTR-1A"] = BY_TYPE["GSTR-1"]
# The printed lines of the official forms, so that a new return starts with the right rows.
FORM_LINES = {
    "3_1": ["(a) Outward taxable supplies", "(b) Zero rated supplies", "(c) Other outward supplies (nil rated, exempted)", "(d) Inward supplies (reverse charge)", "(e) Non-GST outward supplies"],
    "4": ["(A)(1) Import of goods", "(A)(2) Import of services", "(A)(3) Inward supplies (reverse charge)", "(A)(4) Inward supplies from ISD", "(A)(5) All other ITC"],
    "5": ["Exempt, nil rated inward supplies", "Non-GST inward supplies"],
    "6_1": ["Integrated tax", "Central tax", "State/UT tax", "Cess"], "annual": ["Turnover", "Output tax", "Input tax credit"]}

_LIST = """SELECT f.filing_id AS id, o.organization_id AS client_id, COALESCE(o.trade_name, o.legal_name) AS client_name, g.gstin_number AS gstin, f.return_type, f.financial_year,
       f.tax_period AS period, f.due_date, f.filed_date, f.filing_status, f.net_tax_liability AS amount, f.acknowledgement_number, f.preparation_mode, u.full_name AS assigned_to,
       CASE WHEN f.filing_status <> 'filed' AND f.due_date < current_date THEN 'overdue' ELSE f.filing_status END AS status
  FROM compliance_schema.gst_filings f JOIN compliance_schema.gst_registrations g USING (gst_registration_id) JOIN core_schema.organizations o ON o.organization_id = g.organization_id
  LEFT JOIN core_schema.users u ON u.user_id = o.assigned_article_id
 WHERE f.tenant_id = %s AND NOT f.is_deleted AND NOT o.is_deleted"""


def list_returns(conn: psycopg.Connection, actor: CurrentUser, where: str = "", params: Optional[list] = None) -> List[Dict[str, Any]]:
    return conn.execute(_LIST + where + " ORDER BY f.due_date DESC, client_name", [actor.tenant_id] + (params or [])).fetchall()


def registrations(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    return conn.execute("""SELECT gst_registration_id AS id, organization_id AS client_id, gstin_number AS gstin, status FROM compliance_schema.gst_registrations
                            WHERE tenant_id = %s AND NOT is_deleted ORDER BY created_at, gst_registration_id""", (actor.tenant_id,)).fetchall()


def _filing(conn, actor, filing_id: UUID, editing: bool = False) -> Dict[str, Any]:
    rows = list_returns(conn, actor, " AND f.filing_id = %s", [filing_id])
    if not rows:
        raise HTTPException(404, "Return not found")
    if editing and rows[0]["filing_status"] == "filed":
        raise HTTPException(409, "This return is already filed. Its figures cannot be changed.")
    return rows[0]


def get_return(conn: psycopg.Connection, actor: CurrentUser, filing_id: UUID) -> Dict[str, Any]:
    f = _filing(conn, actor, filing_id)
    f["sheets"] = {}
    for key in BY_TYPE.get(f["return_type"], []):
        table, pk, cols, fixed = SHEETS[key]
        q = sql.SQL("SELECT {} FROM {} WHERE filing_id = %s {} ORDER BY {}").format(
            sql.SQL(", ").join(map(sql.Identifier, [pk, *cols])), sql.Identifier(S, table),
            sql.SQL("").join(sql.SQL(" AND {} = %s").format(sql.Identifier(k)) for k in fixed), sql.Identifier("line_order" if "line_label" in cols or "particulars" in cols else pk))
        f["sheets"][key] = [{"id": r[pk], "values": [r[c] for c in cols]} for r in conn.execute(q, [filing_id, *fixed.values()]).fetchall()]
    return f


def _due(return_type: str, period: str, year: str) -> date:
    end = int(year[:4]) + 1
    if return_type in ("GSTR-9", "GSTR-9C"):
        return date(end, 12, 31)
    months = ["January", "February", "March", "April", "May", "June", "July", "August", "September", "October", "November", "December"]
    try:
        name, y = period.split()
        m, y = months.index(name) + 1, int(y)
    except ValueError:
        raise HTTPException(422, "Choose the month and year of the return")
    return date(y + (m == 12), m % 12 + 1, 11 if return_type == "GSTR-1" else 20)


def create_return(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    if d.return_type not in BY_TYPE:
        raise HTTPException(422, "Unknown return type")
    if conn.execute("SELECT 1 FROM compliance_schema.gst_registrations WHERE gst_registration_id = %s AND tenant_id = %s AND NOT is_deleted", (d.gst_registration_id, actor.tenant_id)).fetchone() is None:
        raise HTTPException(404, "GST registration not found")
    same = list_returns(conn, actor, " AND f.gst_registration_id = %s AND f.return_type = %s AND f.tax_period = %s", [d.gst_registration_id, d.return_type, d.period])
    if same:
        raise HTTPException(409, "This return already exists")
    fid = conn.execute("""INSERT INTO compliance_schema.gst_filings (tenant_id, gst_registration_id, return_type, financial_year, tax_period, due_date, filing_status, preparation_mode, created_by)
                          VALUES (%s,%s,%s,%s,%s,%s,'draft',%s,%s) RETURNING filing_id""",
                       (actor.tenant_id, d.gst_registration_id, d.return_type, d.financial_year, d.period, _due(d.return_type, d.period, d.financial_year), d.mode, actor.id)).fetchone()["filing_id"]
    for key in BY_TYPE[d.return_type]:
        table, _, cols, fixed = SHEETS[key]
        for n, label in enumerate(FORM_LINES.get(key, []) if d.mode != "nil" else [], 1):
            values = {"filing_id": fid, cols[0]: label, "line_order": n, **fixed}
            conn.execute(sql.SQL("INSERT INTO {} ({}) VALUES ({})").format(sql.Identifier(S, table), sql.SQL(", ").join(map(sql.Identifier, values)), sql.SQL(", ").join(sql.Placeholder() * len(values))), list(values.values()))
    log_activity(conn, actor.tenant_id, actor.id, "gst_filing", fid, "create", None, {"return": d.return_type, "period": d.period})
    return get_return(conn, actor, fid)


def set_status(conn: psycopg.Connection, actor: CurrentUser, filing_id: UUID, d) -> Dict[str, Any]:
    f = _filing(conn, actor, filing_id, editing=True)
    if d.status == "filed":
        if actor.role not in ("admin", "super_admin"):
            raise HTTPException(403, "Only a CA can mark a return as filed")
        if not (d.acknowledgement_number or "").strip():
            raise HTTPException(422, "Enter the acknowledgement number (ARN) from the GST portal")
    try:
        conn.execute("""UPDATE compliance_schema.gst_filings SET filing_status = %s, acknowledgement_number = COALESCE(%s, acknowledgement_number), updated_by = %s, updated_at = now(), row_version = row_version + 1,
                               filed_date = CASE WHEN %s = 'filed' THEN COALESCE(%s, current_date) END WHERE filing_id = %s""",
                     (d.status, (d.acknowledgement_number or "").strip() or None, actor.id, d.status, d.filed_date, filing_id))
    except pgerr.UniqueViolation:
        raise HTTPException(409, "This acknowledgement number is already used for another return")
    log_activity(conn, actor.tenant_id, actor.id, "gst_filing", filing_id, "update", {"status": f["filing_status"]}, {"status": d.status})
    return get_return(conn, actor, filing_id)


def save_row(conn: psycopg.Connection, actor: CurrentUser, filing_id: UUID, key: str, values: List[Optional[str]], row_id: Optional[UUID]) -> Dict[str, Any]:
    f = _filing(conn, actor, filing_id, editing=True)
    if key not in BY_TYPE.get(f["return_type"], []):
        raise HTTPException(404, "This section does not belong to the return")
    table, pk, cols, fixed = SHEETS[key]
    if len(values) != len(cols):
        raise HTTPException(422, f"This section needs {len(cols)} values")
    text = {"buyer_gstin", "receiver_name", "invoice_no", "invoice_date", "place_of_supply", "supply_type", "state_code", "note_no", "note_date", "note_type", "ur_type", "description", "nature",
            "hsn_code", "uom", "nature_of_document", "sr_no_from", "sr_no_to", "line_label", "particulars"}
    clean = {}
    for c, v in zip(cols, values):
        v = (v or "").strip()
        v = v if c in text else v.replace(",", "").replace("₹", "").rstrip("%").strip()
        if v in ("", "—", "-"):
            clean[c] = None
        elif c == "note_type":
            clean[c] = "credit" if v.lower().startswith("c") else "debit"
        elif c in ("place_of_supply", "state_code"):  # "24-Gujarat" is saved as the official code 24
            if not re.match(r"\d{2}(\D|$)", v):
                raise HTTPException(422, "Start the place of supply with the 2-digit state code, for example 24-Gujarat")
            clean[c] = v[:2]
        elif c.endswith("_date"):  # the day always comes first in India, so 05-12-2026 is 5 December
            m = re.fullmatch(r"(\d{4})-(\d{2})-(\d{2})", v) or re.fullmatch(r"(\d{1,2})[-/](\d{1,2})[-/](\d{4})", v)
            if m is None:
                raise HTTPException(422, "Write dates as DD-MM-YYYY")
            clean[c] = "-".join(m.groups() if len(m.group(1)) == 4 else reversed(m.groups()))
        else:
            clean[c] = v
    try:
        if row_id:
            q = sql.SQL("UPDATE {} SET {} WHERE {} = %s AND filing_id = %s").format(sql.Identifier(S, table), sql.SQL(", ").join(sql.SQL("{} = %s").format(sql.Identifier(c)) for c in clean), sql.Identifier(pk))
            if conn.execute(q, [*clean.values(), row_id, filing_id]).rowcount == 0:
                raise HTTPException(404, "Row not found")
        else:
            clean.update(filing_id=filing_id, **fixed)
            if "line_label" in cols or "particulars" in cols:
                clean["line_order"] = conn.execute(sql.SQL("SELECT count(*) + 1 AS n FROM {} WHERE filing_id = %s").format(sql.Identifier(S, table)), (filing_id,)).fetchone()["n"]
            conn.execute(sql.SQL("INSERT INTO {} ({}) VALUES ({})").format(sql.Identifier(S, table), sql.SQL(", ").join(map(sql.Identifier, clean)), sql.SQL(", ").join(sql.Placeholder() * len(clean))), list(clean.values()))
    except pgerr.NotNullViolation as e:
        raise HTTPException(422, f"Fill in: {(e.diag.column_name or '').replace('_', ' ')}")
    except (pgerr.DataError, pgerr.CheckViolation):
        raise HTTPException(422, "One of the values is not valid. Use numbers for amounts and DD-MM-YYYY for dates.")
    return get_return(conn, actor, filing_id)


def delete_row(conn: psycopg.Connection, actor: CurrentUser, filing_id: UUID, key: str, row_id: UUID) -> Dict[str, Any]:
    f = _filing(conn, actor, filing_id, editing=True)
    if key not in BY_TYPE.get(f["return_type"], []):
        raise HTTPException(404, "This section does not belong to the return")
    table, pk = SHEETS[key][:2]
    if conn.execute(sql.SQL("DELETE FROM {} WHERE {} = %s AND filing_id = %s").format(sql.Identifier(S, table), sql.Identifier(pk)), (row_id, filing_id)).rowcount == 0:
        raise HTTPException(404, "Row not found")
    log_activity(conn, actor.tenant_id, actor.id, "gst_filing", filing_id, "update", {"deleted_row": str(row_id), "section": key})
    return get_return(conn, actor, filing_id)


# ---------------- reconciliation (GST and TDS) ----------------
TOLERANCE = 500


def reconciliations(conn: psycopg.Connection, actor: CurrentUser, module: str) -> List[Dict[str, Any]]:
    runs = conn.execute("""SELECT r.run_id AS id, r.organization_id AS client_id, COALESCE(o.trade_name, o.legal_name) AS client_name, r.recon_type, r.financial_year, r.period_from, r.period_to, r.status,
                                  a.document_name AS file_a, b.document_name AS file_b
                             FROM compliance_schema.reconciliation_runs r JOIN core_schema.organizations o USING (organization_id)
                             LEFT JOIN document_schema.documents a ON a.document_id = r.source_document_id_a LEFT JOIN document_schema.documents b ON b.document_id = r.source_document_id_b
                            WHERE r.tenant_id = %s AND r.module = %s AND NOT r.is_deleted ORDER BY r.created_at DESC""", (actor.tenant_id, module)).fetchall()
    table = "gst_reconciliation_items" if module == "gst" else "tds_reconciliation_items"
    items = conn.execute(f"SELECT * FROM compliance_schema.{table} WHERE run_id = ANY(%s) ORDER BY item_id", ([r["id"] for r in runs],)).fetchall()
    for r in runs:
        r["items"] = [i for i in items if i["run_id"] == r["id"]]
    return runs


def update_item(conn: psycopg.Connection, actor: CurrentUser, item_id: UUID, d) -> Dict[str, Any]:
    row = conn.execute("""SELECT i.*, r.run_id FROM compliance_schema.gst_reconciliation_items i JOIN compliance_schema.reconciliation_runs r USING (run_id)
                           WHERE i.item_id = %s AND r.tenant_id = %s""", (item_id, actor.tenant_id)).fetchone()
    if row is None:
        raise HTTPException(404, "Record not found")
    new = {**{k: row[k] for k in ("invoice_no", "books_amount", "portal_amount")}, **d.model_dump(exclude_unset=True)}
    b, p = new["books_amount"], new["portal_amount"]
    diff = abs((b or 0) - (p or 0))
    state = "missing" if b is None or p is None else "matched" if diff == 0 else "partial" if diff <= TOLERANCE else "mismatched"
    out = conn.execute("""UPDATE compliance_schema.gst_reconciliation_items SET invoice_no = %s, books_amount = %s, portal_amount = %s, match_status = %s, row_version = row_version + 1
                           WHERE item_id = %s RETURNING *""", (new["invoice_no"], b, p, state, item_id)).fetchone()
    log_activity(conn, actor.tenant_id, actor.id, "gst_reconciliation_item", item_id, "update", {k: str(row[k]) for k in new}, {k: str(v) for k, v in new.items()})
    return out


def auto_match(conn: psycopg.Connection, actor: CurrentUser, run_id: UUID) -> Dict[str, int]:
    n = conn.execute("""UPDATE compliance_schema.gst_reconciliation_items i SET match_status = 'matched', row_version = i.row_version + 1 FROM compliance_schema.reconciliation_runs r
                         WHERE r.run_id = i.run_id AND i.run_id = %s AND r.tenant_id = %s AND i.books_amount IS NOT NULL AND i.portal_amount IS NOT NULL AND i.match_status <> 'matched'
                           AND abs(i.books_amount - i.portal_amount) <= %s""", (run_id, actor.tenant_id, TOLERANCE)).rowcount
    return {"matched": n}
