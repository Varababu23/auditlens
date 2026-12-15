from typing import List
from uuid import UUID

from fastapi import APIRouter, Depends, Response, status

from app.core import db
from app.core.deps import CurrentUser, get_current_user, require_roles
from app.modules.users import service
from app.modules.users.schemas import PermissionIn, UserCreate, UserUpdate

router = APIRouter(prefix="/users", tags=["users"])


@router.get("")
def list_users(actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.list_users(conn, actor)


@router.get("/{user_id}")
def get_user(user_id: UUID, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        if actor.role == "client" and user_id != actor.id:
            from fastapi import HTTPException
            raise HTTPException(status.HTTP_403_FORBIDDEN, "You do not have permission to perform this action")
        return service.hide_private(actor, service.get_user(conn, actor.tenant_id, user_id))


@router.post("", status_code=status.HTTP_201_CREATED)
def create_user(body: UserCreate, actor: CurrentUser = Depends(require_roles("super_admin"))):
    with db.tx() as conn:
        return service.create_user(conn, actor, body)


@router.patch("/{user_id}")
def update_user(user_id: UUID, body: UserUpdate, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.update_user(conn, actor, user_id, body)


@router.delete("/{user_id}", status_code=status.HTTP_204_NO_CONTENT)
def delete_user(user_id: UUID, actor: CurrentUser = Depends(require_roles("super_admin"))):
    with db.tx() as conn:
        service.delete_user(conn, actor, user_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/{user_id}/password-link", status_code=status.HTTP_201_CREATED)
def password_link(user_id: UUID, actor: CurrentUser = Depends(require_roles("super_admin"))):
    with db.tx() as conn:
        return service.password_link(conn, actor, user_id)


@router.post("/{user_id}/reset-mfa", status_code=status.HTTP_204_NO_CONTENT)
def reset_mfa(user_id: UUID, actor: CurrentUser = Depends(require_roles("super_admin"))):
    with db.tx() as conn:
        service.reset_mfa(conn, actor, user_id)


@router.put("/{user_id}/permissions")
def set_permissions(user_id: UUID, body: List[PermissionIn], actor: CurrentUser = Depends(require_roles("super_admin"))):
    with db.tx() as conn:
        return service.set_permissions(conn, actor, user_id, body)
