from datetime import date
from typing import Optional
from uuid import UUID

from pydantic import BaseModel, Field, field_validator

# Plans are no longer fixed here: they are read from billing_schema.subscription_plans (A2, 12 Dec 2026).
PLAN_CODE = r"^[a-z][a-z0-9_]{1,29}$"


def _tidy(v):
    return (v.strip() or None) if isinstance(v, str) else v


class FirmDetails(BaseModel):
    """The firm's registration details (M025). All optional, so a firm can be completed step by step."""
    display_name: Optional[str] = Field(default=None, max_length=255)
    firm_type: Optional[str] = Field(default=None, pattern=r"^(proprietorship|partnership|llp|company|other)$")
    registration_no: Optional[str] = Field(default=None, max_length=50)
    icai_frn: Optional[str] = Field(default=None, max_length=20)
    tan: Optional[str] = Field(default=None, pattern=r"^[A-Z]{4}[0-9]{5}[A-Z]$")
    website: Optional[str] = Field(default=None, max_length=255)
    address_line1: Optional[str] = Field(default=None, max_length=255)
    address_line2: Optional[str] = Field(default=None, max_length=255)
    city: Optional[str] = Field(default=None, max_length=100)
    district: Optional[str] = Field(default=None, max_length=100)
    state: Optional[str] = Field(default=None, max_length=100)
    country: Optional[str] = Field(default=None, max_length=100)
    pin_code: Optional[str] = Field(default=None, pattern=r"^[0-9]{6}$")
    timezone: Optional[str] = Field(default=None, max_length=50)
    fy_start_month: Optional[int] = Field(default=None, ge=1, le=12)
    billing_contact_name: Optional[str] = Field(default=None, max_length=255)
    billing_email: Optional[str] = Field(default=None, max_length=255)
    billing_mobile: Optional[str] = Field(default=None, pattern=r"^[0-9+ ]{10,15}$")
    billing_address: Optional[str] = Field(default=None, max_length=2000)

    @field_validator("display_name", "firm_type", "registration_no", "icai_frn", "website", "address_line1", "address_line2", "city", "district", "state",
                     "country", "pin_code", "timezone", "billing_contact_name", "billing_email", "billing_mobile", "billing_address", mode="before")
    @classmethod
    def tidy(cls, v):
        return _tidy(v)

    @field_validator("tan", mode="before")
    @classmethod
    def upper_tan(cls, v):
        return (v.strip().upper() or None) if isinstance(v, str) else v


DETAIL_FIELDS = tuple(FirmDetails.model_fields)


class FirmCreate(FirmDetails):
    code: str = Field(pattern=r"^[A-Z][A-Z0-9]{1,19}$")              # short firm code, e.g. LOTUS
    name: str = Field(min_length=2, max_length=255)
    email: str = Field(min_length=3, max_length=255)
    mobile: str = Field(pattern=r"^[0-9+ ]{10,15}$")
    gstin: Optional[str] = Field(default=None, pattern=r"^[0-9]{2}[A-Z0-9]{13}$")
    pan: Optional[str] = Field(default=None, pattern=r"^[A-Z]{5}[0-9]{4}[A-Z]$")
    plan: str = Field(pattern=PLAN_CODE)                             # one of the active plans
    # Left empty, these come from the plan. Nothing commercial is fixed in the code.
    max_users: Optional[int] = Field(default=None, ge=1, le=10000)
    max_clients: Optional[int] = Field(default=None, ge=0, le=100000)  # the PAN limit
    storage_limit_gb: Optional[int] = Field(default=None, ge=1, le=100000)
    amount: Optional[float] = Field(default=None, ge=0)
    # the firm's first Super Admin
    admin_name: str = Field(min_length=2, max_length=255)
    admin_email: str = Field(min_length=3, max_length=255)
    admin_mobile: Optional[str] = Field(default=None, pattern=r"^[0-9+ ]{10,15}$")
    # no password here (A3): the Super Admin gets a one-time activation link and chooses their own

    @field_validator("code", "gstin", "pan", mode="before")
    @classmethod
    def upper(cls, v):
        return v.strip().upper() if isinstance(v, str) and v.strip() else None if v == "" else v

    @field_validator("plan", mode="before")
    @classmethod
    def lower_plan(cls, v):
        return v.strip().lower() if isinstance(v, str) else v


