from uuid import UUID

from fastapi import APIRouter, Depends, Response, status

from app.core import db
from app.core.deps import STAFF, CurrentUser, get_current_user, require_roles
from app.modules.tasks import service
from app.modules.tasks.schemas import TaskCreate, TaskUpdate

router = APIRouter(prefix="/tasks", tags=["tasks"])


@router.get("")
def list_tasks(actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.list_tasks(conn, actor)


@router.post("", status_code=status.HTTP_201_CREATED)
def create_task(body: TaskCreate, actor: CurrentUser = Depends(require_roles(*STAFF))):
    with db.tx() as conn:
        return service.create_task(conn, actor, body)


@router.get("/{task_id}")
def get_task(task_id: UUID, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.get_task(conn, actor, task_id)


@router.patch("/{task_id}")
def update_task(task_id: UUID, body: TaskUpdate, actor: CurrentUser = Depends(require_roles(*STAFF))):
    with db.tx() as conn:
        return service.update_task(conn, actor, task_id, body)


@router.patch("/{task_id}/documents/{doc_id}/upload", status_code=status.HTTP_204_NO_CONTENT)
def mark_doc_uploaded(task_id: UUID, doc_id: UUID, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        service.mark_doc_uploaded(conn, actor, task_id, doc_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
