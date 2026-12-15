"""Conversations. Two worlds that never mix:

internal  staff with staff only: one-to-one or a group (optionally about an engagement). Never sent outside AuditLens.
external  with a client: 'portal' (a client login chatting in AuditLens, one-to-one with a staff member),
          'whatsapp' and 'email' (one conversation per client and channel, or per unknown sender while unassigned).

Who may open what:
- a participant always (a client only ever takes part in portal chats);
- staff may open every WhatsApp/e-mail conversation of their firm (like every client record);
- the Super Admin may open any conversation of the firm; when not a participant, every opening is written to the access log,
  and a conversation marked sensitive needs a reason."""
from typing import Any, Dict, List, Optional
from uuid import UUID

import psycopg
from fastapi import HTTPException, status

from app.core.audit import log_activity
from app.core.deps import CurrentUser
from app.modules.alerts import service as alerts
from app.modules.communication import external
from app.modules.documents import service as documents

STAFF = ("super_admin", "admin", "article")


def _participant_ids(conn, conv_id) -> List[UUID]:
    return [r["user_id"] for r in conn.execute(
        "SELECT user_id FROM communication_schema.conversation_participants WHERE conversation_id=%s ORDER BY joined_at, user_id", (conv_id,)).fetchall()]


def _conversation(conn, actor: CurrentUser, thread_id: UUID, reason: Optional[str] = None, opening: bool = False) -> Dict[str, Any]:
    """The conversation, if this person may open it. Raises 404 otherwise (nothing is said about chats one may not see)."""
    c = conn.execute("""SELECT c.conversation_id, c.channel, c.is_group, c.is_sensitive, c.status, c.organization_id,
                               EXISTS (SELECT 1 FROM communication_schema.conversation_participants p WHERE p.conversation_id = c.conversation_id AND p.user_id = %s) AS member
                          FROM communication_schema.conversations c WHERE c.conversation_id = %s AND c.tenant_id = %s""",
                     (actor.id, thread_id, actor.tenant_id)).fetchone()
    if c is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Conversation not found")
    if c["member"]:
        return c
    if actor.role in ("admin", "article") and c["channel"] in external.EXTERNAL:
        return c
    if actor.role == "super_admin":
        if opening:
            if c["is_sensitive"] and not (reason or "").strip():
                raise HTTPException(status.HTTP_428_PRECONDITION_REQUIRED, "This conversation is marked sensitive. Give a reason to open it; it is logged.")
            # one row per reading: the screen reloads every few seconds, so the same reading (same reason) within 30 minutes is not logged again
            conn.execute("""INSERT INTO communication_schema.access_log (tenant_id, user_id, conversation_id, reason)
                            SELECT %(t)s, %(u)s, %(c)s, %(r)s WHERE NOT EXISTS (
                              SELECT 1 FROM communication_schema.access_log WHERE user_id = %(u)s AND conversation_id = %(c)s
                                 AND reason IS NOT DISTINCT FROM %(r)s AND opened_at > now() - interval '30 minutes')""",
                         {"t": actor.tenant_id, "u": actor.id, "c": thread_id, "r": (reason or "").strip() or None})
        return c
    raise HTTPException(status.HTTP_404_NOT_FOUND, "Conversation not found")


_CLIENT_OF = """LEFT JOIN LATERAL (SELECT o.organization_id, COALESCE(o.trade_name, o.legal_name) AS name FROM core_schema.user_organizations uo
                     JOIN core_schema.organizations o ON o.organization_id = uo.organization_id AND NOT o.is_deleted
                    WHERE ro.role_code = 'client' AND uo.user_id = u.user_id AND NOT uo.is_deleted ORDER BY uo.is_primary DESC, uo.organization_id LIMIT 1) cl ON true"""


