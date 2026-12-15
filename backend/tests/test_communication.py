"""Communication module (M024): WhatsApp/e-mail through the test channel, incoming matching, files, unassigned inbox, delivery,
reminders, internal-only groups, Super Admin oversight with the access log, search and the WhatsApp webhook."""
from tests.conftest import sign_in  # noqa: E402
import base64
from datetime import date, timedelta

import pytest

API = "/api/v1"
PDF = b"%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%EOF\n"


def me(client, h):
    return client.get(f"{API}/auth/me", headers=h).json()


def login(client, email, password):
    r = sign_in(client, email, password)
    client.cookies.clear()
    assert r.status_code == 200, r.text
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


@pytest.fixture(scope="module")
def setup(client, sa, admin, article):
    out = {}
    for tag, pan, phone, email in (("wa", "COMMA1111A", "9811100001", "owner@wa-client.test"),
                                   ("bad", "COMMB2222B", "9811100002", "will.fail@bad-client.test")):
        body = {"legal_name": f"Comm {tag} Pvt Ltd", "pan": pan, "contact_name": "Owner", "contact_email": email, "contact_phone": phone,
                "assigned_admin_id": me(client, admin)["id"], "assigned_article_id": me(client, article)["id"]}
        r = client.post(f"{API}/clients", headers=sa, json=body)
        assert r.status_code == 201, r.text
        out[tag] = r.json()["id"]
    u = client.post(f"{API}/users", headers=sa, json={"email": "portal@wa-client.test", "full_name": "Portal Person", "role": "client",
                                                       "password": "Client@12345", "client_id": out["wa"]})
    assert u.status_code == 201, u.text
    out["client_user"], out["client_h"] = u.json()["id"], login(client, "portal@wa-client.test", "Client@12345")
    return out


def test_only_super_admin_manages_channels_and_off_means_off(client, sa, admin, setup):
    assert client.put(f"{API}/communications/settings/whatsapp", headers=admin, json={"is_enabled": True}).status_code == 403
    r = client.post(f"{API}/communications/send", headers=admin, json={"client_id": setup["wa"], "channel": "whatsapp", "content": "hello"})
    assert r.status_code == 409 and "switched off" in r.json()["detail"]
    for ch in ("whatsapp", "email"):
        r = client.put(f"{API}/communications/settings/{ch}", headers=sa, json={"is_enabled": True, "reminder_days": 3})
        assert r.status_code == 200 and r.json()["is_enabled"] is True and r.json()["provider"] == "test"
    assert client.put(f"{API}/communications/settings/whatsapp", headers=sa, json={"provider": "gmail"}).status_code == 422
    assert client.put(f"{API}/communications/settings/sms", headers=sa, json={"is_enabled": True}).status_code == 404


def test_request_by_whatsapp_and_answer_with_a_file(client, sa, admin, article, setup):
    req = client.post(f"{API}/document-requests", headers=admin, json={"client_id": setup["wa"], "title": "Audit papers", "items": [{"name": "Bank statement"}],
                                                                       "due_date": str(date.today() + timedelta(days=10))})
    assert req.status_code == 201, req.text
    rid = req.json()[0]["request_id"]
    sent = client.post(f"{API}/communications/document-requests/{rid}/send", headers=article, json={"channel": "whatsapp"})
    assert sent.status_code == 201 and sent.json()["delivery_status"] == "sent" and sent.json()["to"] == "9811100001", sent.text
    conv = sent.json()["conversation_id"]
    mine = client.get(f"{API}/communications/client-threads", headers=admin, params={"view": "mine"}).json()
    assert any(t["id"] == conv and t["channel"] == "whatsapp" and t["client_id"] == setup["wa"] for t in mine)
    # the client answers on WhatsApp from the same number written differently, with a PDF
    r = client.post(f"{API}/communications/test-inbound", headers=sa, json={
        "channel": "whatsapp", "sender": "+91 98111 00001", "content": "Here is the bank statement",
        "files": [{"file_name": "bank statement.pdf", "data_base64": base64.b64encode(PDF).decode()},
                  {"file_name": "virus.exe", "data_base64": base64.b64encode(b"MZ....").decode()}]})
    assert r.status_code == 201, r.text
    got = r.json()
    assert got["client_id"] == setup["wa"] and got["conversation_id"] == conv and got["document_request_id"] == rid and len(got["documents"]) == 1
    msgs = client.get(f"{API}/communications/threads/{conv}/messages", headers=admin).json()
    inbound = msgs[-1]
    assert inbound["direction"] == "in" and inbound["delivery_status"] == "received" and inbound["attachments"][0]["file_name"] == "bank statement.pdf"
    assert "virus.exe" in inbound["content"]  # refused files are named, never stored
    assert msgs[0]["purpose"] == "document_request" and msgs[0]["document_request"] == "Audit papers"
    # the file is a normal client document; the CA can tick the request item with it
    doc = next(d for d in client.get(f"{API}/documents", headers=admin, params={"client_id": setup["wa"]}).json() if d["id"] == got["documents"][0])
    item = req.json()[0]["id"]
    assert client.put(f"{API}/document-requests/items/{item}/document", headers=admin, json={"document_id": doc["id"]}).status_code == 200
    assert any("WhatsApp message from" in a["title"] for a in client.get(f"{API}/alerts", headers=admin).json())
    t = next(t for t in client.get(f"{API}/communications/client-threads", headers=admin).json() if t["id"] == conv)
    assert t["unread_count"] == 1
    client.post(f"{API}/communications/threads/{conv}/read", headers=admin)
    assert next(t for t in client.get(f"{API}/communications/client-threads", headers=admin).json() if t["id"] == conv)["unread_count"] == 0
    # a reply from the thread goes out on WhatsApp; files are not sent that way
    r = client.post(f"{API}/communications/threads/{conv}/messages", headers=admin, json={"content": "Received, thank you", "purpose": "query_reply"})
    assert r.status_code == 201 and r.json()["direction"] == "out" and r.json()["channel"] == "whatsapp" and r.json()["delivery_status"] == "sent"


