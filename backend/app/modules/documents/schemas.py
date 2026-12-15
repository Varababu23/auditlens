import re
from typing import Literal, Optional
from uuid import UUID

from pydantic import BaseModel, Field, field_validator


class _FileIn(BaseModel):
    file_name: str = Field(min_length=1, max_length=255)
    file_size_bytes: int = Field(gt=0)

    @field_validator("file_name")
    @classmethod
    def _plain_name(cls, v: str) -> str:
        v = v.strip()
        if not v or re.search(r"[/\\\x00-\x1f]", v):
            raise ValueError("file_name must be a plain file name")
        return v


class UploadStart(_FileIn):
    """The server chooses the bucket and the key; they can never be supplied by the caller."""
    owner_scope: Literal["client", "staff", "firm"] = "client"
    client_id: Optional[UUID] = None
    module: str = Field(default="general", max_length=30)
    category: str = Field(default="document", max_length=100)
    name: Optional[str] = Field(default=None, max_length=255)
    document_type: Optional[str] = Field(default=None, max_length=100)
    financial_year: Optional[str] = Field(default=None, max_length=20)


class VerifyIn(BaseModel):
    verified: bool


class VersionStart(_FileIn):
    change_summary: Optional[str] = Field(default=None, max_length=2000)
