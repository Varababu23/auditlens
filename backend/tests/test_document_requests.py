"""File requests, chat contacts, sharing and client logins."""
from tests.conftest import sign_in  # noqa: E402
import uuid

import pytest

from tests.files import API, PDF, complete, download, send, start, upload


def login(client, email, password):
    r = sign_in(client, email, password)
    assert r.status_code == 200, r.text
    client.cookies.clear()
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def me(client, h):
    return client.get(f"{API}/auth/me", headers=h).json()


@pytest.fixture(scope="module")
def world(client, sa, admin, article):
    """Two clients, each with a client login created the way the screen does it. The article is assigned to the first."""
    out = {}
    for tag, pan in (("one", "REQAA1111A"), ("two", "REQBB2222B")):
        body = {"legal_name": f"Req {tag}", "pan": pan, "contact_name": "x", "contact_email": "x@x.test", "contact_phone": "12345"}
        if tag == "one":
            body["assigned_article_id"] = me(client, article)["id"]
        c = client.post(f"{API}/clients", headers=sa, json=body)
        assert c.status_code == 201, c.text
        email = f"req-{tag}@c.test"
        u = client.post(f"{API}/users", headers=sa, json={"email": email, "full_name": f"Client {tag}", "role": "client", "password": "Client@12345", "client_id": c.json()["id"]})
        assert u.status_code == 201 and u.json()["client_id"] == c.json()["id"], u.text
        out[tag] = {"id": c.json()["id"], "user": u.json()["id"], "h": login(client, email, "Client@12345")}
    return out


def ask(client, h, client_id, *names, **more):
    return client.post(f"{API}/document-requests", headers=h, json={"client_id": client_id, "title": "GSTR-1 June", "items": [{"name": n} for n in names], **more})


def test_request_upload_receive(client, admin, world):
    one, two = world["one"], world["two"]
    r = ask(client, admin, one["id"], "Bank statement", "Sales register", due_date="2020-01-01")
    assert r.status_code == 201, r.text
    item = next(i for i in r.json() if i["name"] == "Bank statement")
    assert item["status"] == "overdue" and item["requested_by_role"] == "admin" and item["related"] == "GSTR-1 June"
    assert [i["id"] for i in client.get(f"{API}/document-requests", headers=two["h"]).json()] == []
    assert any(a["title"] == "Documents requested" for a in client.get(f"{API}/alerts", headers=one["h"]).json())

    doc = upload(client, one["h"], client_id=one["id"], module="tasks", category="requested")
    url = f"{API}/document-requests/items/{item['id']}/document"
    assert client.put(url, headers=two["h"], json={"document_id": doc["id"]}).status_code == 404
    done = client.put(url, headers=one["h"], json={"document_id": doc["id"]})
    assert done.status_code == 200 and done.json()["status"] == "received" and done.json()["document_id"] == doc["id"]
    assert any(a["title"] == "Document received" for a in client.get(f"{API}/alerts", headers=admin).json())
    listed = next(d for d in client.get(f"{API}/documents", headers=admin, params={"client_id": one["id"]}).json() if d["id"] == doc["id"])
    assert listed["related"] == "GSTR-1 June" and listed["client_name"] == "Req one" and listed["uploaded_by_name"] == "Client one" and listed["uploaded_by_role"] == "client"

    v = client.post(f"{API}/documents/{doc['id']}/versions", headers=one["h"], json={"file_name": "b.pdf", "file_size_bytes": 9}).json()  # client replaces own file
    send(v["upload"], PDF + b"new")
    assert complete(client, one["h"], doc["id"]).status_code == 200 and download(client, admin, doc["id"]).content.endswith(b"new")

    assert client.delete(f"{API}/documents/{doc['id']}", headers=admin).status_code == 204
    again = next(i for i in client.get(f"{API}/document-requests", headers=admin, params={"client_id": one["id"]}).json() if i["id"] == item["id"])
    assert again["status"] == "overdue" and "document_id" not in again                # deleting the file opens the request again


def test_wrong_document_for_request(client, admin, world):
    one, two = world["one"], world["two"]
    item = ask(client, admin, one["id"], "PAN card").json()[0]
    url = f"{API}/document-requests/items/{item['id']}/document"
    other = upload(client, admin, client_id=two["id"], module="tasks", category="requested")
    general = upload(client, admin, client_id=one["id"])
    pending = start(client, one["h"], client_id=one["id"], module="tasks", category="requested").json()["document_id"]
    for d in (other["id"], general["id"], pending, str(uuid.uuid4())):
        assert client.put(url, headers=admin, json={"document_id": d}).status_code == 422
    assert ask(client, one["h"], one["id"], "x").status_code == 403
    assert ask(client, admin, str(uuid.uuid4()), "x").status_code == 404


def test_verify(client, admin, world):
    one = world["one"]
    d = upload(client, one["h"], client_id=one["id"], module="tasks", category="requested")
    assert d["is_verified"] is False
    url = f"{API}/documents/{d['id']}/verified"
    assert client.put(url, headers=one["h"], json={"verified": True}).status_code == 403
    assert client.put(url, headers=admin, json={"verified": True}).json()["is_verified"] is True
    v = client.post(f"{API}/documents/{d['id']}/versions", headers=admin, json={"file_name": "b.pdf", "file_size_bytes": 9}).json()
    send(v["upload"], PDF)
    assert complete(client, admin, d["id"]).json()["is_verified"] is False            # a new file must be checked again


