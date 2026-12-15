"""Communication with clients outside AuditLens: WhatsApp and e-mail (and the client portal chat).

Incoming:  the sender's number or e-mail finds the client. Exactly one client must match, otherwise the conversation stays
           "unassigned" until a Super Admin or CA assigns it. Files are stored like any client upload (Documents › requested),
           and the message is linked to a document request when it answers one of our requests, or when the client has exactly
           one open request. The assigned CA and article get an in-app alert.
Outgoing:  only staff, only to a client they may work for (an article: own clients). Every message keeps its delivery status.
Internal chats are never sent anywhere: only conversations with channel whatsapp/email reach a provider."""
import uuid
from datetime import date
from typing import Any, Dict, List, Optional, Tuple
from uuid import UUID

import psycopg
from fastapi import HTTPException, status

from app.core import db
from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.core.storage import policies, s3
from app.core.storage.keys import incoming_key
from app.modules.alerts import service as alerts
from app.modules.communication import channels
from app.modules.communication.channels import ChannelError, Incoming, phone_key

EXTERNAL = ("whatsapp", "email")
LABEL = {"whatsapp": "WhatsApp", "email": "e-mail", "portal": "AuditLens portal"}


# ---------------------------------------------------------------- settings
def settings(conn, tenant_id: UUID) -> Dict[str, Dict[str, Any]]:
    rows = conn.execute("""SELECT channel, provider, is_enabled, sender_address, auto_reminders, reminder_days, updated_at
                             FROM communication_schema.channel_settings WHERE tenant_id = %s""", (tenant_id,)).fetchall()
    out = {r["channel"]: r for r in rows}
    for ch in EXTERNAL:  # a firm made after M024 gets its rows on first use
        if ch not in out:
            conn.execute("INSERT INTO communication_schema.channel_settings (tenant_id, channel) VALUES (%s,%s) ON CONFLICT DO NOTHING", (tenant_id, ch))
            out[ch] = {"channel": ch, "provider": "test", "is_enabled": False, "sender_address": None, "auto_reminders": True, "reminder_days": 3, "updated_at": None}
    return out


def save_settings(conn, actor: CurrentUser, channel: str, d) -> Dict[str, Any]:
    if actor.role != "super_admin":
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the Super Admin manages the WhatsApp and e-mail connections")
    before = settings(conn, actor.tenant_id)[channel]
    ch = {k: v for k, v in d.model_dump(exclude_unset=True).items()}
    if ch.get("provider") and ch["provider"] not in ("test", "meta" if channel == "whatsapp" else "gmail"):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, f"{LABEL[channel]} can use the test channel or {'meta' if channel == 'whatsapp' else 'gmail'}")
    if ch:
        conn.execute(f"""UPDATE communication_schema.channel_settings SET {', '.join(f'{k} = %s' for k in ch)}, updated_by = %s, updated_at = now()
                          WHERE tenant_id = %s AND channel = %s""", [*ch.values(), actor.id, actor.tenant_id, channel])
        log_activity(conn, actor.tenant_id, actor.id, "channel_setting", actor.tenant_id, "update", {k: before.get(k) for k in ch}, {"channel": channel, **ch})
    return settings(conn, actor.tenant_id)[channel]


