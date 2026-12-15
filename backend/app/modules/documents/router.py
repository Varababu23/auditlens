from typing import Optional
from uuid import UUID

from fastapi import APIRouter, Depends, Query, Response, status

from app.core import db, financial_years
from app.core.deps import STAFF, CurrentUser, get_current_user, require_roles, require_screen
from app.modules.documents import service
from app.modules.documents.schemas import UploadStart, VerifyIn, VersionStart

router = APIRouter(prefix="/documents", tags=["documents"])


@router.get("")
def list_documents(client_id: Optional[UUID] = None, module: Optional[str] = None, category: Optional[str] = None,
                   actor: CurrentUser = Depends(require_screen("documents"))):
    with db.tx() as conn:
        return service.list_documents(conn, actor, client_id, module, category)


@router.get("/financial-years")
def list_financial_years(actor: CurrentUser = Depends(require_roles(*STAFF))):
    """The firm's years, newest first. Documents can be added to the open ones."""
    with db.tx() as conn:
        return financial_years.years(conn, actor.tenant_id)


@router.post("/uploads", status_code=status.HTTP_201_CREATED)
def start_upload(body: UploadStart, actor: CurrentUser = Depends(get_current_user)):
    """Returns a 10-minute link. Send the file to it as a form post: all `fields` first, then `file`. Then call /complete."""
    with db.tx() as conn:
        return service.start_upload(conn, actor, body)


@router.post("/{doc_id}/complete")
def complete_upload(doc_id: UUID, actor: CurrentUser = Depends(get_current_user)):
    return service.complete_upload(actor, doc_id)  # manages its own short transactions


@router.get("/{doc_id}")
def get_document(doc_id: UUID, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.get_document(conn, actor, doc_id)


@router.get("/{doc_id}/download-url")
def download_url(doc_id: UUID, version: Optional[int] = Query(default=None, ge=1), actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.download_url(conn, actor, doc_id, version)


@router.get("/{doc_id}/versions")
def list_versions(doc_id: UUID, actor: CurrentUser = Depends(require_roles(*STAFF))):
    with db.tx() as conn:
        return service.list_versions(conn, actor, doc_id)


@router.post("/{doc_id}/versions", status_code=status.HTTP_201_CREATED)
def start_version(doc_id: UUID, body: VersionStart, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.start_version(conn, actor, doc_id, body)


@router.put("/{doc_id}/verified")
def set_verified(doc_id: UUID, body: VerifyIn, actor: CurrentUser = Depends(require_roles(*STAFF))):
    with db.tx() as conn:
        return service.set_verified(conn, actor, doc_id, body.verified)


@router.delete("/{doc_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_document(doc_id: UUID, actor: CurrentUser = Depends(require_roles(*STAFF))):
    with db.tx() as conn:
        service.delete_document(conn, actor, doc_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