def list_contacts(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    """Staff: the other staff (internal chats) and the client logins (portal chats). A client: their own CA (any CA while none is
    assigned), their own article and the Super Admins, never other clients."""
    sql = f"""SELECT u.user_id AS id, u.employee_code AS code, u.full_name, ro.role_code AS role, cl.organization_id AS client_id, cl.name AS client_name
                FROM core_schema.users u JOIN core_schema.roles ro ON ro.role_id = u.role_id {_CLIENT_OF}
               WHERE u.tenant_id = %(tid)s AND u.user_id <> %(me)s AND u.is_active AND NOT u.is_deleted AND ro.role_code <> 'platform_owner'"""
    if actor.role == "client":
        sql += """ AND (ro.role_code = 'super_admin' OR EXISTS (
                     SELECT 1 FROM core_schema.organizations o JOIN core_schema.user_organizations uo ON uo.organization_id = o.organization_id
                      WHERE uo.user_id = %(me)s AND NOT uo.is_deleted AND NOT o.is_deleted
                        AND (u.user_id IN (o.relationship_manager_id, o.assigned_article_id)
                             OR (o.relationship_manager_id IS NULL AND ro.role_code = 'admin'))))"""
    rows = conn.execute(sql + " ORDER BY u.full_name", {"tid": actor.tenant_id, "me": actor.id}).fetchall()
    return [{k: v for k, v in r.items() if v is not None} for r in rows]


_THREAD_SQL = """
SELECT c.conversation_id AS id, c.tenant_id AS firm_id, c.channel, c.is_group, c.is_sensitive, c.status, c.created_at,
       c.external_address, c.audit_engagement_id AS engagement_id, ae.audit_name AS engagement_name,
       c.assigned_to AS assigned_to_id, au.full_name AS assigned_to,
       COALESCE(c.title, ou.full_name, c.external_address) AS title,
       ou.user_id AS other_user_id, ou.full_name AS other_user_name, ou.role_code AS other_user_role,
       COALESCE(c.organization_id, ou.client_id) AS client_id, COALESCE(co.name, ou.client_name) AS client_name,
       EXISTS (SELECT 1 FROM communication_schema.conversation_participants p WHERE p.conversation_id = c.conversation_id AND p.user_id = %(me)s) AS is_member,
       (SELECT count(*) FROM communication_schema.messages m WHERE m.conversation_id = c.conversation_id
           AND m.sender_id IS DISTINCT FROM %(me)s AND NOT m.is_read AND (c.channel NOT IN ('whatsapp', 'email') OR m.direction = 'in')) AS unread_count,
       (SELECT count(*) FROM communication_schema.messages m WHERE m.conversation_id = c.conversation_id AND m.delivery_status = 'failed') AS failed_count,
       lm.content AS last_message, lm.sent_at AS last_message_at
  FROM communication_schema.conversations c
  LEFT JOIN LATERAL (SELECT u.user_id, u.full_name, ro.role_code, cl.organization_id AS client_id, cl.name AS client_name
                       FROM communication_schema.conversation_participants p JOIN core_schema.users u ON u.user_id = p.user_id
                       JOIN core_schema.roles ro ON ro.role_id = u.role_id
                       LEFT JOIN LATERAL (SELECT o.organization_id, COALESCE(o.trade_name, o.legal_name) AS name FROM core_schema.user_organizations uo
                                            JOIN core_schema.organizations o ON o.organization_id = uo.organization_id AND NOT o.is_deleted
                                           WHERE ro.role_code = 'client' AND uo.user_id = u.user_id AND NOT uo.is_deleted
                                           ORDER BY uo.is_primary DESC, uo.organization_id LIMIT 1) cl ON true
                      WHERE p.conversation_id = c.conversation_id AND p.user_id <> %(me)s AND NOT c.is_group AND c.channel IN ('internal', 'portal')
                      ORDER BY (ro.role_code = 'client') DESC, p.joined_at LIMIT 1) ou ON true
  LEFT JOIN LATERAL (SELECT COALESCE(o.trade_name, o.legal_name) AS name FROM core_schema.organizations o WHERE o.organization_id = c.organization_id) co ON true
  LEFT JOIN core_schema.users au ON au.user_id = c.assigned_to
  LEFT JOIN audit_schema.audit_engagements ae ON ae.audit_engagement_id = c.audit_engagement_id
  LEFT JOIN LATERAL (SELECT COALESCE(NULLIF(m.content, ''), (SELECT a.file_name FROM communication_schema.message_attachments a
                                                               WHERE a.message_id = m.message_id LIMIT 1)) AS content, m.sent_at
                       FROM communication_schema.messages m WHERE m.conversation_id = c.conversation_id
                      ORDER BY m.sent_at DESC LIMIT 1) lm ON true
 WHERE c.tenant_id = %(tid)s"""


def _threads(conn, actor, extra="", params=None):
    p = {"me": actor.id, "tid": actor.tenant_id}; p.update(params or {})
    rows = conn.execute(_THREAD_SQL + extra + " ORDER BY COALESCE(lm.sent_at, c.created_at) DESC", p).fetchall()
    for r in rows:
        if not r["is_member"] and r["channel"] not in external.EXTERNAL:
            r["unread_count"] = 0  # someone only looking in (the Super Admin) has nothing unread in another person's chat
        r["participants"] = _participant_ids(conn, r["id"])
        r["kind"] = "internal" if r["channel"] == "internal" else "external"
        for k in [k for k, v in r.items() if v is None]:
            r.pop(k)
    return rows


def _one(conn, actor, conv_id):
    return _threads(conn, actor, " AND c.conversation_id = %(cid)s", {"cid": conv_id})[0]


def list_threads(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    """The chats this person takes part in (internal and portal)."""
    return _threads(conn, actor, """ AND EXISTS (SELECT 1 FROM communication_schema.conversation_participants p
                                                  WHERE p.conversation_id = c.conversation_id AND p.user_id = %(me)s)""")


def list_client_threads(conn: psycopg.Connection, actor: CurrentUser, view: str = "mine", client_id: Optional[UUID] = None) -> List[Dict[str, Any]]:
    """Client communication of the firm (portal, WhatsApp, e-mail), for staff. view: mine | all | unassigned."""
    if actor.role not in STAFF:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the firm's team sees client communication")
    extra = " AND c.channel IN ('whatsapp', 'email', 'portal')"
    if actor.role != "super_admin":  # portal chats of others are private one-to-one chats
        extra += """ AND (c.channel <> 'portal' OR EXISTS (SELECT 1 FROM communication_schema.conversation_participants p
                                                            WHERE p.conversation_id = c.conversation_id AND p.user_id = %(me)s))"""
    if view == "unassigned":
        extra += " AND c.status = 'unassigned'"
    elif view == "mine":
        extra += """ AND (c.assigned_to = %(me)s OR EXISTS (SELECT 1 FROM core_schema.organizations o WHERE o.organization_id = c.organization_id
                                                             AND %(me)s IN (o.relationship_manager_id, o.assigned_article_id))
                         OR EXISTS (SELECT 1 FROM communication_schema.conversation_participants p WHERE p.conversation_id = c.conversation_id AND p.user_id = %(me)s))"""
    if client_id:
        extra += " AND c.organization_id = %(client)s"
    return _threads(conn, actor, extra, {"client": client_id})


def all_threads(conn: psycopg.Connection, actor: CurrentUser) -> List[Dict[str, Any]]:
    """Super Admin oversight: every conversation of the firm, without the messages (opening one is logged)."""
    if actor.role != "super_admin":
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the Super Admin sees every conversation")
    return _threads(conn, actor)


def _check_staff(conn, actor: CurrentUser, ids: List[UUID]) -> None:
    ok = conn.execute("""SELECT count(*) AS n FROM core_schema.users u JOIN core_schema.roles r USING (role_id)
                          WHERE u.user_id = ANY(%s) AND u.tenant_id = %s AND u.is_active AND NOT u.is_deleted AND r.role_code IN ('super_admin','admin','article')""",
                      (list(ids), actor.tenant_id)).fetchone()["n"]
    if ok != len(set(ids)):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Internal chats are for the firm's team only. Clients are reached through their portal, WhatsApp or e-mail.")


def create_thread(conn: psycopg.Connection, actor: CurrentUser, d) -> Dict[str, Any]:
    others = list(dict.fromkeys(u for u in d.participant_ids if u != actor.id))
    if d.is_group or len(others) > 1:
        return create_group(conn, actor, d, others)
    if len(others) != 1:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Choose the person to chat with")
    other = others[0]
    if other not in {c["id"] for c in list_contacts(conn, actor)}:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "You cannot start a chat with this person")
    roles = {r["user_id"]: r["role_code"] for r in conn.execute(
        "SELECT u.user_id, r.role_code FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.user_id = ANY(%s)", ([actor.id, other],)).fetchall()}
    client_user = next((u for u, r in roles.items() if r == "client"), None)
    channel = "portal" if client_user else "internal"
    conn.execute("SELECT pg_advisory_xact_lock(hashtextextended(%s, 0))", ("chat:" + ":".join(sorted((str(actor.id), str(other)))),))
    existing = conn.execute(
        """SELECT c.conversation_id FROM communication_schema.conversations c
             JOIN communication_schema.conversation_participants a ON a.conversation_id = c.conversation_id AND a.user_id = %s
             JOIN communication_schema.conversation_participants b ON b.conversation_id = c.conversation_id AND b.user_id = %s
            WHERE c.tenant_id = %s AND c.channel = %s AND NOT c.is_group LIMIT 1""", (actor.id, other, actor.tenant_id, channel)).fetchone()
    if existing:
        return _one(conn, actor, existing["conversation_id"])
    org = assigned = None
    if client_user:
        r = conn.execute("""SELECT o.organization_id FROM core_schema.user_organizations uo
                              JOIN core_schema.organizations o USING (organization_id) WHERE uo.user_id = %s AND NOT uo.is_deleted
                             ORDER BY uo.is_primary DESC, uo.organization_id LIMIT 1""", (client_user,)).fetchone()
        org = r["organization_id"] if r else None
        assigned = actor.id if actor.id != client_user else other
    c = conn.execute("""INSERT INTO communication_schema.conversations (tenant_id, channel, title, organization_id, assigned_to, created_by)
                        VALUES (%s,%s,%s,%s,%s,%s) RETURNING conversation_id""", (actor.tenant_id, channel, d.title, org, assigned, actor.id)).fetchone()
    for uid, role in ((actor.id, "owner"), (other, "member")):
        conn.execute("INSERT INTO communication_schema.conversation_participants (conversation_id, user_id, role, tenant_id) VALUES (%s,%s,%s,%s)",
                     (c["conversation_id"], uid, role, actor.tenant_id))
    return _one(conn, actor, c["conversation_id"])


def create_group(conn, actor: CurrentUser, d, others: List[UUID]) -> Dict[str, Any]:
    if actor.role not in STAFF:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Group chats are for the firm's team only")
    if not (d.title or "").strip():
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "A group needs a name")
    if not others:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Add at least one other person")
    _check_staff(conn, actor, others)
    org = d.client_id
    if d.engagement_id:
        e = conn.execute("SELECT organization_id FROM audit_schema.audit_engagements WHERE audit_engagement_id = %s AND tenant_id = %s",
                         (d.engagement_id, actor.tenant_id)).fetchone()
        if e is None:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "Engagement not found")
        org = e["organization_id"]
    elif org and conn.execute("SELECT 1 FROM core_schema.organizations WHERE organization_id = %s AND tenant_id = %s", (org, actor.tenant_id)).fetchone() is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Client not found")
    c = conn.execute("""INSERT INTO communication_schema.conversations (tenant_id, channel, title, is_group, is_sensitive, organization_id, audit_engagement_id, created_by)
                        VALUES (%s,'internal',%s,true,%s,%s,%s,%s) RETURNING conversation_id""",
                     (actor.tenant_id, d.title.strip(), d.is_sensitive, org, d.engagement_id, actor.id)).fetchone()
    for uid in [actor.id, *others]:
        conn.execute("INSERT INTO communication_schema.conversation_participants (conversation_id, user_id, role, tenant_id) VALUES (%s,%s,%s,%s)",
                     (c["conversation_id"], uid, "owner" if uid == actor.id else "member", actor.tenant_id))
    log_activity(conn, actor.tenant_id, actor.id, "conversation", c["conversation_id"], "create", None, {"group": d.title, "people": len(others) + 1})
    return _one(conn, actor, c["conversation_id"])


