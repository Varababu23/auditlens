from typing import List, Literal, Optional
from uuid import UUID

from pydantic import BaseModel, Field

Channel = Literal["whatsapp", "email"]
Purpose = Literal["message", "document_request", "reminder", "overdue", "query", "query_reply", "update"]


class ThreadCreate(BaseModel):
    title: Optional[str] = Field(default=None, max_length=255)
    participant_ids: List[UUID] = Field(min_length=1)
    is_group: bool = False
    is_sensitive: bool = False
    client_id: Optional[UUID] = None       # a group about one client
    engagement_id: Optional[UUID] = None   # a group about one audit engagement


class ThreadUpdate(BaseModel):
    title: Optional[str] = Field(default=None, max_length=255)
    add_ids: List[UUID] = []
    is_sensitive: Optional[bool] = None
    assigned_to_id: Optional[UUID] = None
    status: Optional[Literal["open", "closed"]] = None


class AttachmentRef(BaseModel):
    document_id: UUID


class MessageCreate(BaseModel):
    content: str = Field(default="", max_length=10000)
    attachments: List[AttachmentRef] = []
    subject: Optional[str] = Field(default=None, max_length=500)
    purpose: Optional[Purpose] = None
    document_request_id: Optional[UUID] = None


class ClientMessage(BaseModel):
    """A new message to a client by WhatsApp or e-mail."""
    client_id: UUID
    channel: Channel
    content: str = Field(min_length=1, max_length=4000)
    subject: Optional[str] = Field(default=None, max_length=500)
    purpose: Purpose = "message"
    document_request_id: Optional[UUID] = None


class RequestSend(BaseModel):
    channel: Channel


class Assign(BaseModel):
    client_id: UUID


class ChannelSettingUpdate(BaseModel):
    provider: Optional[Literal["test", "meta", "gmail"]] = None
    is_enabled: Optional[bool] = None
    sender_address: Optional[str] = Field(default=None, max_length=255)
    auto_reminders: Optional[bool] = None
    reminder_days: Optional[int] = Field(default=None, ge=0, le=30)


class TestFile(BaseModel):
    file_name: str = Field(min_length=1, max_length=255)
    data_base64: str = Field(max_length=20_000_000)


class TestInbound(BaseModel):
    """Test channel only: a message as if a client had sent it by WhatsApp or e-mail."""
    channel: Channel
    sender: str = Field(min_length=3, max_length=255)
    content: str = Field(default="", max_length=4000)
    subject: Optional[str] = Field(default=None, max_length=500)
    reply_to_message_id: Optional[UUID] = None
    files: List[TestFile] = []
