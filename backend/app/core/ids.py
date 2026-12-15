"""Plain number IDs at the edge of the API.

The database keeps every id as a uuid made from a per-table counter: 5 is stored as 00000000-0000-0000-0000-000000000005
(core_schema.next_id, migration M020). The browser sees and sends only the number: "5".
  out: NumberIdJSON turns every such uuid text in a JSON answer into its number, as text.
  in:  NumberIdMiddleware turns a number back into the uuid, only where an id is expected:
       a path part made only of digits, query values named id / *_id, and JSON values under ID_KEYS.
A full uuid is passed through unchanged, so old links keep working. Nothing else in the application knows about this."""
import json
import re
from typing import Any
from urllib.parse import parse_qsl, urlencode

from fastapi.responses import JSONResponse

PREFIX = "00000000-0000-0000-0000-"
_STORED = re.compile(r"0{8}-0{4}-0{4}-0{4}-(\d{12})")
_NUMBER = re.compile(r"[0-9]{1,12}")
_OTHER_ID_KEYS = {"reports_to", "shared_with"}  # ids whose name does not end in _id


def is_id_key(key: str) -> bool:
    return key == "id" or key.endswith(("_id", "_ids")) or key in _OTHER_ID_KEYS


def to_number(value: str) -> str:
    """'00000000-0000-0000-0000-000000000005' -> '5'; anything else unchanged."""
    m = _STORED.fullmatch(value)
    return str(int(m[1])) if m else value


def to_uuid(value: Any) -> Any:
    """5 or '5' -> '00000000-0000-0000-0000-000000000005'; anything else unchanged."""
    if isinstance(value, int) and not isinstance(value, bool) and 0 <= value < 10 ** 12:
        value = str(value)
    if isinstance(value, str) and _NUMBER.fullmatch(value):
        return PREFIX + value.zfill(12)
    return value


def numbers_out(data: Any) -> Any:
    if isinstance(data, str):
        return to_number(data)
    if isinstance(data, dict):
        return {k: numbers_out(v) for k, v in data.items()}
    if isinstance(data, (list, tuple)):
        return [numbers_out(v) for v in data]
    return data


def uuids_in(data: Any, id_place: bool = False) -> Any:
    if isinstance(data, dict):
        return {k: uuids_in(v, is_id_key(k)) for k, v in data.items()}
    if isinstance(data, list):
        return [uuids_in(v, id_place) for v in data]
    return to_uuid(data) if id_place else data


class NumberIdJSON(JSONResponse):
    def render(self, content: Any) -> bytes:
        return super().render(numbers_out(content))


class NumberIdMiddleware:
    """Pure ASGI, so the request body can be rewritten before FastAPI reads it. Only /api/ requests are touched."""

    def __init__(self, app):
        self.app = app

    async def __call__(self, scope, receive, send):
        if scope["type"] != "http" or not scope["path"].startswith("/api/"):
            return await self.app(scope, receive, send)
        scope = dict(scope)
        path = "/".join(to_uuid(p) if _NUMBER.fullmatch(p) else p for p in scope["path"].split("/"))
        scope["path"], scope["raw_path"] = path, path.encode()
        if scope.get("query_string"):
            pairs = parse_qsl(scope["query_string"].decode("latin-1"), keep_blank_values=True)
            scope["query_string"] = urlencode([(k, to_uuid(v) if is_id_key(k) else v) for k, v in pairs]).encode("latin-1")
        headers = dict(scope["headers"])
        if not headers.get(b"content-type", b"").startswith(b"application/json"):
            return await self.app(scope, receive, send)
        body, more = b"", True
        while more:
            message = await receive()
            if message["type"] != "http.request":
                return await self.app(scope, receive, send)
            body, more = body + message.get("body", b""), message.get("more_body", False)
        try:
            body = json.dumps(uuids_in(json.loads(body))).encode() if body else body
        except ValueError:
            pass  # not valid JSON: FastAPI answers with its own message
        scope["headers"] = [(k, v) for k, v in scope["headers"] if k != b"content-length"] + [(b"content-length", str(len(body)).encode())]
        sent = False

        async def replay():
            nonlocal sent
            if sent:
                return await receive()
            sent = True
            return {"type": "http.request", "body": body, "more_body": False}

        return await self.app(scope, replay, send)
