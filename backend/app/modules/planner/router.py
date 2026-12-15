from datetime import date, datetime, time
from typing import List, Literal, Optional
from uuid import UUID

from fastapi import APIRouter, Depends, Response
from pydantic import BaseModel, Field

from app.core import db
from app.core.deps import STAFF, CurrentUser, require_roles
from app.modules.planner import service
from app.modules.users.schemas import PermissionIn, Screen

router = APIRouter(prefix="/planner", tags=["planner"])
staff, lead = require_roles(*STAFF), require_roles(*service.LEADS)
NOTHING = Response(status_code=204)


class EventIn(BaseModel):
    title: str = Field(min_length=1, max_length=255)
    description: Optional[str] = Field(default=None, max_length=4000)
    date: date
    start_time: Optional[time] = None
    end_time: Optional[time] = None
    type: Literal["Meetings", "Self Reviews", "Task Reminders", "Client Follow-ups", "Internal Reminders", "Important Deadlines", "Custom Alerts"]
    remind_minutes: int = Field(default=0, ge=0, le=43200)
    shared_with: List[UUID] = Field(default=[], max_length=50)
    completed: bool = False


class PersonalIn(BaseModel):
    kind: Literal["task", "reminder", "meeting", "communication", "document", "alert"]
    title: str = Field(min_length=1, max_length=255)
    detail: Optional[str] = Field(default=None, max_length=4000)
    at: Optional[datetime] = None


class HeadIn(BaseModel):
    title: str = Field(min_length=1, max_length=255)
    items: List[str] = Field(min_length=1, max_length=200)


class ChecklistIn(BaseModel):
    title: str = Field(min_length=1, max_length=255)
    sub_heads: List[HeadIn] = Field(min_length=1, max_length=50)
    assignee_ids: List[UUID] = Field(default=[], max_length=50)


class UserRequest(BaseModel):
    full_name: str = Field(min_length=1, max_length=255)
    email: str = Field(min_length=3, max_length=255)
    role: str = "article"
    phone: Optional[str] = Field(default=None, max_length=20)
    password: str = Field(min_length=8, max_length=128)
    emergency_name: Optional[str] = Field(default=None, max_length=255)
    emergency_phone: Optional[str] = Field(default=None, max_length=20)
    reports_to: Optional[UUID] = None
    permissions: List[Screen] = Field(default=[], max_length=30)


class PermissionRequest(BaseModel):
    user_id: UUID
    permissions: List[PermissionIn] = Field(min_length=1, max_length=40)


class Decision(BaseModel):
    approve: bool
    reason: Optional[str] = Field(default=None, max_length=1000)


def run(fn, *args):
    with db.tx() as conn:
        return fn(conn, *args)


@router.get("/events")
def events(a: CurrentUser = Depends(staff)):
    return run(service.events, a)


@router.post("/events", status_code=201)
def event_add(body: EventIn, a: CurrentUser = Depends(staff)):
    return run(service.save_event, a, body)


@router.put("/events/{eid}")
def event_edit(eid: UUID, body: EventIn, a: CurrentUser = Depends(staff)):
    return run(service.save_event, a, body, eid)


@router.post("/events/{eid}/toggle")
def event_toggle(eid: UUID, a: CurrentUser = Depends(staff)):
    return run(service.toggle_event, a, eid)


@router.delete("/events/{eid}", status_code=204)
def event_delete(eid: UUID, a: CurrentUser = Depends(staff)):
    run(service.delete_event, a, eid)
    return NOTHING


@router.get("/items")
def items(a: CurrentUser = Depends(staff)):
    return run(service.items, a)


@router.post("/items", status_code=201)
def item_add(body: PersonalIn, a: CurrentUser = Depends(staff)):
    return run(service.add_item, a, body)


@router.delete("/items/{iid}", status_code=204)
def item_delete(iid: UUID, a: CurrentUser = Depends(staff)):
    run(service.delete_item, a, iid)
    return NOTHING


@router.get("/checklists")
def checklists(a: CurrentUser = Depends(staff)):
    return run(service.checklists, a)


@router.post("/checklists", status_code=201)
def checklist_add(body: ChecklistIn, a: CurrentUser = Depends(staff)):
    return run(service.add_checklist, a, body)


@router.post("/checklists/{cid}/items/{iid}/toggle")
def checklist_tick(cid: UUID, iid: UUID, a: CurrentUser = Depends(staff)):
    return run(service.toggle_line, a, cid, iid)


@router.delete("/checklists/{cid}", status_code=204)
def checklist_delete(cid: UUID, a: CurrentUser = Depends(staff)):
    run(service.delete_checklist, a, cid)
    return NOTHING


@router.get("/approvals")
def approvals(a: CurrentUser = Depends(staff)):
    return run(service.approvals, a)


@router.post("/approvals/users", status_code=201)
def approval_user(body: UserRequest, a: CurrentUser = Depends(lead)):
    return run(service.ask_for_user, a, body)


@router.post("/approvals/permissions", status_code=201)
def approval_permissions(body: PermissionRequest, a: CurrentUser = Depends(lead)):
    return run(service.ask_for_permissions, a, body)


@router.post("/approvals/{aid}/decide")
def approval_decide(aid: UUID, body: Decision, a: CurrentUser = Depends(lead)):
    return run(service.decide, a, aid, body.approve, body.reason)