def test_same_message_twice_is_stored_once(client, setup):
    from app.modules.communication import channels, external
    tenant = me(client, login(client, "superadmin@auditlens.demo", "super@123"))["firm_id"]
    from uuid import UUID
    m = channels.Incoming("whatsapp", "9811100001", "again", "fixed-ref-1")
    first = external.receive(UUID(int=int(tenant)), m)
    assert "message_id" in first and external.receive(UUID(int=int(tenant)), m) == {"duplicate": True}


def test_unknown_sender_waits_until_assigned(client, sa, admin, article, setup):
    r = client.post(f"{API}/communications/test-inbound", headers=sa, json={"channel": "email", "sender": "someone@nowhere.test", "content": "Our papers",
                                                                             "subject": "Papers"})
    assert r.status_code == 201 and r.json()["client_id"] is None
    conv = r.json()["conversation_id"]
    assert any(t["id"] == conv and t["status"] == "unassigned" for t in client.get(f"{API}/communications/client-threads", headers=admin, params={"view": "unassigned"}).json())
    assert client.get(f"{API}/communications/overview", headers=sa).json()["unassigned"] >= 1
    assert client.post(f"{API}/communications/threads/{conv}/messages", headers=admin, json={"content": "hi"}).status_code == 409
    assert client.post(f"{API}/communications/threads/{conv}/assign", headers=article, json={"client_id": setup["wa"]}).status_code == 403
    r = client.post(f"{API}/communications/threads/{conv}/assign", headers=admin, json={"client_id": setup["wa"]})
    assert r.status_code == 200, r.text
    t = next(t for t in client.get(f"{API}/communications/client-threads", headers=admin, params={"client_id": setup["wa"]}).json() if t["id"] == r.json()["conversation_id"])
    assert t["channel"] == "email" and t["status"] == "open"


def test_failed_delivery_is_shown(client, sa, admin, article, setup):
    r = client.post(f"{API}/communications/send", headers=admin, json={"client_id": setup["bad"], "channel": "email", "content": "Your notice", "purpose": "query"})
    assert r.status_code == 201 and r.json()["delivery_status"] == "failed" and "always fails" in r.json()["delivery_error"]
    assert any(f["client"] == "Comm bad Pvt Ltd" for f in client.get(f"{API}/communications/overview", headers=sa).json()["failed"])
    assert client.post(f"{API}/communications/send", headers=setup["client_h"], json={"client_id": setup["wa"], "channel": "email", "content": "x"}).status_code in (403, 404)


def test_automatic_reminders_once_a_day(client, admin, setup):
    from app.modules.communication import external
    due = date.today() + timedelta(days=40)
    r = client.post(f"{API}/document-requests", headers=admin, json={"client_id": setup["bad"], "title": "Stock statement", "items": [{"name": "Stock"}], "due_date": str(due)})
    from uuid import UUID
    rid = UUID(int=int(r.json()[0]["request_id"]))  # the API shows ids as numbers
    first = [s for s in external.run_reminders(due - timedelta(days=3)) if s["request_id"] == rid]
    assert len(first) == 1 and first[0]["kind"] == "reminder"
    assert not [s for s in external.run_reminders(due - timedelta(days=3)) if s["request_id"] == rid]   # same day: nothing again
    assert not [s for s in external.run_reminders(due - timedelta(days=2)) if s["request_id"] == rid]   # not a reminder day
    over = [s for s in external.run_reminders(due + timedelta(days=1)) if s["request_id"] == rid]
    assert len(over) == 1 and over[0]["kind"] == "overdue"
    assert [s for s in external.run_reminders(due + timedelta(days=8)) if s["request_id"] == rid][0]["kind"] == "overdue"  # weekly after


