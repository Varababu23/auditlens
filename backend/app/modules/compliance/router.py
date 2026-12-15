from datetime import date
from decimal import Decimal
from typing import List, Literal, Optional
from uuid import UUID

from fastapi import APIRouter, Depends
from pydantic import BaseModel, Field

from app.core import db
from app.core.deps import STAFF, CurrentUser, get_current_user, require_roles
from app.modules.clients import service as clients
from app.modules.compliance import audits as audit_work, gst, service, tds

router = APIRouter(prefix="/compliance", tags=["compliance"])
staff, lead = require_roles(*STAFF), require_roles(*service.LEADS)


class ReturnIn(BaseModel):
    gst_registration_id: UUID
    return_type: str
    financial_year: str = Field(pattern=r"^\d{4}-\d{2}$")
    period: str = Field(min_length=4, max_length=50)
    mode: Literal["nil", "online", "import"] = "online"


class StatusIn(BaseModel):
    status: Literal["draft", "in_review", "filed"]
    acknowledgement_number: Optional[str] = Field(default=None, max_length=50)
    filed_date: Optional[date] = None


class RowIn(BaseModel):
    values: List[Optional[str]] = Field(max_length=12)


class ItemIn(BaseModel):
    invoice_no: Optional[str] = Field(default=None, max_length=100)
    books_amount: Optional[Decimal] = None
    portal_amount: Optional[Decimal] = None


class TdsIn(BaseModel):
    client_id: UUID
    return_type: Literal["24Q", "26Q", "27Q", "27EQ"]
    financial_year: str = Field(pattern=r"^\d{4}-\d{2}$")
    quarter: Literal["Q1", "Q2", "Q3", "Q4"]


class ChallanIn(BaseModel):
    bsr_code: str = Field(pattern=r"^[0-9]{7}$")
    challan_date: date
    challan_no: str = Field(pattern=r"^[0-9]{1,5}$")
    minor_head: Literal["200", "400"] = "200"
    tds_amount: Decimal = Field(gt=0)
    interest: Decimal = Field(default=Decimal(0), ge=0)
    late_fee: Decimal = Field(default=Decimal(0), ge=0)


class DeducteeIn(BaseModel):
    deductee_name: str = Field(min_length=1, max_length=255)
    pan: Optional[str] = Field(default=None, pattern=r"^[A-Z]{5}[0-9]{4}[A-Z]$")
    section_code: str = Field(min_length=1, max_length=10)
    amount_paid: Decimal = Field(gt=0)
    tds_deducted: Decimal = Field(ge=0)
    challan_id: Optional[UUID] = None


class AuditIn(BaseModel):
    client_id: UUID
    audit_type: Literal["statutory", "tax", "internal", "stock", "gst", "transfer_pricing", "concurrent", "special_purpose"]
    financial_year: str = Field(pattern=r"^\d{4}-\d{2}$")
    due_date: Optional[date] = None
    manager_id: Optional[UUID] = None
    auditor_id: Optional[UUID] = None


class AuditPlan(BaseModel):
    materiality_overall: Optional[Decimal] = Field(default=None, ge=0)
    materiality_performance: Optional[Decimal] = Field(default=None, ge=0)
    materiality_trivial: Optional[Decimal] = Field(default=None, ge=0)
    target_completion_date: Optional[date] = None
    assigned_manager_id: Optional[UUID] = None
    assigned_auditor_id: Optional[UUID] = None


class StageIn(BaseModel):
    status: Literal["not_started", "in_progress", "completed", "na"]


class RiskIn(BaseModel):
    area: str = Field(min_length=2, max_length=100)
    likelihood: int = Field(ge=1, le=5)
    impact: int = Field(ge=1, le=5)
    comment: Optional[str] = Field(default=None, max_length=4000)


class ClauseIn(BaseModel):
    no: str = Field(min_length=1, max_length=50)
    title: str = Field(min_length=3, max_length=255)
    area: Optional[str] = Field(default=None, max_length=100)
    risk: Literal["low", "medium", "high"] = "medium"


class PaperPatch(BaseModel):
    status: Optional[Literal["draft", "in_review", "approved"]] = None
    document_id: Optional[UUID] = None


class AskIn(BaseModel):
    name: str = Field(min_length=3, max_length=255)
    due: Optional[date] = None


class ReceiveIn(BaseModel):
    document_id: UUID


class ObservationIn(BaseModel):
    title: str = Field(min_length=3, max_length=255)
    description: Optional[str] = Field(default=None, max_length=4000)
    severity: Literal["low", "medium", "high", "critical"] = "medium"
    area: Optional[str] = Field(default=None, max_length=100)
    clause_id: Optional[UUID] = None
    due: Optional[date] = None