def update_thread(conn, actor: CurrentUser, thread_id: UUID, d) -> Dict[str, Any]:
    """Internal chat: rename a group, add people, mark sensitive (its maker or a Super Admin). Client conversation: assign to a
    team member, open or close it (a Super Admin or CA)."""
    c = _conversation(conn, actor, thread_id)
    ch = d.model_dump(exclude_unset=True)
    if c["channel"] == "internal":
        owner = conn.execute("SELECT 1 FROM communication_schema.conversation_participants WHERE conversation_id = %s AND user_id = %s AND role = 'owner'",
                             (thread_id, actor.id)).fetchone()
        if not (owner or actor.role == "super_admin"):
            raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the person who made this chat or the Super Admin changes it")
        if ch.get("add_ids"):
            if not c["is_group"]:
                raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "People are added to a group, not to a one-to-one chat")
            _check_staff(conn, actor, ch["add_ids"])
            for uid in ch["add_ids"]:
                conn.execute("""INSERT INTO communication_schema.conversation_participants (conversation_id, user_id, role, tenant_id)
                                VALUES (%s,%s,'member',%s) ON CONFLICT DO NOTHING""", (thread_id, uid, actor.tenant_id))
        if ch.get("title") and c["is_group"]:
            conn.execute("UPDATE communication_schema.conversations SET title = %s WHERE conversation_id = %s", (ch["title"].strip(), thread_id))
        if ch.get("is_sensitive") is not None:
            conn.execute("UPDATE communication_schema.conversations SET is_sensitive = %s WHERE conversation_id = %s", (ch["is_sensitive"], thread_id))
    else:
        if actor.role not in ("super_admin", "admin"):
            raise HTTPException(status.HTTP_403_FORBIDDEN, "Only a Super Admin or CA assigns client conversations")
        if ch.get("assigned_to_id"):
            _check_staff(conn, actor, [ch["assigned_to_id"]])
            conn.execute("UPDATE communication_schema.conversations SET assigned_to = %s WHERE conversation_id = %s", (ch["assigned_to_id"], thread_id))
        if ch.get("status") in ("open", "closed") and c["status"] != "unassigned":
            conn.execute("UPDATE communication_schema.conversations SET status = %s WHERE conversation_id = %s", (ch["status"], thread_id))
    log_activity(conn, actor.tenant_id, actor.id, "conversation", thread_id, "update", None,
                 {k: (v if isinstance(v, (bool, str)) or v is None else str(v)) for k, v in ch.items()})
    return _one(conn, actor, thread_id)