# ---------------------------------------------------------------- who is it
def find_client(conn, tenant_id: UUID, channel: str, sender: str) -> Optional[UUID]:
    """The one client whose registered number or e-mail this is (client record, its contacts, or its client logins)."""
    if channel == "whatsapp":
        key = phone_key(sender)
        if len(key) < 10:
            return None
        sql = """SELECT o.organization_id FROM core_schema.organizations o WHERE o.tenant_id = %(t)s AND NOT o.is_deleted AND right(regexp_replace(o.primary_contact_mobile, '\\D', '', 'g'), 10) = %(k)s
                 UNION SELECT c.organization_id FROM core_schema.organization_contacts c JOIN core_schema.organizations o USING (organization_id)
                  WHERE o.tenant_id = %(t)s AND NOT o.is_deleted AND right(regexp_replace(c.phone, '\\D', '', 'g'), 10) = %(k)s
                 UNION SELECT uo.organization_id FROM core_schema.users u JOIN core_schema.user_organizations uo ON uo.user_id = u.user_id AND NOT uo.is_deleted
                  WHERE u.tenant_id = %(t)s AND NOT u.is_deleted AND right(regexp_replace(u.mobile, '\\D', '', 'g'), 10) = %(k)s"""
    else:
        key = sender.strip().lower()
        sql = """SELECT o.organization_id FROM core_schema.organizations o WHERE o.tenant_id = %(t)s AND NOT o.is_deleted AND lower(o.primary_contact_email) = %(k)s
                 UNION SELECT c.organization_id FROM core_schema.organization_contacts c JOIN core_schema.organizations o USING (organization_id)
                  WHERE o.tenant_id = %(t)s AND NOT o.is_deleted AND lower(c.email) = %(k)s
                 UNION SELECT uo.organization_id FROM core_schema.users u JOIN core_schema.user_organizations uo ON uo.user_id = u.user_id AND NOT uo.is_deleted
                  WHERE u.tenant_id = %(t)s AND NOT u.is_deleted AND lower(u.email) = %(k)s"""
    rows = conn.execute(sql, {"t": tenant_id, "k": key}).fetchall()
    return rows[0]["organization_id"] if len(rows) == 1 else None


def client_address(conn, client_id: UUID, channel: str) -> Optional[str]:
    r = conn.execute("SELECT primary_contact_mobile AS m, primary_contact_email AS e FROM core_schema.organizations WHERE organization_id = %s", (client_id,)).fetchone()
    return (r["m"] if channel == "whatsapp" else r["e"]) if r else None


def _team(conn, client_id: Optional[UUID], tenant_id: UUID) -> List[UUID]:
    """Who hears about a client message: the client's CA and article, else the Super Admins."""
    ids: List[UUID] = []
    if client_id:
        o = conn.execute("SELECT relationship_manager_id, assigned_article_id FROM core_schema.organizations WHERE organization_id = %s", (client_id,)).fetchone()
        ids = [x for x in (o["relationship_manager_id"], o["assigned_article_id"]) if x] if o else []
    if not ids:
        ids = [r["user_id"] for r in conn.execute("""SELECT u.user_id FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                                                      WHERE u.tenant_id = %s AND r.role_code = 'super_admin' AND u.is_active AND NOT u.is_deleted""", (tenant_id,)).fetchall()]
    return ids


def conversation_for(conn, tenant_id: UUID, client_id: Optional[UUID], channel: str, address: Optional[str], created_by: Optional[UUID] = None) -> UUID:
    """The client's WhatsApp or e-mail conversation (made once), or the one of an unknown sender."""
    conn.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))", (f"ext:{tenant_id}:{channel}:{client_id or (address or '').lower()}",))
    if client_id:
        r = conn.execute("""SELECT conversation_id FROM communication_schema.conversations WHERE tenant_id = %s AND organization_id = %s AND channel = %s""",
                         (tenant_id, client_id, channel)).fetchone()
        if r:
            return r["conversation_id"]
        o = conn.execute("SELECT relationship_manager_id, COALESCE(trade_name, legal_name) AS name FROM core_schema.organizations WHERE organization_id = %s", (client_id,)).fetchone()
        return conn.execute("""INSERT INTO communication_schema.conversations (tenant_id, organization_id, channel, title, status, assigned_to, created_by)
                               VALUES (%s,%s,%s,%s,'open',%s,%s) RETURNING conversation_id""",
                            (tenant_id, client_id, channel, o["name"], o["relationship_manager_id"], created_by)).fetchone()["conversation_id"]
    r = conn.execute("""SELECT conversation_id FROM communication_schema.conversations
                         WHERE tenant_id = %s AND channel = %s AND status = 'unassigned' AND lower(external_address) = lower(%s)""", (tenant_id, channel, address)).fetchone()
    if r:
        return r["conversation_id"]
    return conn.execute("""INSERT INTO communication_schema.conversations (tenant_id, channel, title, status, external_address)
                           VALUES (%s,%s,%s,'unassigned',%s) RETURNING conversation_id""", (tenant_id, channel, address, address)).fetchone()["conversation_id"]


