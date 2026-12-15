from datetime import date, datetime
from typing import Dict, List, Literal, Optional
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field

from app.core import db
from app.core.deps import STAFF, CurrentUser, may_open, require_roles
from app.modules.workcenter import service

router = APIRouter(prefix="/workcenter", tags=["workcenter"])
staff, lead = require_roles(*STAFF), require_roles(*service.LEADS)


def _ticked(role_check):
    """Work Center actions also need the Work Center tick (User Management > Permissions). The board stays open,
    because Dashboard, Audit and Documents read the team and the clients from it; it already hides the work itself."""
    def checker(a: CurrentUser = Depends(role_check)) -> CurrentUser:
        with db.tx() as conn:
            if not may_open(conn, a.id, "workspace"):
                raise HTTPException(status.HTTP_403_FORBIDDEN, "You do not have permission to open this screen")
        return a
    return checker


work, work_lead = _ticked(staff), _ticked(lead)
Review = Literal["pending", "done", "returned"]


class ItemIn(BaseModel):
    type: Literal["gst_filing", "tds_filing", "audit", "notice", "doc_request", "client_followup", "internal"]
    title: str = Field(min_length=2, max_length=255)
    description: Optional[str] = Field(default=None, max_length=8000)
    client_id: Optional[UUID] = None
    client_name: Optional[str] = Field(default=None, max_length=255)
    priority: Literal["critical", "high", "medium", "low"] = "medium"
    due_date: date
    assignee_ids: List[UUID] = Field(min_length=1, max_length=20)
    lead_id: UUID
    gstin: Optional[str] = Field(default=None, max_length=15)
    return_period: Optional[str] = Field(default=None, max_length=50)
    form_type: Optional[str] = Field(default=None, max_length=50)
    quarter: Optional[str] = Field(default=None, max_length=50)
    fy: Optional[str] = Field(default=None, max_length=10)
    audit_type: Optional[str] = Field(default=None, max_length=50)
    notice_no: Optional[str] = Field(default=None, max_length=100)
    authority: Optional[str] = Field(default=None, max_length=255)
    severity: Optional[str] = Field(default=None, max_length=50)
    reminders: Optional[Dict[str, bool]] = None
    tags: List[str] = Field(default=[], max_length=10)


class ItemPatch(BaseModel):
    queue: Optional[Literal["todo", "in_progress", "in_review", "done"]] = None
    self_review: Optional[Review] = None
    senior_review: Optional[Review] = None
    remarks: Optional[str] = Field(default=None, max_length=4000)
    progress: Optional[int] = Field(default=None, ge=0, le=100)
    reminders: Optional[Dict[str, bool]] = None
    assignee_ids: Optional[List[UUID]] = None
    lead_id: Optional[UUID] = None


class TextIn(BaseModel):
    text: str = Field(min_length=1, max_length=4000)


class AnswerIn(BaseModel):
    answer: Optional[str] = Field(default=None, max_length=4000)


class ExtensionIn(BaseModel):
    new_date: date
    note: Optional[str] = Field(default=None, max_length=1000)


class ResolveIn(BaseModel):
    approve: bool = True


class ReminderIn(BaseModel):
    remind_at: datetime
    note: Optional[str] = Field(default=None, max_length=500)


def run(fn, *args):
    with db.tx() as conn:
        return fn(conn, *args)


@router.get("")
def board(a: CurrentUser = Depends(staff)):
    return run(service.board, a)


@router.post("/items", status_code=201)
def create(body: ItemIn, a: CurrentUser = Depends(work)):
    return run(service.create, a, body)


@router.get("/items/{tid}")
def detail(tid: UUID, a: CurrentUser = Depends(work)):
    return run(service.detail, a, tid)


@router.patch("/items/{tid}")
def update(tid: UUID, body: ItemPatch, a: CurrentUser = Depends(work)):
    return run(service.update, a, tid, body)


@router.post("/items/{tid}/comments", status_code=201)
def comment(tid: UUID, body: TextIn, a: CurrentUser = Depends(work)):
    return run(service.add_comment, a, tid, body.text)


@router.post("/items/{tid}/queries", status_code=201)
def query(tid: UUID, body: TextIn, a: CurrentUser = Depends(work)):
    return run(service.raise_query, a, tid, body.text)


@router.post("/items/{tid}/queries/{qid}/resolve")
def query_done(tid: UUID, qid: UUID, body: AnswerIn, a: CurrentUser = Depends(work)):
    return run(service.resolve_query, a, tid, qid, body.answer)


@router.post("/items/{tid}/extension", status_code=201)
def extension(tid: UUID, body: ExtensionIn, a: CurrentUser = Depends(work)):
    return run(service.request_extension, a, tid, body)


@router.post("/items/{tid}/reminders", status_code=201)
def reminder(tid: UUID, body: ReminderIn, a: CurrentUser = Depends(work)):
    return run(service.add_reminder, a, tid, body.remind_at, body.note)


@router.post("/actions/{aid}/resolve")
def resolve(aid: UUID, body: ResolveIn, a: CurrentUser = Depends(work_lead)):
    return run(service.resolve_action, a, aid, body.approve)
