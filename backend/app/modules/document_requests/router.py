from typing import Optional
from uuid import UUID

from fastapi import APIRouter, Depends, status

from app.core import db
from app.core.deps import STAFF, CurrentUser, get_current_user, require_roles
from app.modules.document_requests import service
from app.modules.document_requests.schemas import ItemDocument, RequestCreate

router = APIRouter(prefix="/document-requests", tags=["document requests"])


@router.get("")
def list_items(client_id: Optional[UUID] = None, actor: CurrentUser = Depends(get_current_user)):
    """One row per requested document."""
    with db.tx() as conn:
        return service.list_items(conn, actor, client_id)


@router.post("", status_code=status.HTTP_201_CREATED)
def create_request(body: RequestCreate, actor: CurrentUser = Depends(require_roles(*STAFF))):
    with db.tx() as conn:
        return service.create_request(conn, actor, body)


@router.put("/items/{item_id}/document")
def attach_document(item_id: UUID, body: ItemDocument, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.attach_document(conn, actor, item_id, body.document_id)