# ---------------------------------------------------------------- incoming
def firm_for(conn, channel: str, to_address: Optional[str]) -> Optional[UUID]:
    """The firm whose WhatsApp number or mailbox received the message."""
    rows = conn.execute("""SELECT tenant_id, sender_address FROM communication_schema.channel_settings
                            WHERE channel = %s AND is_enabled AND provider <> 'test'""", (channel,)).fetchall()
    if channel == "whatsapp":
        rows = [r for r in rows if phone_key(r["sender_address"]) and phone_key(r["sender_address"]) == phone_key(to_address)]
    else:
        rows = [r for r in rows if (r["sender_address"] or "").lower() == (to_address or "").lower()]
    return rows[0]["tenant_id"] if len(rows) == 1 else None


def _store_file(tenant_id: UUID, client_id: UUID, f: channels.InFile) -> Optional[UUID]:
    """Stores one received file as a client document (module tasks, category requested), through the normal upload check.
    It is uploaded in the name of the client's CA (else a Super Admin), because no login sent it."""
    from app.modules.documents import service as documents
    from app.modules.documents.schemas import UploadStart
    with db.tx() as conn:
        who = conn.execute("""SELECT u.user_id, u.email, u.full_name, r.role_code FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                               WHERE u.tenant_id = %s AND u.is_active AND NOT u.is_deleted
                                 AND (u.user_id = (SELECT relationship_manager_id FROM core_schema.organizations WHERE organization_id = %s) OR r.role_code = 'super_admin')
                               ORDER BY (r.role_code = 'super_admin'), u.user_id LIMIT 1""", (tenant_id, client_id)).fetchone()
        actor = CurrentUser(who["user_id"], tenant_id, who["role_code"], who["email"], who["full_name"])
        try:
            started = documents.start_upload(conn, actor, UploadStart(owner_scope="client", client_id=client_id, module="tasks", category="requested",
                                                                      file_name=f.file_name[:255], file_size_bytes=max(len(f.data), 1)))
        except HTTPException:
            return None  # wrong type or too large: the message still arrives, the file is named in the text
        v = conn.execute("SELECT version_id FROM document_schema.document_versions WHERE document_id = %s AND version_number = 1", (started["document_id"],)).fetchone()
    s3.put_incoming(incoming_key(v["version_id"]), f.data, f.content_type)
    try:
        return documents.complete_upload(actor, started["document_id"])["id"]
    except HTTPException:
        return None


def receive(tenant_id: UUID, m: Incoming) -> Dict[str, Any]:
    """Stores one incoming message (once, even when the provider sends it again) and tells the team."""
    with db.tx() as conn:
        if conn.execute("SELECT 1 FROM communication_schema.messages WHERE tenant_id = %s AND source = %s AND external_ref = %s",
                        (tenant_id, m.channel, m.external_ref)).fetchone():
            return {"duplicate": True}
        client_id = find_client(conn, tenant_id, m.channel, m.sender)
    doc_ids, refused = [], []
    for f in m.files:
        d = _store_file(tenant_id, client_id, f) if client_id else None
        (doc_ids.append(d) if d else refused.append(f.file_name))
    with db.tx() as conn:
        conv = conversation_for(conn, tenant_id, client_id, m.channel, m.sender)
        request_id = None
        if m.reply_to_ref:
            r = conn.execute("""SELECT document_request_id FROM communication_schema.messages WHERE tenant_id = %s AND external_ref = %s""",
                             (tenant_id, m.reply_to_ref)).fetchone()
            request_id = r and r["document_request_id"]
        if request_id is None and client_id:
            open_ = conn.execute("""SELECT request_id FROM document_schema.document_requests WHERE organization_id = %s AND status <> 'complete'
                                     AND NOT is_deleted AND is_active""", (client_id,)).fetchall()
            request_id = open_[0]["request_id"] if len(open_) == 1 else None
        text = m.text or ("" if doc_ids else "(no text)")
        if refused:
            text += ("\n" if text else "") + "Not stored (unknown or unsafe file type, or too large): " + ", ".join(refused)
        msg = conn.execute(
            """INSERT INTO communication_schema.messages (conversation_id, tenant_id, sender_id, content, message_type, source, direction, purpose,
                      delivery_status, delivery_updated_at, document_request_id, external_address, external_ref, subject, is_read)
               VALUES (%s,%s,NULL,%s,%s,%s,'in','message','received',now(),%s,%s,%s,%s,false)
               ON CONFLICT (tenant_id, source, external_ref) WHERE external_ref IS NOT NULL DO NOTHING RETURNING message_id""",
            (conv, tenant_id, text, "document" if doc_ids else "text", m.channel, request_id, m.sender, m.external_ref, m.subject)).fetchone()
        if msg is None:
            return {"duplicate": True}
        for d in doc_ids:
            name = conn.execute("SELECT original_file_name FROM document_schema.documents WHERE document_id = %s", (d,)).fetchone()["original_file_name"]
            conn.execute("INSERT INTO communication_schema.message_attachments (message_id, tenant_id, document_id, file_name) VALUES (%s,%s,%s,%s)",
                         (msg["message_id"], tenant_id, d, name))
        name = conn.execute("SELECT COALESCE(trade_name, legal_name) AS n FROM core_schema.organizations WHERE organization_id = %s", (client_id,)).fetchone()["n"] if client_id else m.sender
        files = f" with {len(doc_ids)} file(s)" if doc_ids else ""
        for uid in _team(conn, client_id, tenant_id):
            alerts.create_alert(conn, tenant_id, uid, f"New {LABEL[m.channel]} message from {name}" if client_id else f"Unassigned {LABEL[m.channel]} message",
                                (m.text or "")[:200] + files, "info" if client_id else "warning", "conversation", conv)
        return {"message_id": msg["message_id"], "conversation_id": conv, "client_id": client_id, "document_request_id": request_id, "documents": doc_ids}


