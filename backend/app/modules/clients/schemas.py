from datetime import date
from decimal import Decimal
from typing import Any, Dict, List, Literal, Optional
from uuid import UUID

from pydantic import BaseModel, Field, field_validator


class Place(BaseModel):
    address: Optional[str] = Field(default=None, max_length=1000)
    city: Optional[str] = Field(default=None, max_length=100)
    state: Optional[str] = Field(default=None, max_length=100)
    pincode: Optional[str] = Field(default=None, max_length=10)
    country: Optional[str] = Field(default="India", max_length=100)


class BranchIn(Place):
    pan: Optional[str] = Field(default=None, pattern=r"^[A-Z]{5}[0-9]{4}[A-Z]$")
    state_code: str = Field(default="00", max_length=10)


class ContactIn(BaseModel):
    type: Literal["secondary", "additional"] = "additional"
    name: str = Field(min_length=1, max_length=255)
    designation: Optional[str] = Field(default=None, max_length=100)
    phone: Optional[str] = Field(default=None, max_length=20)
    email: Optional[str] = Field(default=None, max_length=255)


class GstIn(BaseModel):
    gstin: str = Field(pattern=r"^[0-9]{2}[A-Z0-9]{13}$")
    registration_type: str = Field(default="regular", max_length=50)
    frequency: Literal["monthly", "quarterly"] = "monthly"
    username: Optional[str] = Field(default=None, max_length=255)
    password: Optional[str] = Field(default=None, max_length=255)


class RegistrationIn(BaseModel):
    type: str = Field(min_length=1, max_length=50)
    number: Optional[str] = Field(default=None, max_length=100)
    details: Dict[str, Any] = {}
    username: Optional[str] = Field(default=None, max_length=255)
    password: Optional[str] = Field(default=None, max_length=255)


class OnboardingDetails(BaseModel):
    display_name: Optional[str] = Field(default=None, max_length=255)
    organization_type: str = Field(default="other", max_length=50)
    nature_of_business: Optional[str] = Field(default=None, max_length=1000)
    industry: Optional[str] = Field(default=None, max_length=100)
    pan_holder_name: Optional[str] = Field(default=None, max_length=255)
    cin: Optional[str] = Field(default=None, max_length=21)
    llpin: Optional[str] = Field(default=None, max_length=20)
    aadhaar: Optional[str] = Field(default=None, pattern=r"^[0-9]{12}$")
    incorporation_date: Optional[date] = None
    authorized_capital: Optional[Decimal] = Field(default=None, ge=0)
    paid_up_capital: Optional[Decimal] = Field(default=None, ge=0)
    state_code: str = Field(default="00", max_length=10)
    place: Place = Place()
    designation: Optional[str] = Field(default=None, max_length=100)
    contacts: List[ContactIn] = Field(default=[], max_length=50)
    branches: List[BranchIn] = Field(default=[], max_length=100)
    gst: List[GstIn] = Field(default=[], max_length=40)
    registrations: List[RegistrationIn] = Field(default=[], max_length=40)
    communication: Dict[str, Any] = {}
    compliance: Dict[str, Any] = {}


class PanIn(BaseModel):
    pan: Optional[str] = Field(default=None, pattern=r"^[A-Z]{5}[0-9]{4}[A-Z]$")

    @field_validator("pan", mode="before")
    @classmethod
    def tidy_pan(cls, v):
        return (v.strip().upper() or None) if isinstance(v, str) else v


class ClientCreate(PanIn):
    pan: str = Field(pattern=r"^[A-Z]{5}[0-9]{4}[A-Z]$")  # required: the firm's subscription counts clients by PAN
    legal_name: str = Field(min_length=1, max_length=255)
    trade_name: Optional[str] = Field(default=None, max_length=255)
    gstin: Optional[str] = Field(default=None, max_length=15)
    contact_name: str = Field(min_length=1, max_length=255)
    contact_email: str = Field(min_length=3, max_length=255)
    contact_phone: str = Field(min_length=3, max_length=20)
    address: Optional[str] = None
    state: Optional[str] = Field(default=None, max_length=100)
    assigned_admin_id: Optional[UUID] = None
    assigned_article_id: Optional[UUID] = None
    gst_enabled: bool = False
    tds_enabled: bool = False
    audit_enabled: bool = False
    is_active: bool = True
    details: Optional[OnboardingDetails] = None  # the rest of the onboarding form


class ClientUpdate(PanIn):
    legal_name: Optional[str] = Field(default=None, min_length=1, max_length=255)
    trade_name: Optional[str] = Field(default=None, max_length=255)
    contact_name: Optional[str] = Field(default=None, max_length=255)
    contact_email: Optional[str] = Field(default=None, max_length=255)
    contact_phone: Optional[str] = Field(default=None, max_length=20)
    assigned_admin_id: Optional[UUID] = None
    assigned_article_id: Optional[UUID] = None
    gst_enabled: Optional[bool] = None
    tds_enabled: Optional[bool] = None
    audit_enabled: Optional[bool] = None
    is_active: Optional[bool] = None
