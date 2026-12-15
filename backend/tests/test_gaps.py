"""Gaps closed on 12 Dec 2026: permission ticks for add/change/delete; the same client name only with a PAN on both."""
from tests.files import upload
from tests.test_screens import api  # noqa: F401  (the sample data fixture)


def _rights(api, user_id, screen, **ticks):  # noqa: F811
    row = {"screen": screen, "can_view": True, "can_create": True, "can_edit": True, "can_delete": True, **ticks}
    api("superadmin", "PUT", f"/users/{user_id}/permissions", 200, _list=[row])


def test_one_client_per_legal_name(api):  # noqa: F811
    # since A2 every new client has a PAN, so two clients with the same name are told apart by their PANs
    api("admin", "POST", "/clients", 201, legal_name="Ramesh Kumar", pan="RAMKA1111A", contact_name="R", contact_email="r1@r.test", contact_phone="9000000005")
    api("admin", "POST", "/clients", 201, legal_name="ramesh  kumar", pan="RAMKB2222B", contact_name="R", contact_email="r2@r.test", contact_phone="9000000006")
    api("admin", "POST", "/clients", 409, legal_name="Ramesh K", pan="RAMKA1111A", contact_name="R", contact_email="r3@r.test", contact_phone="9000000007")  # same PAN
    api("admin", "POST", "/clients", 422, legal_name="Ramesh Kumar", contact_name="R", contact_email="r4@r.test", contact_phone="9000000008")  # no PAN


def test_ticks_for_add_change_delete_are_kept(api, client):  # noqa: F811
    users = {u["full_name"]: u["id"] for u in api("superadmin", "GET", "/users")}
    priya = users["Priya Sharma"]
    _rights(api, priya, "clients", can_create=False, can_edit=False)
    try:
        r = api("admin", "POST", "/clients", 403, legal_name="No Right Co", pan="NORCO1111A", contact_name="A", contact_email="n@r.test", contact_phone="9000000004")
        assert "right to add in Clients" in r["detail"]
        api("admin", "PATCH", "/clients/1", 403, contact_name="X")
        api("superadmin", "PATCH", "/clients/1", 200, contact_name=api("superadmin", "GET", "/clients/1")["contact_name"])  # the super admin keeps every right
    finally:
        _rights(api, priya, "clients")
    api("admin", "PATCH", "/clients/1", 200, contact_name=api("admin", "GET", "/clients/1")["contact_name"])

    rohan = users["Rohan Verma"]
    _rights(api, rohan, "documents", can_create=False, can_delete=False)
    try:
        h = api.headers("article")
        r = client.post("/api/v1/documents/uploads", headers=h, json={"client_id": 1, "file_name": "x.pdf", "file_size_bytes": 10})
        assert r.status_code == 403, r.text
        _rights(api, rohan, "documents", can_delete=False)
        d = upload(client, h, client_id=1)
        assert client.delete(f"/api/v1/documents/{d['id']}", headers=h).status_code == 403
        _rights(api, rohan, "documents")
        assert client.delete(f"/api/v1/documents/{d['id']}", headers=h).status_code == 204
    finally:
        _rights(api, rohan, "documents")