def set_delivery(conn, tenant_id: Optional[UUID], external_ref: str, state: str, error: Optional[str] = None) -> int:
    """A delivery report from the provider. A status never goes backwards (read stays read)."""
    order = "CASE delivery_status WHEN 'queued' THEN 0 WHEN 'sent' THEN 1 WHEN 'delivered' THEN 2 WHEN 'read' THEN 3 ELSE 4 END"
    new = {"queued": 0, "sent": 1, "delivered": 2, "read": 3, "failed": 4}[state]
    return conn.execute(f"""UPDATE communication_schema.messages SET delivery_status = %s, delivery_error = %s, delivery_updated_at = now()
                             WHERE external_ref = %s AND direction = 'out' AND (%s::uuid IS NULL OR tenant_id = %s) AND {order} < %s""",
                        (state, error, external_ref, tenant_id, tenant_id, new)).rowcount


# ---------------------------------------------------------------- outgoing
def may_send(conn, actor: CurrentUser, client_id: UUID) -> None:
    if actor.role not in ("super_admin", "admin", "article"):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the firm's team sends WhatsApp and e-mail messages")
    o = conn.execute("SELECT assigned_article_id FROM core_schema.organizations WHERE organization_id = %s AND tenant_id = %s AND NOT is_deleted",
                     (client_id, actor.tenant_id)).fetchone()
    if o is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Client not found")
    if actor.role == "article" and o["assigned_article_id"] != actor.id:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "An article sends messages only to their own clients")