class FirmUpdate(FirmDetails):
    name: Optional[str] = Field(default=None, min_length=2, max_length=255)
    email: Optional[str] = Field(default=None, min_length=3, max_length=255)
    mobile: Optional[str] = Field(default=None, pattern=r"^[0-9+ ]{10,15}$")
    is_active: Optional[bool] = None
    status: Optional[str] = Field(default=None, pattern=r"^(active|suspended|archived)$")  # the other states are set by the infrastructure checks (A7)
    max_users: Optional[int] = Field(default=None, ge=1, le=10000)
    storage_limit_gb: Optional[int] = Field(default=None, ge=1, le=100000)


class PlanCreate(BaseModel):
    code: str = Field(pattern=PLAN_CODE)
    name: str = Field(min_length=2, max_length=100)
    billing_cycle: str = Field(pattern=r"^(monthly|annual)$")
    max_clients: int = Field(ge=0, le=100000)          # the PAN limit
    max_users: int = Field(ge=1, le=10000)
    storage_gb: int = Field(ge=1, le=100000)
    price: float = Field(ge=0)
    currency: str = Field(default="INR", pattern=r"^[A-Z]{3}$")
    tax_percent: Optional[float] = Field(default=None, ge=0, le=100)
    trial_days: Optional[int] = Field(default=None, ge=0, le=365)
    grace_days: Optional[int] = Field(default=None, ge=0, le=365)
    description: Optional[str] = Field(default=None, max_length=2000)
    is_active: bool = True

    @field_validator("code", mode="before")
    @classmethod
    def lower(cls, v):
        return v.strip().lower() if isinstance(v, str) else v


class PlanUpdate(BaseModel):
    name: Optional[str] = Field(default=None, min_length=2, max_length=100)
    billing_cycle: Optional[str] = Field(default=None, pattern=r"^(monthly|annual)$")
    max_clients: Optional[int] = Field(default=None, ge=0, le=100000)
    max_users: Optional[int] = Field(default=None, ge=1, le=10000)
    storage_gb: Optional[int] = Field(default=None, ge=1, le=100000)
    price: Optional[float] = Field(default=None, ge=0)
    tax_percent: Optional[float] = Field(default=None, ge=0, le=100)
    trial_days: Optional[int] = Field(default=None, ge=0, le=365)
    grace_days: Optional[int] = Field(default=None, ge=0, le=365)
    description: Optional[str] = Field(default=None, max_length=2000)
    is_active: Optional[bool] = None


class SubscriptionUpdate(BaseModel):
    plan: Optional[str] = None
    status: Optional[str] = Field(default=None, pattern=r"^(trial|active|grace|expired|suspended|cancelled)$")
    start_date: Optional[date] = None
    expiry_date: Optional[date] = None
    trial_ends_on: Optional[date] = None
    grace_ends_on: Optional[date] = None
    max_users: Optional[int] = Field(default=None, ge=1, le=10000)
    max_clients: Optional[int] = Field(default=None, ge=0, le=100000)   # the PAN limit of the plan part
    extra_pan_capacity: Optional[int] = Field(default=None, ge=0, le=100000)
    amount_paid: Optional[float] = Field(default=None, ge=0)
    note: Optional[str] = Field(default=None, max_length=1000)

    @field_validator("plan", mode="before")
    @classmethod
    def lower_plan(cls, v):
        return v.strip().lower() if isinstance(v, str) and v.strip() else None


class InvoiceCreate(BaseModel):
    subscription_id: UUID
    invoice_no: str = Field(min_length=1, max_length=50)
    amount: float = Field(gt=0)
    due_date: date


class PaymentCreate(BaseModel):
    amount: float = Field(gt=0)
    paid_on: date
    mode: str = Field(pattern=r"^(bank_transfer|upi|cheque|card|cash|other)$")
    reference: Optional[str] = Field(default=None, max_length=100)
    note: Optional[str] = Field(default=None, max_length=1000)


class UserSwitch(BaseModel):
    is_active: bool
