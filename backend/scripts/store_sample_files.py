"""Puts a real file in S3 for every sample document that does not have one yet, and records its true size, checksum and S3 path.
Run from backend/ after filling in .env:   .venv/bin/python scripts/store_sample_files.py     (safe to run again)

The figures in the files are read from the database, so a file always agrees with the screens. Every file says that it is a sample.
Documents that were uploaded through the application are never touched: they already have a file.
"""
import csv
import hashlib
import io
import sys
import time
import warnings
import zipfile
from pathlib import Path
from typing import Any, Dict, List, Tuple
from xml.sax.saxutils import escape

warnings.filterwarnings("ignore")
sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from app.core import db  # noqa: E402
from app.core.storage import policies, s3  # noqa: E402
from app.core.storage.keys import document_folder, document_key  # noqa: E402
from app.modules.communication import archive  # noqa: E402

Section = Tuple[str, List[str], List[List[str]]]  # heading, columns, rows
ZIP_TIME = None  # Word and Excel files keep their creation time inside; move_to_new_bucket.py sets it to rebuild the same file
NOTE = "SAMPLE FILE for trying out AuditLens. It is not a government, bank or client document."

INVOICES = ("Invoices", """SELECT invoice_no "Invoice", invoice_date "Date", receiver_name "Buyer", buyer_gstin "GSTIN", taxable_value "Taxable value", igst "IGST",
              cgst "CGST", sgst "SGST", invoice_value "Invoice value" FROM compliance_schema.gst_return_b2b_invoices b JOIN compliance_schema.gst_filings f USING (filing_id)
              JOIN compliance_schema.gst_registrations g USING (gst_registration_id) WHERE g.organization_id = %(org)s ORDER BY invoice_date""")
HSN = ("HSN summary", """SELECT hsn_code "HSN", description "Description", uom "Unit", total_qty "Quantity", taxable_value "Taxable value", igst + cgst + sgst "Tax"
              FROM compliance_schema.gst_return_hsn_summary h JOIN compliance_schema.gst_filings f USING (filing_id)
              JOIN compliance_schema.gst_registrations g USING (gst_registration_id) WHERE g.organization_id = %(org)s ORDER BY 1""")
FILED = ("Return", """SELECT return_type "Return", tax_period "Period", filed_date "Filed on", acknowledgement_number "Sample reference", taxable_turnover "Turnover",
              output_tax "Output tax", input_tax_credit "Input credit", net_tax_liability "Paid" FROM compliance_schema.gst_filings WHERE acknowledgement_document_id = %(doc)s""")
DEDUCTEES = ("Deductees", """SELECT r.form_type "Form", r.quarter "Quarter", d.deductee_name "Deductee", d.pan "PAN", d.section_code "Section", d.amount_paid "Amount paid",
              d.tds_deducted "TDS", c.challan_no "Challan" FROM compliance_schema.tds_deductee_details d JOIN compliance_schema.tds_returns r USING (tds_return_id)
              LEFT JOIN compliance_schema.tds_challans c USING (tds_challan_id) WHERE r.organization_id = %(org)s AND r.form_type = %(form)s ORDER BY d.deductee_name""")
CHALLANS = ("Challans", """SELECT c.challan_no "Challan", c.challan_date "Date", c.bsr_code "BSR code", c.tds_amount "TDS", c.interest "Interest", c.deposit_amount "Deposited"
              FROM compliance_schema.tds_challans c JOIN compliance_schema.tds_returns r USING (tds_return_id)
              WHERE r.organization_id = %(org)s AND r.form_type = '26Q' ORDER BY c.challan_date""")
VENDORS = ("Purchases", """SELECT vendor_code "Code", vendor_name "Vendor", gstin_number "GSTIN", city "City" FROM compliance_schema.vendors WHERE organization_id = %(org)s ORDER BY 1""")
REGISTRATIONS = ("Registrations", """SELECT registration_type "Type", registration_number "Number", valid_from "Valid from" FROM core_schema.organization_registrations
              WHERE organization_id = %(org)s ORDER BY 1""")