def send(conn, actor: Optional[CurrentUser], tenant_id: UUID, client_id: UUID, channel: str, text: str, *, subject: Optional[str] = None,
         purpose: str = "message", request_id: Optional[UUID] = None, to: Optional[str] = None) -> Dict[str, Any]:
    """Sends one message to a client and records it with its delivery status. actor None = an automatic message."""
    if channel not in EXTERNAL:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Choose WhatsApp or e-mail")
    cfg = settings(conn, tenant_id)[channel]
    if not cfg["is_enabled"]:
        raise HTTPException(status.HTTP_409_CONFLICT, f"{LABEL[channel].capitalize()} is switched off. The Super Admin can switch it on in Communication › Admin.")
    to = (to or client_address(conn, client_id, channel) or "").strip()
    if not to:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, f"This client has no {'mobile number' if channel == 'whatsapp' else 'e-mail address'}")
    conv = conversation_for(conn, tenant_id, client_id, channel, None, actor.id if actor else None)
    if actor and not conn.execute("SELECT 1 FROM communication_schema.conversation_participants WHERE conversation_id = %s AND user_id = %s", (conv, actor.id)).fetchone():
        conn.execute("""INSERT INTO communication_schema.conversation_participants (conversation_id, user_id, role, tenant_id)
                        VALUES (%s,%s,%s,%s) ON CONFLICT DO NOTHING""",
                     (conv, actor.id, "owner" if not conn.execute("SELECT 1 FROM communication_schema.conversation_participants WHERE conversation_id = %s", (conv,)).fetchone() else "member", tenant_id))
    try:
        res = channels.provider(cfg["provider"]).send(channel, to, text, subject)
    except ChannelError as e:
        res = channels.Sent(f"error-{uuid.uuid4().hex[:16]}", "failed", str(e))
    m = conn.execute(
        """INSERT INTO communication_schema.messages (conversation_id, tenant_id, sender_id, content, message_type, source, direction, purpose,
                  delivery_status, delivery_error, delivery_updated_at, document_request_id, external_address, external_ref, subject, is_read)
           VALUES (%s,%s,%s,%s,%s,%s,'out',%s,%s,%s,now(),%s,%s,%s,%s,true)
           ON CONFLICT (tenant_id, source, external_ref) WHERE external_ref IS NOT NULL DO UPDATE SET delivery_updated_at = now()
           RETURNING message_id""",
        (conv, tenant_id, actor.id if actor else None, text, "text" if actor and purpose == "message" else "system", channel, purpose,
         res.status, res.error, request_id, to, res.external_ref, subject)).fetchone()
    return {"message_id": m["message_id"], "conversation_id": conv, "delivery_status": res.status, "delivery_error": res.error, "to": to}


def request_text(conn, request_id: UUID) -> Tuple[Dict[str, Any], str, str]:
    r = conn.execute("""SELECT r.request_id, r.tenant_id, r.organization_id, r.title, r.due_date, r.status, COALESCE(o.trade_name, o.legal_name) AS client
                          FROM document_schema.document_requests r JOIN core_schema.organizations o USING (organization_id)
                         WHERE r.request_id = %s AND NOT r.is_deleted""", (request_id,)).fetchone()
    if r is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Document request not found")
    items = conn.execute("""SELECT document_name, is_received FROM document_schema.document_request_items WHERE request_id = %s ORDER BY created_at, item_id""",
                         (request_id,)).fetchall()
    pending = [i["document_name"] for i in items if not i["is_received"]]
    due = f" Due {r['due_date']:%d %b %Y}." if r["due_date"] else ""
    return r, ", ".join(pending) or "nothing", due


def send_request(conn, actor: CurrentUser, request_id: UUID, channel: str) -> Dict[str, Any]:
    r, pending, due = request_text(conn, request_id)
    if r["tenant_id"] != actor.tenant_id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Document request not found")
    may_send(conn, actor, r["organization_id"])
    text = (f"Dear {r['client']}, documents requested: {r['title']}. Please send: {pending}.{due} "
            "You can reply to this message with the files.")
    out = send(conn, actor, actor.tenant_id, r["organization_id"], channel, text, subject=f"Documents requested: {r['title']}",
               purpose="document_request", request_id=request_id)
    log_activity(conn, actor.tenant_id, actor.id, "document_request", request_id, "update", None, {"sent_by": channel, "delivery": out["delivery_status"]})
    return out