def test_contacts_and_chat(client, sa, admin, article, world):
    one, two = world["one"], world["two"]
    seen = {c["id"]: c for c in client.get(f"{API}/communications/contacts", headers=admin).json()}
    assert seen[one["user"]]["client_name"] == "Req one" and seen[one["user"]]["client_id"] == one["id"]
    ids = {c["id"] for c in client.get(f"{API}/communications/contacts", headers=one["h"]).json()}
    assert {me(client, sa)["id"], me(client, admin)["id"], me(client, article)["id"]} <= ids and two["user"] not in ids
    assert me(client, article)["id"] not in {c["id"] for c in client.get(f"{API}/communications/contacts", headers=two["h"]).json()}
    assert client.post(f"{API}/communications/threads", headers=one["h"], json={"participant_ids": [two["user"]]}).status_code == 403

    th = client.post(f"{API}/communications/threads", headers=admin, json={"participant_ids": [one["user"]]}).json()
    assert th["client_id"] == one["id"] and th["other_user_name"] == "Client one" and th["other_user_role"] == "client"
    msgs = f"{API}/communications/threads/{th['id']}/messages"
    mine, theirs = upload(client, admin, client_id=one["id"]), upload(client, admin, client_id=two["id"])
    assert client.post(msgs, headers=admin, json={"attachments": [{"document_id": theirs["id"]}]}).status_code == 422  # another client's file
    assert client.post(msgs, headers=admin, json={"attachments": [{"document_id": mine["id"]}]}).status_code == 201

    def sent():
        return next(d for d in client.get(f"{API}/documents", headers=admin).json() if d["id"] == mine["id"])
    assert sent()["shared_at"] and sent()["shared_seen"] is False
    back = next(t for t in client.get(f"{API}/communications/threads", headers=one["h"]).json() if t["id"] == th["id"])
    assert back["last_message"] == mine["original_file_name"] and back["unread_count"] == 1 and back["client_id"] == one["id"] and back["channel"] == "portal"
    client.post(f"{API}/communications/threads/{th['id']}/read", headers=one["h"])
    assert sent()["shared_seen"] is True
    assert "shared_at" not in next(d for d in client.get(f"{API}/documents", headers=one["h"]).json() if d["id"] == mine["id"])


def test_link_client_login(client, sa, admin, article, world):
    one, two = world["one"], world["two"]
    u = client.post(f"{API}/users", headers=sa, json={"email": "mover@c.test", "full_name": "Mover", "role": "client", "password": "Client@12345"}).json()
    url = f"{API}/users/{u['id']}"
    assert client.patch(url, headers=admin, json={"client_id": one["id"]}).status_code == 403
    h = login(client, "mover@c.test", "Client@12345")
    assert client.patch(url, headers=h, json={"client_id": one["id"]}).status_code == 403  # nobody can link themselves
    assert client.patch(url, headers=sa, json={"client_id": one["id"]}).json()["client_id"] == one["id"]
    assert client.patch(url, headers=sa, json={"client_id": two["id"]}).json()["client_id"] == two["id"]
    assert [c["id"] for c in client.get(f"{API}/clients", headers=h).json()] == [two["id"]]
    assert client.patch(f"{API}/users/{me(client, article)['id']}", headers=sa, json={"client_id": one["id"]}).status_code == 422


def test_article_works_under_a_ca(client, sa, admin, article):
    ca, art = me(client, admin)["id"], me(client, article)["id"]
    url = f"{API}/users/{art}"
    assert client.patch(url, headers=admin, json={"reports_to": ca}).status_code == 403
    done = client.patch(url, headers=sa, json={"reports_to": ca}).json()
    assert done["reports_to"] == ca and done["reports_to_name"] == "Priya Sharma"
    assert client.patch(url, headers=sa, json={"reports_to": art}).status_code == 422
    assert client.patch(f"{API}/users/{ca}", headers=sa, json={"reports_to": me(client, sa)["id"]}).status_code == 422
    assert "reports_to" not in client.patch(url, headers=sa, json={"reports_to": None}).json()


def test_client_writes_only_to_their_own_ca(client, sa, admin, world):
    one = world["one"]
    other = client.post(f"{API}/users", headers=sa, json={"email": "ca2@c.test", "full_name": "Second CA", "role": "admin", "password": "Admin@12345"}).json()["id"]
    contacts = lambda: {c["id"] for c in client.get(f"{API}/communications/contacts", headers=one["h"]).json()}
    assert other in contacts()                                                         # no CA assigned yet: any CA
    ca = me(client, admin)["id"]
    assert client.patch(f"{API}/clients/{one['id']}", headers=sa, json={"assigned_admin_id": ca}).status_code == 200
    assert ca in contacts() and other not in contacts()
    assert client.post(f"{API}/communications/threads", headers=one["h"], json={"participant_ids": [other]}).status_code == 403