def test_internal_is_staff_only_and_groups(client, sa, admin, article, setup):
    ids = {k: me(client, h)["id"] for k, h in (("sa", sa), ("admin", admin), ("article", article))}
    r = client.post(f"{API}/communications/threads", headers=admin, json={"participant_ids": [ids["article"], setup["client_user"]], "is_group": True, "title": "x"})
    assert r.status_code == 422 and "team only" in r.json()["detail"]
    assert client.post(f"{API}/communications/threads", headers=admin, json={"participant_ids": [ids["article"]], "is_group": True}).status_code == 422  # no name
    g = client.post(f"{API}/communications/threads", headers=admin, json={"participant_ids": [ids["article"]], "is_group": True, "title": "Comm audit team",
                                                                           "client_id": setup["wa"], "is_sensitive": True})
    assert g.status_code == 201 and g.json()["is_group"] and g.json()["channel"] == "internal" and g.json()["is_sensitive"], g.text
    gid = g.json()["id"]
    assert client.post(f"{API}/communications/threads/{gid}/messages", headers=admin, json={"content": "Discrepancy in the stock ledger"}).status_code == 201
    assert any(a["title"].startswith("New message from") for a in client.get(f"{API}/alerts", headers=article).json())
    assert any(h["thread_id"] == gid for h in client.get(f"{API}/communications/search", headers=article, params={"q": "stock ledger"}).json())
    assert not any(h["thread_id"] == gid for h in client.get(f"{API}/communications/search", headers=sa, params={"q": "stock ledger"}).json())
    # the Super Admin is not in it: a sensitive chat needs a reason, and the opening is logged
    assert client.get(f"{API}/communications/threads/{gid}/messages", headers=sa).status_code == 428
    for _ in range(3):  # the screen reloads every few seconds: one reading is one row
        assert client.get(f"{API}/communications/threads/{gid}/messages", headers=sa, params={"reason": "Quality review"}).status_code == 200
    log = client.get(f"{API}/communications/overview", headers=sa).json()["access_log"]
    assert [a["reason"] for a in log if a["thread_id"] == gid] == ["Quality review"]
    assert client.post(f"{API}/communications/threads/{gid}/messages", headers=sa, json={"content": "hi"}).status_code == 403  # reading is not taking part
    # add the Super Admin to the group: then it is a normal member
    assert client.patch(f"{API}/communications/threads/{gid}", headers=article, json={"add_ids": [ids["sa"]]}).status_code == 403
    assert client.patch(f"{API}/communications/threads/{gid}", headers=admin, json={"add_ids": [ids["sa"]]}).status_code == 200
    assert client.post(f"{API}/communications/threads/{gid}/messages", headers=sa, json={"content": "Noted"}).status_code == 201
    # the client never sees internal chats; only the Super Admin sees all
    assert client.get(f"{API}/communications/client-threads", headers=setup["client_h"]).status_code == 403
    assert client.get(f"{API}/communications/all-threads", headers=admin).status_code == 403
    assert any(t["id"] == gid for t in client.get(f"{API}/communications/all-threads", headers=sa).json())
    assert client.get(f"{API}/communications/threads/{gid}/messages", headers=setup["client_h"]).status_code == 404


def test_portal_chat_is_client_communication(client, admin, article, setup):
    th = client.post(f"{API}/communications/threads", headers=setup["client_h"], json={"participant_ids": [me(client, admin)["id"]]})
    assert th.status_code == 201 and th.json()["channel"] == "portal" and th.json()["client_id"] == setup["wa"], th.text
    m = client.post(f"{API}/communications/threads/{th.json()['id']}/messages", headers=setup["client_h"], json={"content": "When is the audit?"}).json()
    assert m["direction"] == "in" and m["channel"] == "portal"
    assert any(t["id"] == th.json()["id"] for t in client.get(f"{API}/communications/client-threads", headers=admin, params={"view": "all"}).json())
    assert not any(t["id"] == th.json()["id"] for t in client.get(f"{API}/communications/client-threads", headers=article, params={"view": "all"}).json())


def test_whatsapp_webhook_is_protected(client):
    assert client.get(f"{API}/webhooks/whatsapp", params={"hub.mode": "subscribe", "hub.verify_token": "guess", "hub.challenge": "1"}).status_code == 403
    assert client.post(f"{API}/webhooks/whatsapp", json={"entry": []}).status_code == 401
    assert client.post(f"{API}/webhooks/whatsapp", json={"entry": []}, headers={"X-Hub-Signature-256": "sha256=00"}).status_code == 401