BANK = ("Bank accounts", """SELECT bank_name "Bank", right(account_no, 4) "Account ends in", account_type "Type" FROM core_schema.organization_bank_accounts WHERE organization_id = %(org)s""")
AUDITS = ("Findings", """SELECT o.observation_number "Number", o.observation_title "Finding", o.severity "Severity" FROM audit_schema.audit_observations o
              JOIN audit_schema.audit_engagements a USING (audit_engagement_id) WHERE a.organization_id = %(org)s ORDER BY 1""")
NOTICES = ("Notice", """SELECT notice_no "Notice", subject "Subject", notice_date "Dated", response_due_date "Reply due" FROM notice_schema.notices
              WHERE organization_id = %(org)s AND notice_type = 'gst'""")
TASKS = ("Work this month", """SELECT task_title "Task", status "Status", due_date::date "Due" FROM workflow_schema.tasks WHERE organization_id = %(org)s ORDER BY due_date""")
CLIENTS = ("Clients", """SELECT legal_name, trade_name, pan_number FROM core_schema.organizations ORDER BY organization_id""")


def _recon(side: str, label: str) -> Tuple[str, str]:
    return (label, f"""SELECT i.invoice_no "Invoice", i.invoice_date "Date", i.gstin "GSTIN", i.party_name "Party", i.{side} "Amount" FROM compliance_schema.gst_reconciliation_items i
              JOIN compliance_schema.reconciliation_runs r USING (run_id) WHERE %(doc)s IN (r.source_document_id_a, r.source_document_id_b) AND i.{side} IS NOT NULL ORDER BY 2""")


def _tds_recon(side: str, label: str) -> Tuple[str, str]:
    return (label, f"""SELECT i.voucher_no "Voucher", i.voucher_date "Date", i.pan "PAN", i.party_name "Party", i.amount_paid "Paid", i.{side} "TDS" FROM compliance_schema.tds_reconciliation_items i
              JOIN compliance_schema.reconciliation_runs r USING (run_id) WHERE %(doc)s IN (r.source_document_id_a, r.source_document_id_b) AND i.{side} IS NOT NULL ORDER BY 2""")


CONTENT = [  # the first text found in the document name decides what is inside
    ("TDS Ledger", [_tds_recon("tds_books", "TDS in the books")]), ("AIS Extract", [_tds_recon("tds_ais", "TDS in the AIS")]),
    ("Purchase Books", [_recon("books_amount", "Purchases in the books")]), ("GSTR-2B", [_recon("portal_amount", "Purchases in GSTR-2B")]),
    ("26Q", [DEDUCTEES, CHALLANS]), ("Acknowledgement", [FILED]), ("Form 16", [DEDUCTEES]), ("TDS Challans", [CHALLANS]),
    ("Nimbus", [DEDUCTEES]), ("GSTR-1 import", [INVOICES, HSN]), ("Sales Register", [INVOICES]), ("Purchase Register", [VENDORS]),
    ("Bank Statements", [BANK]), ("Registration", [REGISTRATIONS]), ("TAN", [REGISTRATIONS]), ("LLP", [REGISTRATIONS]), ("Audit Report", [AUDITS]),
    ("Receivables", [INVOICES]), ("Balance Sheet", [BANK, REGISTRATIONS]), ("Godown", [AUDITS]), ("Reply", [NOTICES]),
    ("Compliance Summary", [TASKS]), ("Client import", [CLIENTS]),
]


def _text(v: Any) -> str:
    return "" if v is None else str(v)


def sections(conn, doc: Dict[str, Any]) -> List[Section]:
    queries = next((q for word, q in CONTENT if word in doc["document_name"]), [])
    p = {"org": doc["organization_id"], "doc": doc["document_id"], "form": "24Q" if "Form 16" in doc["document_name"] else "26Q"}
    out = []
    for heading, sql in queries:
        rows = conn.execute(sql, p).fetchall()
        if rows:
            out.append((heading, list(rows[0]), [[_text(v) for v in r.values()] for r in rows]))
    return out


