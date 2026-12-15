import base64
import binascii
import uuid
from typing import Optional
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Query, Request, Response, status

from app.core import db
from app.core.config import get_settings
from app.core.deps import CurrentUser, get_current_user, require_screen
from app.modules.communication import channels, external, service
from app.modules.communication.schemas import (Assign, ChannelSettingUpdate, ClientMessage, MessageCreate, RequestSend, TestInbound, ThreadCreate,
                                               ThreadUpdate)

router = APIRouter(prefix="/communications", tags=["communication"])
SCREEN = require_screen("communication")


@router.get("/contacts")
def list_contacts(actor: CurrentUser = Depends(get_current_user)):
    """The people this user may start a chat with."""
    with db.tx() as conn:
        return service.list_contacts(conn, actor)


@router.get("/threads")
def list_threads(actor: CurrentUser = Depends(SCREEN)):
    with db.tx() as conn:
        return service.list_threads(conn, actor)


@router.post("/threads", status_code=status.HTTP_201_CREATED)
def create_thread(body: ThreadCreate, actor: CurrentUser = Depends(SCREEN)):
    with db.tx() as conn:
        return service.create_thread(conn, actor, body)


@router.patch("/threads/{thread_id}")
def update_thread(thread_id: UUID, body: ThreadUpdate, actor: CurrentUser = Depends(SCREEN)):
    with db.tx() as conn:
        return service.update_thread(conn, actor, thread_id, body)


@router.get("/threads/{thread_id}/messages")
def get_messages(thread_id: UUID, reason: Optional[str] = Query(default=None, max_length=500), actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.get_messages(conn, actor, thread_id, reason)


@router.post("/threads/{thread_id}/messages", status_code=status.HTTP_201_CREATED)
def send_message(thread_id: UUID, body: MessageCreate, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.send_message(conn, actor, thread_id, body)


@router.post("/threads/{thread_id}/read")
def mark_read(thread_id: UUID, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return service.mark_read(conn, actor, thread_id)


@router.post("/threads/{thread_id}/assign")
def assign(thread_id: UUID, body: Assign, actor: CurrentUser = Depends(SCREEN)):
    with db.tx() as conn:
        return external.assign(conn, actor, thread_id, body.client_id)


@router.get("/client-threads")
def client_threads(view: str = Query(default="mine", pattern="^(mine|all|unassigned)$"), client_id: Optional[UUID] = None, actor: CurrentUser = Depends(SCREEN)):
    with db.tx() as conn:
        return service.list_client_threads(conn, actor, view, client_id)


@router.get("/all-threads")
def all_threads(actor: CurrentUser = Depends(SCREEN)):
    with db.tx() as conn:
        return service.all_threads(conn, actor)


@router.get("/search")
def search(q: str = Query(min_length=2, max_length=200), actor: CurrentUser = Depends(SCREEN)):
    with db.tx() as conn:
        return service.search(conn, actor, q)


@router.post("/send", status_code=status.HTTP_201_CREATED)
def send_to_client(body: ClientMessage, actor: CurrentUser = Depends(SCREEN)):
    """A new WhatsApp or e-mail message to a client (a query, an update, any message)."""
    with db.tx() as conn:
        external.may_send(conn, actor, body.client_id)
        return external.send(conn, actor, actor.tenant_id, body.client_id, body.channel, body.content.strip(), subject=body.subject,
                             purpose=body.purpose, request_id=body.document_request_id)


@router.post("/document-requests/{request_id}/send", status_code=status.HTTP_201_CREATED)
def send_request(request_id: UUID, body: RequestSend, actor: CurrentUser = Depends(get_current_user)):
    with db.tx() as conn:
        return external.send_request(conn, actor, request_id, body.channel)


@router.get("/overview")
def overview(actor: CurrentUser = Depends(SCREEN)):
    with db.tx() as conn:
        return service.overview(conn, actor)


@router.put("/settings/{channel}")
def save_settings(channel: str, body: ChannelSettingUpdate, actor: CurrentUser = Depends(SCREEN)):
    if channel not in external.EXTERNAL:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unknown channel")
    with db.tx() as conn:
        return external.save_settings(conn, actor, channel, body)


@router.post("/test-inbound", status_code=status.HTTP_201_CREATED)
def test_inbound(body: TestInbound, actor: CurrentUser = Depends(SCREEN)):
    """Test channel only (Super Admin): stores a message as if the client had sent it, through the same steps as a real one."""
    if actor.role != "super_admin":
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the Super Admin uses the test channel")
    with db.tx() as conn:
        cfg = external.settings(conn, actor.tenant_id)[body.channel]
        reply = None
        if body.reply_to_message_id:
            r = conn.execute("SELECT external_ref FROM communication_schema.messages WHERE message_id = %s AND tenant_id = %s",
                             (body.reply_to_message_id, actor.tenant_id)).fetchone()
            reply = r and r["external_ref"]
    if cfg["provider"] != "test":
        raise HTTPException(status.HTTP_409_CONFLICT, "This channel is connected to a real provider. Test messages only work in test mode.")
    try:
        files = [channels.InFile(f.file_name, base64.b64decode(f.data_base64, validate=True)) for f in body.files]
    except (binascii.Error, ValueError):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "A file is not valid base64")
    return external.receive(actor.tenant_id, channels.Incoming(body.channel, body.sender.strip(), body.content, f"test-in-{uuid.uuid4().hex[:16]}",
                                                               body.subject, reply, files))


# ---------------------------------------------------------------- WhatsApp webhook (public: Meta calls it)
webhooks = APIRouter(prefix="/webhooks", tags=["webhooks"])


@webhooks.get("/whatsapp")
def whatsapp_verify(mode: str = Query(alias="hub.mode", default=""), token: str = Query(alias="hub.verify_token", default=""),
                    challenge: str = Query(alias="hub.challenge", default="")):
    """Meta's one-time check when the webhook address is saved."""
    want = get_settings().whatsapp_verify_token
    if mode == "subscribe" and want and token == want.get_secret_value():
        return Response(challenge, media_type="text/plain")
    raise HTTPException(status.HTTP_403_FORBIDDEN, "Verification failed")


@webhooks.post("/whatsapp")
async def whatsapp_event(request: Request):
    raw = await request.body()
    if not channels.MetaWhatsApp.signature_ok(raw, request.headers.get("X-Hub-Signature-256")):
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Bad signature")
    meta = channels.provider("meta")
    messages, statuses = meta.parse(await request.json())
    stored = 0
    for m in messages:
        with db.tx() as conn:
            firm = external.firm_for(conn, "whatsapp", m.to_address)
        if firm:
            external.receive(firm, m)
            stored += 1
    with db.tx() as conn:
        for ref, state, err in statuses:
            external.set_delivery(conn, None, ref, state, err)
    return {"stored": stored, "statuses": len(statuses)}
