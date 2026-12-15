from uuid import UUID

from fastapi import APIRouter, Depends, Response, status

from app.core import db
from app.core.deps import CurrentUser, get_current_user
from app.modules.alerts import service
from app.modules.workcenter.service import deliver_reminders

router = APIRouter(prefix="/alerts", tags=["alerts"])


@router.get("")
def list_alerts(unread_only: bool = False, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        deliver_reminders(conn, actor)
        return service.list_alerts(conn, actor, unread_only)


@router.patch("/{alert_id}/read", status_code=status.HTTP_204_NO_CONTENT)
def mark_read(alert_id: UUID, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        service.mark_read(conn, actor, alert_id)
    return Response(status_code=status.HTTP_204_NO_CONTENT)


@router.post("/read-all", status_code=status.HTTP_204_NO_CONTENT)
def mark_all_read(actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        service.mark_all_read(conn, actor)
    return Response(status_code=status.HTTP_204_NO_CONTENT)