# ---------------- small writers: no extra packages needed ----------------
def _zip(parts: Dict[str, str]) -> bytes:
    b = io.BytesIO()
    with zipfile.ZipFile(b, "w", zipfile.ZIP_DEFLATED) as z:
        for name, text in parts.items():
            info = zipfile.ZipInfo(name, ZIP_TIME or time.localtime()[:6])
            info.compress_type, info.external_attr = zipfile.ZIP_DEFLATED, 0o600 << 16
            z.writestr(info, '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' + text)
    return b.getvalue()


_CT = '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"><Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/><Default Extension="xml" ContentType="application/xml"/>{}</Types>'
_REL = '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">{}</Relationships>'
_R = "http://schemas.openxmlformats.org/officeDocument/2006/relationships"


def xlsx(title: str, head: List[str], parts: List[Section]) -> bytes:
    def cell(v: str) -> str:
        try:
            if len(v) < 16 and not (len(v) > 1 and v[0] == "0" and v[1] != "."):  # 00121 and similar codes stay text
                return f"<c><v>{float(v):.2f}</v></c>" if "." in v else f"<c><v>{int(v)}</v></c>"
        except ValueError:
            pass
        return f'<c t="inlineStr"><is><t xml:space="preserve">{escape(v)}</t></is></c>'
    sheets = []
    for i, (heading, cols, rows) in enumerate(parts or [("Details", [], [])]):
        lines = [cols] + rows if i else [[title]] + [[h] for h in head] + [[NOTE], [], cols] + rows
        sheets.append((heading, "".join("<row>" + "".join(cell(v) for v in r) + "</row>" for r in lines)))
    ns = 'xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"'
    files = {
        "[Content_Types].xml": _CT.format('<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' + "".join(
            f'<Override PartName="/xl/worksheets/sheet{n}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' for n in range(1, len(sheets) + 1))),
        "_rels/.rels": _REL.format(f'<Relationship Id="rId1" Type="{_R}/officeDocument" Target="xl/workbook.xml"/>'),
        "xl/workbook.xml": f'<workbook {ns} xmlns:r="{_R}"><sheets>' + "".join(f'<sheet name="{escape(h[:31])}" sheetId="{n}" r:id="rId{n}"/>' for n, (h, _) in enumerate(sheets, 1)) + "</sheets></workbook>",
        "xl/_rels/workbook.xml.rels": _REL.format("".join(f'<Relationship Id="rId{n}" Type="{_R}/worksheet" Target="worksheets/sheet{n}.xml"/>' for n in range(1, len(sheets) + 1)))}
    for n, (_, body) in enumerate(sheets, 1):
        files[f"xl/worksheets/sheet{n}.xml"] = f"<worksheet {ns}><sheetData>{body}</sheetData></worksheet>"
    return _zip(files)


def docx(title: str, head: List[str], parts: List[Section]) -> bytes:
    lines = [title, *head, NOTE, ""]
    for heading, cols, rows in parts:
        lines += [heading] + [f"{c}: {v}" for r in rows for c, v in zip(cols, r) if v] + [""]
    body = "".join(f'<w:p><w:r>{"<w:rPr><w:b/></w:rPr>" if i == 0 else ""}<w:t xml:space="preserve">{escape(t)}</w:t></w:r></w:p>' for i, t in enumerate(lines))
    return _zip({
        "[Content_Types].xml": _CT.format('<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>'),
        "_rels/.rels": _REL.format(f'<Relationship Id="rId1" Type="{_R}/officeDocument" Target="word/document.xml"/>'),
        "word/document.xml": f'<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>{body}</w:body></w:document>'})