_MSG_SQL = """SELECT m.message_id AS id, m.conversation_id AS thread_id, m.sender_id, su.full_name AS sender_name, m.content, m.is_read, m.read_at, m.subject,
                     m.sent_at AS created_at, m.source AS channel, m.direction, m.purpose, m.delivery_status, m.delivery_error, m.delivery_updated_at,
                     m.document_request_id, dr.title AS document_request, m.external_address
                FROM communication_schema.messages m
                LEFT JOIN core_schema.users su ON su.user_id = m.sender_id
                LEFT JOIN document_schema.document_requests dr ON dr.request_id = m.document_request_id
               WHERE m.conversation_id = %s AND m.tenant_id = %s"""


def _attach(conn, msgs: List[Dict[str, Any]]) -> List[Dict[str, Any]]:
    if not msgs:
        return msgs
    atts = conn.execute(
        """SELECT a.message_id, a.attachment_id AS id, a.document_id, COALESCE(d.original_file_name, a.file_name) AS file_name,
                  d.mime_type, d.file_size_bytes
             FROM communication_schema.message_attachments a LEFT JOIN document_schema.documents d ON d.document_id = a.document_id
            WHERE a.message_id = ANY(%s)""", ([m["id"] for m in msgs],)).fetchall()
    by: Dict[Any, list] = {}
    for a in atts:
        by.setdefault(a.pop("message_id"), []).append(a)
    for m in msgs:
        m["attachments"] = by.get(m["id"], [])
        if m["attachments"]:
            m["file_name"] = m["attachments"][0]["file_name"]
        for k in [k for k, v in m.items() if v is None and k != "content"]:
            m.pop(k)
    return msgs