def run_reminders(today: Optional[date] = None) -> List[Dict[str, Any]]:
    """Automatic messages for open document requests: a reminder `reminder_days` before the due date, an overdue alert the day
    after it and then every 7 days. One per request, kind and day (reminder_log). Run once a day (scripts/send_reminders.py)."""
    from app.core import financial_years
    today = today or financial_years.today()
    sent: List[Dict[str, Any]] = []
    with db.tx() as conn:
        due = conn.execute(
            """SELECT r.request_id, r.tenant_id, r.organization_id, r.due_date,
                      CASE WHEN r.due_date < %(d)s THEN 'overdue' ELSE 'reminder' END AS kind,
                      (SELECT m.source FROM communication_schema.messages m WHERE m.document_request_id = r.request_id AND m.direction = 'out'
                        AND m.source IN ('whatsapp','email') ORDER BY m.sent_at DESC LIMIT 1) AS used
                 FROM document_schema.document_requests r
                WHERE NOT r.is_deleted AND r.is_active AND r.status <> 'complete' AND r.due_date IS NOT NULL
                  AND EXISTS (SELECT 1 FROM communication_schema.channel_settings s WHERE s.tenant_id = r.tenant_id AND s.is_enabled AND s.auto_reminders
                               AND (r.due_date - %(d)s = s.reminder_days OR (r.due_date < %(d)s AND (%(d)s - r.due_date - 1) %% 7 = 0)))""",
            {"d": today}).fetchall()
    for r in due:
        with db.tx() as conn:
            if not conn.execute("""INSERT INTO communication_schema.reminder_log (request_id, kind, sent_on) VALUES (%s,%s,%s)
                                    ON CONFLICT DO NOTHING RETURNING request_id""", (r["request_id"], r["kind"], today)).fetchone():
                continue  # already sent today
            cfg = settings(conn, r["tenant_id"])
            order = [r["used"]] if r["used"] else []
            order += [c for c in EXTERNAL if c not in order]
            channel = next((c for c in order if cfg[c]["is_enabled"] and cfg[c]["auto_reminders"] and client_address(conn, r["organization_id"], c)), None)
            if channel is None:
                continue
            req, pending, due_txt = request_text(conn, r["request_id"])
            if r["kind"] == "overdue":
                text = f"Overdue: {req['title']} was due on {r['due_date']:%d %b %Y}. Still pending: {pending}. Please send them as soon as possible."
            else:
                text = f"Reminder: {req['title']}.{due_txt} Still pending: {pending}."
            out = send(conn, None, r["tenant_id"], r["organization_id"], channel, text, subject=text.split(":")[0] + ": " + req["title"],
                       purpose=r["kind"], request_id=r["request_id"])
            conn.execute("UPDATE communication_schema.reminder_log SET message_id = %s WHERE request_id = %s AND kind = %s AND sent_on = %s",
                         (out["message_id"], r["request_id"], r["kind"], today))
            sent.append({"request_id": r["request_id"], "kind": r["kind"], "channel": channel, "status": out["delivery_status"]})
    return sent


# ---------------------------------------------------------------- unassigned
def assign(conn, actor: CurrentUser, conv_id: UUID, client_id: UUID) -> Dict[str, Any]:
    """Moves an unknown sender's conversation to a client. When that client already has a conversation on this channel, the
    messages join it. The sender's address is not saved on the client: the CA adds it to the client's contacts if it is theirs."""
    if actor.role not in ("super_admin", "admin"):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only a Super Admin or CA assigns messages to a client")
    c = conn.execute("""SELECT conversation_id, channel, external_address FROM communication_schema.conversations
                         WHERE conversation_id = %s AND tenant_id = %s AND status = 'unassigned' FOR UPDATE""", (conv_id, actor.tenant_id)).fetchone()
    if c is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Unassigned conversation not found")
    if conn.execute("SELECT 1 FROM core_schema.organizations WHERE organization_id = %s AND tenant_id = %s AND NOT is_deleted", (client_id, actor.tenant_id)).fetchone() is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Client not found")
    target = conn.execute("SELECT conversation_id FROM communication_schema.conversations WHERE tenant_id = %s AND organization_id = %s AND channel = %s",
                          (actor.tenant_id, client_id, c["channel"])).fetchone()
    if target:
        conn.execute("UPDATE communication_schema.messages SET conversation_id = %s WHERE conversation_id = %s", (target["conversation_id"], conv_id))
        conn.execute("DELETE FROM communication_schema.access_log WHERE conversation_id = %s", (conv_id,))
        conn.execute("DELETE FROM communication_schema.conversation_participants WHERE conversation_id = %s", (conv_id,))
        conn.execute("DELETE FROM communication_schema.conversations WHERE conversation_id = %s", (conv_id,))
        result = target["conversation_id"]
    else:
        o = conn.execute("SELECT relationship_manager_id, COALESCE(trade_name, legal_name) AS name FROM core_schema.organizations WHERE organization_id = %s", (client_id,)).fetchone()
        conn.execute("""UPDATE communication_schema.conversations SET organization_id = %s, status = 'open', title = %s, assigned_to = %s
                         WHERE conversation_id = %s""", (client_id, o["name"], o["relationship_manager_id"], conv_id))
        result = conv_id
    log_activity(conn, actor.tenant_id, actor.id, "conversation", result, "update", None, {"assigned_to_client": str(client_id), "from": c["external_address"]})
    return {"conversation_id": result, "client_id": client_id}