class ObservationPatch(BaseModel):
    response: Optional[str] = Field(default=None, max_length=4000)
    status: Optional[Literal["open", "mgmt_pending", "under_review", "resolved"]] = None


class ClausePatch(BaseModel):
    status: Optional[Literal["pending", "in_progress", "completed", "not_applicable"]] = None
    comment: Optional[str] = Field(default=None, max_length=4000)


class PaperIn(BaseModel):
    title: str = Field(min_length=3, max_length=255)
    description: Optional[str] = Field(default=None, max_length=4000)


class AnswerIn(BaseModel):
    section: str = Field(min_length=1, max_length=100)
    question: str = Field(min_length=3, max_length=1000)
    type: Literal["yes_no", "yes_no_na", "text", "multiple", "tabular"] = "yes_no_na"
    answer: str = Field(default="", max_length=4000)
    documentation: Optional[str] = Field(default=None, max_length=30)
    location: Optional[str] = Field(default=None, max_length=100)
    remarks: Optional[str] = Field(default=None, max_length=4000)


class SignIn(BaseModel):
    comments: Optional[str] = Field(default=None, max_length=1000)


def run(fn, *args):
    with db.tx() as conn:
        return fn(conn, *args)


@router.get("/gst-returns")
def gst_returns(a: CurrentUser = Depends(staff)):
    return run(gst.list_returns, a)


@router.post("/gst-returns", status_code=201)
def gst_create(body: ReturnIn, a: CurrentUser = Depends(staff)):
    return run(gst.create_return, a, body)


@router.get("/gst-returns/{fid}")
def gst_return(fid: UUID, a: CurrentUser = Depends(staff)):
    return run(gst.get_return, a, fid)


@router.patch("/gst-returns/{fid}")
def gst_status(fid: UUID, body: StatusIn, a: CurrentUser = Depends(staff)):
    return run(gst.set_status, a, fid, body)


@router.post("/gst-returns/{fid}/rows/{key}")
def gst_add_row(fid: UUID, key: str, body: RowIn, a: CurrentUser = Depends(staff)):
    return run(gst.save_row, a, fid, key, body.values, None)


@router.patch("/gst-returns/{fid}/rows/{key}/{row_id}")
def gst_edit_row(fid: UUID, key: str, row_id: UUID, body: RowIn, a: CurrentUser = Depends(staff)):
    return run(gst.save_row, a, fid, key, body.values, row_id)


@router.delete("/gst-returns/{fid}/rows/{key}/{row_id}")
def gst_delete_row(fid: UUID, key: str, row_id: UUID, a: CurrentUser = Depends(staff)):
    return run(gst.delete_row, a, fid, key, row_id)


@router.get("/gst-registrations")
def gst_registrations(a: CurrentUser = Depends(staff)):
    return run(gst.registrations, a)


@router.get("/reconciliations")
def reconciliations(module: Literal["gst", "tds"], a: CurrentUser = Depends(staff)):
    return run(gst.reconciliations, a, module)


@router.patch("/reconciliation-items/{item_id}")
def recon_item(item_id: UUID, body: ItemIn, a: CurrentUser = Depends(staff)):
    return run(gst.update_item, a, item_id, body)


@router.post("/reconciliations/{run_id}/auto-match")
def recon_auto(run_id: UUID, a: CurrentUser = Depends(staff)):
    return run(gst.auto_match, a, run_id)


@router.get("/tds-returns")
def tds_returns(a: CurrentUser = Depends(staff)):
    return run(service.list_tds, a)


@router.get("/tds-returns/{rid}")
def tds_return(rid: UUID, a: CurrentUser = Depends(staff)):
    return run(service.get_tds, a, rid)


@router.get("/tans")
def tans(a: CurrentUser = Depends(staff)):
    return run(service.tans, a)


@router.get("/portal-logins")
def portal_logins(a: CurrentUser = Depends(staff)):
    return run(service.portal_logins, a)


@router.get("/notices")
def notices(a: CurrentUser = Depends(staff)):
    return run(service.list_notices, a)


@router.get("/audits")
def audits(a: CurrentUser = Depends(staff)):
    return run(service.list_audits, a)


@router.get("/audits/{aid}")
def audit(aid: UUID, a: CurrentUser = Depends(staff)):
    return run(service.get_audit, a, aid)


@router.post("/audits/{aid}/observations", status_code=201)
def observation_add(aid: UUID, body: ObservationIn, a: CurrentUser = Depends(staff)):
    return run(service.add_observation, a, aid, body)


