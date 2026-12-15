from datetime import date
from typing import List, Literal, Optional
from uuid import UUID

from pydantic import BaseModel, Field

TaskStatus = Literal["todo", "in_progress", "in_review", "done"]
TaskType = Literal["gst", "tds", "audit", "other"]


class DocRequestIn(BaseModel):
    name: str = Field(min_length=1, max_length=255)
    description: Optional[str] = None
    is_required: bool = True


class TaskCreate(BaseModel):
    client_id: UUID
    title: str = Field(min_length=1, max_length=255)
    task_type: TaskType = "other"
    assigned_to_id: Optional[UUID] = None
    priority: int = Field(default=2, ge=1, le=3)
    deadline: Optional[date] = None
    description: Optional[str] = None
    document_requests: List[DocRequestIn] = []


class TaskUpdate(BaseModel):
    title: Optional[str] = Field(default=None, min_length=1, max_length=255)
    description: Optional[str] = None
    task_type: Optional[TaskType] = None
    status: Optional[TaskStatus] = None
    priority: Optional[int] = Field(default=None, ge=1, le=3)
    deadline: Optional[date] = None
    assigned_to_id: Optional[UUID] = None
