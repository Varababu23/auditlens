from uuid import UUID

from fastapi import APIRouter, Depends, status

from app.core import db
from app.core.deps import STAFF, CurrentUser, get_current_user, require_roles
from app.modules.clients import service
from app.modules.clients.schemas import ClientCreate, ClientUpdate

router = APIRouter(prefix="/clients", tags=["clients"])


@router.get("")
def list_clients(actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.list_clients(conn, actor)


@router.get("/pan-limit")
def pan_limit(actor: CurrentUser = Depends(require_roles("super_admin", "admin"))):
    """Places of the firm's PAN limit: used, available, and whether a client can be added today."""
    with db.tx() as conn:
        return service.pan_limit(conn, actor)


@router.post("", status_code=status.HTTP_201_CREATED)
def create_client(body: ClientCreate, actor: CurrentUser = Depends(require_roles("super_admin", "admin"))):
    with db.tx() as conn:
        return service.create_client(conn, actor, body)


@router.get("/{client_id}")
def get_client(client_id: UUID, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.get_client(conn, actor, client_id)


@router.patch("/{client_id}")
def update_client(client_id: UUID, body: ClientUpdate, actor: CurrentUser = Depends(require_roles("super_admin", "admin"))):
    with db.tx() as conn:
        return service.update_client(conn, actor, client_id, body)


@router.get("/{client_id}/activity")
def client_activity(client_id: UUID, actor: CurrentUser = Depends(require_roles(*STAFF))):
    with db.tx() as conn:
        return service.client_activity(conn, actor, client_id)