def get_messages(conn: psycopg.Connection, actor: CurrentUser, thread_id: UUID, reason: Optional[str] = None) -> List[Dict[str, Any]]:
    _conversation(conn, actor, thread_id, reason, opening=True)
    return _attach(conn, conn.execute(_MSG_SQL + " ORDER BY m.sent_at, m.message_id", (thread_id, actor.tenant_id)).fetchall())


def _check_recipient(conn, actor: CurrentUser, thread_id: UUID, docs: List[Dict[str, Any]]) -> None:
    """One client's file must never be sent to another client."""
    clients = list({d["client_id"] for d in docs if d["client_id"]})
    if clients and conn.execute(
            """SELECT 1 FROM communication_schema.conversation_participants p JOIN core_schema.users u ON u.user_id = p.user_id
                 JOIN core_schema.roles ro ON ro.role_id = u.role_id AND ro.role_code = 'client'
                WHERE p.conversation_id = %s AND p.user_id <> %s
                  AND (SELECT count(DISTINCT uo.organization_id) FROM core_schema.user_organizations uo
                        WHERE uo.user_id = p.user_id AND NOT uo.is_deleted AND uo.organization_id = ANY(%s)) < %s""",
            (thread_id, actor.id, clients, len(clients))).fetchone():
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "This file belongs to another client and cannot be sent to this person")


