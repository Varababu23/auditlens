from fastapi import APIRouter, Depends

from app.core import db
from app.core.deps import CurrentUser, get_current_user
from app.modules.dashboard import service

router = APIRouter(prefix="/dashboard", tags=["dashboard"])


@router.get("")
def dashboard(actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.get_dashboard(conn, actor)
