from datetime import date
from typing import List, Optional
from uuid import UUID

from pydantic import BaseModel, Field

from app.modules.tasks.schemas import DocRequestIn


class RequestCreate(BaseModel):
    client_id: UUID
    title: str = Field(min_length=1, max_length=255)  # what the papers are for, e.g. "GSTR-1 June 2026"
    due_date: Optional[date] = None
    items: List[DocRequestIn] = Field(min_length=1, max_length=100)


class ItemDocument(BaseModel):
    document_id: UUID