@router.patch("/audits/{aid}/observations/{oid}")
def observation_edit(aid: UUID, oid: UUID, body: ObservationPatch, a: CurrentUser = Depends(staff)):
    return run(service.update_observation, a, aid, oid, body)


@router.patch("/audits/{aid}/clauses/{cid}")
def clause_edit(aid: UUID, cid: UUID, body: ClausePatch, a: CurrentUser = Depends(staff)):
    return run(service.update_clause, a, aid, cid, body)


@router.post("/audits/{aid}/papers", status_code=201)
def paper_add(aid: UUID, body: PaperIn, a: CurrentUser = Depends(staff)):
    return run(service.add_paper, a, aid, body)


@router.put("/audits/{aid}/answers")
def answer_save(aid: UUID, body: AnswerIn, a: CurrentUser = Depends(staff)):
    return run(service.save_answer, a, aid, body)


@router.post("/audits/{aid}/sign-off")
def audit_sign(aid: UUID, body: SignIn, a: CurrentUser = Depends(staff)):
    return run(service.sign_off, a, aid, body.comments)


@router.post("/audits/{aid}/complete")
def audit_complete(aid: UUID, a: CurrentUser = Depends(lead)):
    return run(service.complete, a, aid)


@router.get("/clients/{client_id}/filings")
def client_filings(client_id: UUID, a: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        clients.get_client(conn, a, client_id)  # a client login can only open its own company
        return service.client_filings(conn, a, client_id)


@router.get("/health")
def health(a: CurrentUser = Depends(staff)):
    return run(service.health, a)


@router.get("/firm")
def firm(a: CurrentUser = Depends(staff)):
    return run(service.firm, a)


@router.get("/firm/invoices")
def firm_invoices(a: CurrentUser = Depends(lead)):
    return run(service.invoices, a)


@router.post("/tds-returns", status_code=201)
def tds_create(body: TdsIn, a: CurrentUser = Depends(staff)):
    return run(tds.create, a, body)


@router.patch("/tds-returns/{rid}")
def tds_status(rid: UUID, body: StatusIn, a: CurrentUser = Depends(staff)):
    return run(tds.set_status, a, rid, body)


@router.post("/tds-returns/{rid}/challans")
def tds_challan(rid: UUID, body: ChallanIn, a: CurrentUser = Depends(staff)):
    return run(tds.add_challan, a, rid, body)


@router.post("/tds-returns/{rid}/deductees")
def tds_deductee(rid: UUID, body: DeducteeIn, a: CurrentUser = Depends(staff)):
    return run(tds.add_deductee, a, rid, body)


@router.delete("/tds-returns/{rid}/{kind}/{line_id}")
def tds_delete(rid: UUID, kind: Literal["challans", "deductees"], line_id: UUID, a: CurrentUser = Depends(staff)):
    return run(tds.delete_line, a, rid, kind, line_id)


@router.post("/audits", status_code=201)
def audit_create(body: AuditIn, a: CurrentUser = Depends(lead)):
    return run(audit_work.create, a, body)


@router.patch("/audits/{aid}")
def audit_plan(aid: UUID, body: AuditPlan, a: CurrentUser = Depends(lead)):
    return run(audit_work.update_plan, a, aid, body)


@router.patch("/audits/{aid}/stages/{stage_id}")
def audit_stage(aid: UUID, stage_id: UUID, body: StageIn, a: CurrentUser = Depends(staff)):
    return run(audit_work.set_stage, a, aid, stage_id, body.status)


@router.post("/audits/{aid}/risks", status_code=201)
def audit_risk(aid: UUID, body: RiskIn, a: CurrentUser = Depends(staff)):
    return run(audit_work.add_risk, a, aid, body)


@router.post("/audits/{aid}/clauses", status_code=201)
def audit_clause(aid: UUID, body: ClauseIn, a: CurrentUser = Depends(staff)):
    return run(audit_work.add_clause, a, aid, body)


@router.patch("/audits/{aid}/papers/{pid}")
def audit_paper(aid: UUID, pid: UUID, body: PaperPatch, a: CurrentUser = Depends(staff)):
    return run(audit_work.update_paper, a, aid, pid, body)


@router.post("/audits/{aid}/documents", status_code=201)
def audit_ask(aid: UUID, body: AskIn, a: CurrentUser = Depends(staff)):
    return run(audit_work.ask_document, a, aid, body)


@router.patch("/audits/{aid}/documents/{item_id}")
def audit_receive(aid: UUID, item_id: UUID, body: ReceiveIn, a: CurrentUser = Depends(staff)):
    return run(audit_work.receive_document, a, aid, item_id, body.document_id)