def send_message(conn: psycopg.Connection, actor: CurrentUser, thread_id: UUID, d) -> Dict[str, Any]:
    c = _conversation(conn, actor, thread_id)
    if not d.content.strip() and not d.attachments:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Message must have text or an attachment")
    if c["channel"] in external.EXTERNAL:  # a WhatsApp or e-mail reply goes out through the provider
        if c["status"] == "unassigned":
            raise HTTPException(status.HTTP_409_CONFLICT, "Assign this conversation to a client first")
        if d.attachments:
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Files are not sent by WhatsApp or e-mail from here. Share them in the client portal.")
        external.may_send(conn, actor, c["organization_id"])
        out = external.send(conn, actor, actor.tenant_id, c["organization_id"], c["channel"], d.content.strip(), subject=d.subject,
                            purpose=d.purpose or "message", request_id=d.document_request_id)
        row = conn.execute(_MSG_SQL + " AND m.message_id = %s", (thread_id, actor.tenant_id, out["message_id"])).fetchone()
        return _attach(conn, [row])[0]
    if not c["member"]:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "You can read this conversation but you are not in it")
    doc_ids = list(dict.fromkeys(a.document_id for a in d.attachments))
    docs = documents.attachable(conn, actor, doc_ids)  # only files the sender may see
    if len(docs) != len(doc_ids):
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "One or more attachments do not exist or are not ready")
    _check_recipient(conn, actor, thread_id, docs)
    portal = c["channel"] == "portal"
    direction = ("in" if actor.role == "client" else "out") if portal else "internal"
    m = conn.execute(
        """INSERT INTO communication_schema.messages (conversation_id, tenant_id, sender_id, content, message_type, source, subject, is_read,
                                                      direction, purpose, delivery_status, delivery_updated_at, document_request_id)
           VALUES (%s,%s,%s,%s,%s,%s,%s,false,%s,%s,%s,CASE WHEN %s THEN now() END,%s) RETURNING message_id""",
        (thread_id, actor.tenant_id, actor.id, d.content, "document" if docs else "text", c["channel"], d.subject, direction,
         (d.purpose or "message") if portal else None, ("received" if direction == "in" else "delivered") if portal else None,
         portal, d.document_request_id if portal else None)).fetchone()
    for doc in docs:
        conn.execute("INSERT INTO communication_schema.message_attachments (message_id, tenant_id, document_id, file_name) VALUES (%s,%s,%s,%s)",
                     (m["message_id"], actor.tenant_id, doc["id"], doc["original_file_name"]))
    if c["is_group"]:  # people in a group hear about it in the bell
        for uid in _participant_ids(conn, thread_id):
            if uid != actor.id:
                alerts.create_alert(conn, actor.tenant_id, uid, f"New message from {actor.full_name}", (d.content or "File shared")[:200], "info", "conversation", thread_id)
    row = conn.execute(_MSG_SQL + " AND m.message_id = %s", (thread_id, actor.tenant_id, m["message_id"])).fetchone()
    return _attach(conn, [row])[0]