def pdf(title: str, head: List[str], parts: List[Section]) -> bytes:
    lines = [("B", 15, title)] + [("R", 10, h) for h in head] + [("B", 9, NOTE), ("R", 9, "")]
    for heading, cols, rows in parts:
        lines.append(("B", 12, heading))
        for r in rows:
            lines += [("R", 10, f"{c}: {v}") for c, v in zip(cols, r) if v] + [("R", 6, "")]
    pages, y = [[]], 800
    for font, size, text in lines:
        if y < 60:
            pages.append([]); y = 800
        t = text.encode("cp1252", "replace").decode("cp1252").replace("\\", "\\\\").replace("(", "\\(").replace(")", "\\)")
        pages[-1].append(f"BT /{font} {size} Tf 50 {y} Td ({t}) Tj ET"); y -= size + 6
    n = len(pages)
    objs = ["<</Type/Catalog/Pages 2 0 R>>", f"<</Type/Pages/Count {n}/Kids[{' '.join(f'{5 + 2 * i} 0 R' for i in range(n))}]>>",
            "<</Type/Font/Subtype/Type1/BaseFont/Helvetica/Encoding/WinAnsiEncoding>>", "<</Type/Font/Subtype/Type1/BaseFont/Helvetica-Bold/Encoding/WinAnsiEncoding>>"]
    for i, p in enumerate(pages):
        c = "\n".join(p)
        objs += [f"<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Resources<</Font<</R 3 0 R/B 4 0 R>>>>/Contents {6 + 2 * i} 0 R>>", f"<</Length {len(c.encode('cp1252'))}>>stream\n{c}\nendstream"]
    out, offsets = b"%PDF-1.4\n", []
    for i, o in enumerate(objs, 1):
        offsets.append(len(out)); out += f"{i} 0 obj\n{o}\nendobj\n".encode("cp1252")
    xref = len(out)
    return out + f"xref\n0 {len(objs) + 1}\n0000000000 65535 f \n{''.join(f'{o:010d} 00000 n {chr(10)}' for o in offsets)}trailer<</Size {len(objs) + 1}/Root 1 0 R>>\nstartxref\n{xref}\n%%EOF\n".encode()


def build(ext: str, title: str, head: List[str], parts: List[Section]) -> bytes:
    if ext in ("csv", "fvu", "txt"):
        b = io.StringIO()
        w = csv.writer(b, delimiter="," if ext == "csv" else "^")
        if ext != "csv":
            w.writerow([NOTE])
        for _, cols, rows in parts:
            w.writerows([cols] + rows)
        return b.getvalue().encode()
    return {"pdf": pdf, "xlsx": xlsx, "docx": docx}[ext](title, head, parts)


# ---------------- store ----------------
DOCUMENTS = """SELECT v.version_id, v.version_number, v.file_name AS version_file, v.file_path AS version_path, v.checksum_sha256 AS version_sha, v.storage_bucket AS version_bucket, v.updated_at AS version_updated, v.upload_status AS version_status,
                      d.*, COALESCE(o.legal_name, t.company_name) AS owner_name, u.full_name AS person
                 FROM document_schema.document_versions v JOIN document_schema.documents d USING (document_id) JOIN core_schema.tenants t ON t.tenant_id = d.tenant_id
                 LEFT JOIN core_schema.organizations o ON o.organization_id = d.organization_id LEFT JOIN core_schema.users u ON u.user_id = d.owner_user_id"""


def heading_lines(d: Dict[str, Any]) -> List[str]:
    return [f"{'Employee' if d['person'] else 'Client'}: {d['person'] or d['owner_name']}"] + ([f"Financial year: {d['financial_year']}"] if d["financial_year"] else []) + (
        [f"Version {d['version_number']}"] if d["version_number"] > 1 else [])


def build_document(conn, d: Dict[str, Any]) -> bytes:
    return build(policies.extension_of(d["version_file"]), d["document_name"], heading_lines(d), sections(conn, d))


def new_key(conn, d: Dict[str, Any]) -> str:
    """The path of a version, from what the database says about the document. A later version goes into the folder of the first one."""
    if d["version_number"] > 1:
        folder = conn.execute("SELECT file_path FROM document_schema.document_versions WHERE document_id = %s ORDER BY version_number LIMIT 1", (d["document_id"],)).fetchone()["file_path"].rsplit("/", 1)[0]
    else:
        year = conn.execute("SELECT financial_year FROM document_schema.documents WHERE document_id = %s", (d["document_id"],)).fetchone()["financial_year"]
        folder = document_folder(conn, tenant_id=d["tenant_id"], owner_scope=d["owner_scope"], module=d["module"], firm_folder=policies.POLICIES[(d["module"], d["document_category"])].firm_folder,
                                 document_type=d["document_type"], financial_year=year, client_id=d["organization_id"], user_id=d["owner_user_id"], uploader=d["uploaded_by"])
    return document_key(conn, folder, d["version_file"], policies.extension_of(d["version_file"]))


