"""Upload helpers shared by the tests: they do what the browser will do."""
import io
import zipfile

import httpx

API = "/api/v1"
PDF = b"%PDF-1.7\n1 0 obj<<>>endobj\n%%EOF\n"
PNG = b"\x89PNG\r\n\x1a\n" + b"\x00" * 32


def office(kind="xl", macros=False):
    buf = io.BytesIO()
    with zipfile.ZipFile(buf, "w") as z:
        z.writestr("[Content_Types].xml", "<Types/>")
        z.writestr(f"{kind}/main.xml", "<x/>")
        if macros:
            z.writestr(f"{kind}/vbaProject.bin", "x")
    return buf.getvalue()


def start(client, h, file_name="a.pdf", size=None, content=PDF, **fields):
    return client.post(f"{API}/documents/uploads", headers=h, json={"file_name": file_name, "file_size_bytes": size or len(content), **fields})


def send(link, content):
    r = httpx.post(link["url"], data=link["fields"], files={"file": ("upload", content)})
    assert r.status_code in (200, 201, 204), r.text


def complete(client, h, doc_id):
    return client.post(f"{API}/documents/{doc_id}/complete", headers=h)


def upload(client, h, content=PDF, **fields):
    r = start(client, h, content=content, **fields)
    assert r.status_code == 201, r.text
    send(r.json()["upload"], content)
    d = complete(client, h, r.json()["document_id"])
    assert d.status_code == 200, d.text
    return d.json()


def download(client, h, doc_id, **params):
    r = client.get(f"{API}/documents/{doc_id}/download-url", headers=h, params=params)
    assert r.status_code == 200, r.text
    return httpx.get(r.json()["url"])
