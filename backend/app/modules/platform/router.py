from typing import Optional
from uuid import UUID

from fastapi import APIRouter, Depends, Query, status

from app.core import db
from app.core.deps import CurrentUser, require_roles
from app.modules.platform import service
from app.modules.platform.schemas import (FirmCreate, FirmUpdate, InvoiceCreate, PaymentCreate, PlanCreate, PlanUpdate,
                                          SubscriptionUpdate, UserSwitch)

router = APIRouter(prefix="/platform", tags=["platform"])
OWNER = require_roles(service.ROLE)  # only the platform owner; no firm role can reach these


@router.get("/firms")
def list_firms(_: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.list_firms(conn)


@router.post("/firms", status_code=status.HTTP_201_CREATED)
def create_firm(body: FirmCreate, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.create_firm(conn, actor, body)


@router.patch("/firms/{firm_id}")
def update_firm(firm_id: UUID, body: FirmUpdate, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.update_firm(conn, actor, firm_id, body)


@router.get("/firms/{firm_id}/users")
def firm_users(firm_id: UUID, _: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.firm_users(conn, firm_id)


@router.post("/users/{user_id}/password-link", status_code=status.HTTP_201_CREATED)
def password_link(user_id: UUID, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.password_link(conn, actor, user_id)


@router.post("/users/{user_id}/reset-mfa", status_code=status.HTTP_204_NO_CONTENT)
def reset_mfa(user_id: UUID, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        service.reset_mfa(conn, actor, user_id)


@router.put("/users/{user_id}/active", status_code=status.HTTP_204_NO_CONTENT)
def switch_user(user_id: UUID, body: UserSwitch, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        service.switch_user(conn, actor, user_id, body.is_active)


@router.get("/billing")
def billing(_: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.billing(conn)


@router.patch("/subscriptions/{sub_id}")
def update_subscription(sub_id: UUID, body: SubscriptionUpdate, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.update_subscription(conn, actor, sub_id, body)


@router.get("/plans")
def list_plans(_: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.list_plans(conn)


@router.post("/plans", status_code=status.HTTP_201_CREATED)
def create_plan(body: PlanCreate, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.create_plan(conn, actor, body)


@router.patch("/plans/{plan_id}")
def update_plan(plan_id: UUID, body: PlanUpdate, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.update_plan(conn, actor, plan_id, body)


@router.post("/invoices", status_code=status.HTTP_201_CREATED)
def create_invoice(body: InvoiceCreate, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.create_invoice(conn, actor, body)


@router.post("/invoices/{invoice_id}/payments", status_code=status.HTTP_201_CREATED)
def record_payment(invoice_id: UUID, body: PaymentCreate, actor: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.record_payment(conn, actor, invoice_id, body)


@router.get("/logs")
def logs(firm_id: Optional[UUID] = None, limit: int = Query(default=200, ge=1, le=1000), _: CurrentUser = Depends(OWNER)):
    with db.tx() as conn:
        return service.logs(conn, firm_id, limit)