def store_documents() -> int:
    region, bucket = s3.location()
    with db.tx() as conn:
        todo = conn.execute(DOCUMENTS + """ WHERE v.storage_bucket IS NULL AND v.upload_status = 'available' AND v.file_path LIKE 'sample/%%' ORDER BY d.document_id, v.version_number""").fetchall()
    for d in todo:
        ext = policies.extension_of(d["version_file"])
        with db.tx() as conn:
            parts = sections(conn, d)
        data = build(ext, d["document_name"], heading_lines(d), parts)
        f, checksum = io.BytesIO(data), hashlib.sha256(data).hexdigest()
        problem = policies.content_problem(ext, f)
        if problem:
            raise RuntimeError(f"{d['version_file']}: {problem}")
        with db.tx() as conn:
            key = new_key(conn, d)
        s3_version = s3.store(key, f, checksum, policies.MIME[ext])
        values = dict(key=key, size=len(data), sha=checksum, region=region, bucket=bucket, ver=s3_version, vid=d["version_id"], doc=d["document_id"], name=key.rsplit("/", 1)[1],
                      old=d["file_path"], records=sum(len(r) for _, _, r in parts[:1]))
        with db.tx() as conn:
            conn.execute("""UPDATE document_schema.document_versions SET file_path = %(key)s, file_size_bytes = %(size)s, checksum_sha256 = %(sha)s, storage_provider = 's3', storage_region = %(region)s,
                                   storage_bucket = %(bucket)s, storage_version_id = %(ver)s, updated_at = now() WHERE version_id = %(vid)s""", values)
            if d["version_number"] == conn.execute("SELECT max(version_number) AS n FROM document_schema.document_versions WHERE document_id = %(doc)s", values).fetchone()["n"]:
                conn.execute("""UPDATE document_schema.documents SET file_path = %(key)s, file_name = %(name)s, file_size_bytes = %(size)s, checksum_sha256 = %(sha)s, storage_provider = 's3',
                                       storage_region = %(region)s, storage_bucket = %(bucket)s, storage_version_id = %(ver)s, updated_at = now() WHERE document_id = %(doc)s""", values)
            conn.execute("UPDATE document_schema.file_processing_jobs SET records_extracted = %(records)s WHERE document_id = %(doc)s", values)
        print(f"stored  {d['version_file']:45} {key}")
    return len(todo)


def store_parquet() -> int:
    """Replaces the placeholder rows of the sample data with real exports of the chats."""
    with db.tx() as conn:
        ids = [r["parquet_file_id"] for r in conn.execute("SELECT parquet_file_id FROM document_schema.parquet_files WHERE storage_bucket = 'sample-no-bucket'").fetchall()]
        if not ids:
            return 0
        conn.execute("DELETE FROM document_schema.parquet_record_refs WHERE parquet_file_id = ANY(%s)", (ids,))
        conn.execute("DELETE FROM document_schema.parquet_files WHERE parquet_file_id = ANY(%s)", (ids,))
    keys = archive.export()
    for key in keys:
        print(f"stored  {'chat messages':45} {key}")
    return len(keys)


def main() -> int:
    try:
        n, p = store_documents(), store_parquet()
    except s3.StorageNotConfigured:
        print("S3 is not set up yet. Run scripts/setup_s3.py first.")
        return 1
    except s3.StorageError as e:
        print("FAILED:", e.__cause__ or e)
        return 1
    print(f"Done: {n} document files and {p} Parquet files stored." if n or p else "Nothing to do: every sample document already has its file.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    finally:
        db.close_pool()
