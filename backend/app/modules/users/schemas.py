from typing import List, Literal, Optional
from uuid import UUID

from pydantic import BaseModel, Field


# The screens a tick in User Management > Permissions can switch; the same list as MODULE_SCREENS in the web app.
Screen = Literal["dashboard", "workspace", "gst", "tds", "audit", "clients", "documents", "communication", "users", "subscription"]


class PermissionIn(BaseModel):
    screen: Screen
    can_view: bool = False
    can_create: bool = False
    can_edit: bool = False
    can_delete: bool = False


class UserCreate(BaseModel):
    email: str = Field(min_length=3, max_length=255)
    full_name: str = Field(min_length=1, max_length=255)
    role: str = "article"
    phone: Optional[str] = Field(default=None, max_length=20)
    password: Optional[str] = Field(default=None, min_length=8, max_length=128)  # empty: an activation link is made instead (A3)
    emergency_name: Optional[str] = Field(default=None, max_length=255)
    emergency_phone: Optional[str] = Field(default=None, max_length=20)
    is_active: bool = True
    permissions: Optional[List[PermissionIn]] = None
    client_id: Optional[UUID] = None  # for client logins: the client they belong to
    reports_to: Optional[UUID] = None  # for articles: the CA they work under


class UserUpdate(BaseModel):
    client_id: Optional[UUID] = None
    reports_to: Optional[UUID] = None
    full_name: Optional[str] = Field(default=None, min_length=1, max_length=255)
    phone: Optional[str] = Field(default=None, max_length=20)
    role: Optional[str] = None
    is_active: Optional[bool] = None