def mark_read(conn: psycopg.Connection, actor: CurrentUser, thread_id: UUID) -> Dict[str, int]:
    """Called when someone in the chat (or the team, for WhatsApp/e-mail) opens it: clears the unread mark of messages from others."""
    c = _conversation(conn, actor, thread_id)
    if not c["member"] and c["channel"] not in external.EXTERNAL:
        return {"marked": 0}  # a Super Admin looking in does not mark someone else's chat as read
    n = conn.execute(
        """UPDATE communication_schema.messages SET is_read=true, read_at=now()
            WHERE conversation_id=%s AND tenant_id=%s AND sender_id IS DISTINCT FROM %s AND NOT is_read AND (%s OR direction = 'in')""",
        (thread_id, actor.tenant_id, actor.id, c["channel"] not in external.EXTERNAL)).rowcount
    if c["channel"] == "portal" and actor.role == "client":  # the client has read the team's messages
        conn.execute("""UPDATE communication_schema.messages SET delivery_status = 'read', delivery_updated_at = now()
                         WHERE conversation_id = %s AND direction = 'out' AND delivery_status <> 'read'""", (thread_id,))
    return {"marked": n}


def search(conn, actor: CurrentUser, q: str, limit: int = 50) -> List[Dict[str, Any]]:
    """Messages with all these words, in the conversations this person takes part in, plus (staff) the WhatsApp/e-mail
    conversations. A Super Admin's search never shows someone else's internal chat: opening it is the logged way."""
    words = [w for w in q.split() if w][:6]
    if not words:
        return []
    where = " AND ".join("m.content ILIKE %s" for _ in words)
    staff_ext = "c.channel IN ('whatsapp','email')" if actor.role in STAFF else "false"
    return conn.execute(
        f"""SELECT m.message_id AS id, m.conversation_id AS thread_id, left(m.content, 300) AS content, m.sent_at AS created_at, m.source AS channel,
                   m.direction, COALESCE(c.title, (SELECT u.full_name FROM communication_schema.conversation_participants p JOIN core_schema.users u USING (user_id)
                                                   WHERE p.conversation_id = c.conversation_id AND p.user_id <> %s LIMIT 1), c.external_address) AS title
              FROM communication_schema.messages m JOIN communication_schema.conversations c USING (conversation_id)
             WHERE m.tenant_id = %s AND {where}
               AND (EXISTS (SELECT 1 FROM communication_schema.conversation_participants p WHERE p.conversation_id = c.conversation_id AND p.user_id = %s)
                    OR {staff_ext})
             ORDER BY m.sent_at DESC LIMIT %s""",
        [actor.id, actor.tenant_id, *[f"%{w.replace('%', '').replace('_', '')}%" for w in words], actor.id, limit]).fetchall()


def overview(conn, actor: CurrentUser) -> Dict[str, Any]:
    """Super Admin: delivery and failures, pending client answers, the unassigned inbox, settings and the access log."""
    if actor.role != "super_admin":
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only the Super Admin sees the communication overview")
    t = actor.tenant_id
    counts = conn.execute("""SELECT source AS channel, direction, COALESCE(delivery_status, '-') AS status, count(*) AS n FROM communication_schema.messages
                              WHERE tenant_id = %s AND sent_at > now() - interval '30 days' GROUP BY 1, 2, 3 ORDER BY 1, 2, 3""", (t,)).fetchall()
    failed = conn.execute("""SELECT m.message_id AS id, m.conversation_id AS thread_id, m.source AS channel, m.external_address AS to_address, m.delivery_error AS error,
                                    m.sent_at, left(m.content, 160) AS content, COALESCE(o.trade_name, o.legal_name) AS client
                               FROM communication_schema.messages m JOIN communication_schema.conversations c USING (conversation_id)
                               LEFT JOIN core_schema.organizations o ON o.organization_id = c.organization_id
                              WHERE m.tenant_id = %s AND m.delivery_status = 'failed' ORDER BY m.sent_at DESC LIMIT 100""", (t,)).fetchall()
    pending = conn.execute(
        """SELECT r.request_id AS id, r.title, r.due_date, r.status, COALESCE(o.trade_name, o.legal_name) AS client, o.organization_id AS client_id,
                  last_out.sent_at AS asked_at, last_out.source AS channel, (r.due_date < current_date) AS overdue
             FROM document_schema.document_requests r JOIN core_schema.organizations o USING (organization_id)
             JOIN LATERAL (SELECT m.sent_at, m.source FROM communication_schema.messages m WHERE m.document_request_id = r.request_id AND m.direction = 'out'
                            ORDER BY m.sent_at DESC LIMIT 1) last_out ON true
            WHERE r.tenant_id = %s AND NOT r.is_deleted AND r.status <> 'complete'
              AND NOT EXISTS (SELECT 1 FROM communication_schema.messages m WHERE m.document_request_id = r.request_id AND m.direction = 'in' AND m.sent_at > last_out.sent_at)
            ORDER BY r.due_date NULLS LAST""", (t,)).fetchall()
    access = conn.execute("""SELECT a.access_id AS id, a.opened_at, u.full_name AS who, a.reason, a.conversation_id AS thread_id,
                                    COALESCE(c.title, (SELECT string_agg(pu.full_name, ', ' ORDER BY pu.full_name) FROM communication_schema.conversation_participants p
                                                         JOIN core_schema.users pu USING (user_id) WHERE p.conversation_id = c.conversation_id)) AS conversation,
                                    c.channel, c.is_sensitive
                               FROM communication_schema.access_log a JOIN core_schema.users u USING (user_id)
                               JOIN communication_schema.conversations c USING (conversation_id)
                              WHERE a.tenant_id = %s ORDER BY a.opened_at DESC LIMIT 200""", (t,)).fetchall()
    unassigned = conn.execute("SELECT count(*) AS n FROM communication_schema.conversations WHERE tenant_id = %s AND status = 'unassigned'", (t,)).fetchone()["n"]
    return {"counts": counts, "failed": failed, "pending_responses": pending, "access_log": access, "unassigned": unassigned,
            "settings": list(external.settings(conn, t).values())}
