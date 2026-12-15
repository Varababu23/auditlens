"""The external channels behind one small interface, so another one (Outlook, SMS) is one more class.

provider "test":  nothing leaves the server. A message counts as sent at once (an address containing "fail" fails, for testing).
                  Incoming messages are typed in by a Super Admin on the Communication › Admin screen.
provider "meta":  WhatsApp Business Platform, Cloud API (graph.facebook.com). Needs WHATSAPP_* in the server's .env.
provider "gmail": Gmail API of the firm's mailbox (OAuth refresh token). Needs GMAIL_* in the server's .env.
Keys are never stored in the database; channel_settings only says which provider a firm uses and whether it is on."""
import base64
import hashlib
import hmac
import re
import uuid
from dataclasses import dataclass, field
from email.message import EmailMessage
from email.utils import formataddr, make_msgid
from typing import Dict, List, Optional, Tuple

import httpx

from app.core.config import get_settings


class ChannelError(Exception):
    """The provider refused or could not be reached. The text is shown as the delivery error."""


@dataclass
class Sent:
    external_ref: str
    status: str = "sent"  # sent | failed
    error: Optional[str] = None


@dataclass
class InFile:
    file_name: str
    data: bytes
    content_type: str = "application/octet-stream"


@dataclass
class Incoming:
    """One message that arrived from outside, in the same shape for every provider."""
    channel: str                      # whatsapp | email
    sender: str                       # phone number or e-mail address
    text: str
    external_ref: str                 # the provider's message id (a repeat with the same id is ignored)
    subject: Optional[str] = None
    reply_to_ref: Optional[str] = None  # the id of our message it answers, when the provider says so
    files: List[InFile] = field(default_factory=list)
    to_address: Optional[str] = None  # the firm's number or mailbox it was sent to (finds the firm)


def digits(phone: Optional[str]) -> str:
    """'+91 98700 44444' -> '919870044444'. Matching uses the last 10 digits (Indian mobile numbers)."""
    return re.sub(r"\D", "", phone or "")


def phone_key(phone: Optional[str]) -> str:
    return digits(phone)[-10:]


def whatsapp_number(phone: str) -> str:
    d = digits(phone)
    return "91" + d if len(d) == 10 else d


# ---------------------------------------------------------------- providers
class TestProvider:
    name = "test"

    def send(self, channel: str, to: str, text: str, subject: Optional[str] = None) -> Sent:
        if "fail" in to.lower():
            return Sent(f"test-out-{uuid.uuid4().hex[:16]}", "failed", "Test channel: this address always fails")
        return Sent(f"test-out-{uuid.uuid4().hex[:16]}")


class MetaWhatsApp:
    name = "meta"

    def _cfg(self) -> Tuple[str, str, str]:
        s = get_settings()
        if not (s.whatsapp_token and s.whatsapp_phone_number_id):
            raise ChannelError("WhatsApp is not set up on the server (WHATSAPP_TOKEN, WHATSAPP_PHONE_NUMBER_ID)")
        return s.whatsapp_token.get_secret_value(), s.whatsapp_phone_number_id, s.whatsapp_api_version

    def send(self, channel: str, to: str, text: str, subject: Optional[str] = None) -> Sent:
        token, phone_id, version = self._cfg()
        body = f"*{subject}*\n{text}" if subject else text
        try:
            r = httpx.post(f"https://graph.facebook.com/{version}/{phone_id}/messages", timeout=20, headers={"Authorization": f"Bearer {token}"},
                           json={"messaging_product": "whatsapp", "to": whatsapp_number(to), "type": "text", "text": {"body": body[:4096]}})
        except httpx.HTTPError as e:
            raise ChannelError(f"WhatsApp could not be reached ({type(e).__name__})")
        if r.status_code >= 400:
            msg = (r.json().get("error") or {}).get("message", r.text[:200]) if r.headers.get("content-type", "").startswith("application/json") else r.text[:200]
            return Sent(f"meta-failed-{uuid.uuid4().hex[:12]}", "failed", f"WhatsApp: {msg}")
        return Sent(r.json()["messages"][0]["id"])

    def media(self, media_id: str) -> bytes:
        token, _, version = self._cfg()
        h = {"Authorization": f"Bearer {token}"}
        url = httpx.get(f"https://graph.facebook.com/{version}/{media_id}", headers=h, timeout=20).json()["url"]
        return httpx.get(url, headers=h, timeout=60).content

    @staticmethod
    def signature_ok(raw: bytes, header: Optional[str]) -> bool:
        secret = get_settings().whatsapp_app_secret
        if not secret or not header or not header.startswith("sha256="):
            return False
        want = hmac.new(secret.get_secret_value().encode(), raw, hashlib.sha256).hexdigest()
        return hmac.compare_digest(want, header[7:])

    def parse(self, payload: Dict) -> Tuple[List[Incoming], List[Tuple[str, str, Optional[str]]]]:
        """Webhook body -> (new messages, delivery updates (provider id, status, error))."""
        messages, statuses = [], []
        for entry in payload.get("entry", []):
            for ch in entry.get("changes", []):
                v = ch.get("value", {})
                to = (v.get("metadata") or {}).get("display_phone_number")
                for m in v.get("messages", []):
                    text, files = "", []
                    if m.get("type") == "text":
                        text = m["text"]["body"]
                    elif m.get("type") in ("document", "image"):
                        part = m[m["type"]]
                        text = part.get("caption", "")
                        ext = {"application/pdf": "pdf", "image/jpeg": "jpg", "image/png": "png"}.get(part.get("mime_type", ""), "bin")
                        files.append(InFile(part.get("filename") or f"whatsapp_{m['id'][-8:]}.{ext}", self.media(part["id"]), part.get("mime_type", "")))
                    else:
                        text = f"[{m.get('type', 'message')} received on WhatsApp]"
                    messages.append(Incoming("whatsapp", "+" + m["from"], text, m["id"], None, (m.get("context") or {}).get("id"), files, to))
                for s in v.get("statuses", []):
                    err = "; ".join(e.get("title", "") for e in s.get("errors", [])) or None
                    statuses.append((s["id"], {"sent": "sent", "delivered": "delivered", "read": "read", "failed": "failed"}.get(s.get("status"), "sent"), err))
        return messages, statuses


class Gmail:
    name = "gmail"
    API = "https://gmail.googleapis.com/gmail/v1/users/me"

    def _token(self) -> str:
        s = get_settings()
        if not (s.gmail_client_id and s.gmail_client_secret and s.gmail_refresh_token and s.gmail_sender):
            raise ChannelError("Gmail is not set up on the server (GMAIL_CLIENT_ID, GMAIL_CLIENT_SECRET, GMAIL_REFRESH_TOKEN, GMAIL_SENDER)")
        try:
            r = httpx.post("https://oauth2.googleapis.com/token", timeout=20, data={
                "client_id": s.gmail_client_id, "client_secret": s.gmail_client_secret.get_secret_value(),
                "refresh_token": s.gmail_refresh_token.get_secret_value(), "grant_type": "refresh_token"})
        except httpx.HTTPError as e:
            raise ChannelError(f"Gmail could not be reached ({type(e).__name__})")
        if r.status_code >= 400:
            raise ChannelError("Gmail refused the sign-in of the firm's mailbox")
        return r.json()["access_token"]

    def send(self, channel: str, to: str, text: str, subject: Optional[str] = None) -> Sent:
        s = get_settings()
        token = self._token()
        msg = EmailMessage()
        msg["To"], msg["From"], msg["Subject"] = to, formataddr(("AuditLens", s.gmail_sender)), subject or "Message from your CA firm"
        msg["Message-ID"] = make_msgid(domain=(s.gmail_sender or "auditlens").split("@")[-1])
        msg.set_content(text)
        raw = base64.urlsafe_b64encode(msg.as_bytes()).decode()
        r = httpx.post(f"{self.API}/messages/send", headers={"Authorization": f"Bearer {token}"}, json={"raw": raw}, timeout=30)
        if r.status_code >= 400:
            return Sent(f"gmail-failed-{uuid.uuid4().hex[:12]}", "failed", f"Gmail: {r.text[:200]}")
        return Sent(msg["Message-ID"].strip("<>"))  # replies quote this id in In-Reply-To

    def fetch_unread(self, limit: int = 50) -> List[Tuple[str, Incoming]]:
        """Unread mail in the inbox, as (Gmail id, message). The caller marks each one read after storing it."""
        import email
        from email import policy
        token = self._token()
        h = {"Authorization": f"Bearer {token}"}
        ids = httpx.get(f"{self.API}/messages", headers=h, params={"q": "in:inbox is:unread", "maxResults": limit}, timeout=30).json().get("messages", [])
        out = []
        for i in ids:
            raw = httpx.get(f"{self.API}/messages/{i['id']}", headers=h, params={"format": "raw"}, timeout=60).json()["raw"]
            m = email.message_from_bytes(base64.urlsafe_b64decode(raw), policy=policy.default)
            body = m.get_body(preferencelist=("plain", "html"))
            files = [InFile(p.get_filename(), p.get_content() if isinstance(p.get_content(), bytes) else p.get_content().encode(), p.get_content_type())
                     for p in m.iter_attachments() if p.get_filename()]
            sender = email.utils.parseaddr(m.get("From", ""))[1]
            reply = (m.get("In-Reply-To") or "").strip().strip("<>") or None
            out.append((i["id"], Incoming("email", sender, body.get_content().strip() if body else "", (m.get("Message-ID") or i["id"]).strip("<>"),
                                          m.get("Subject"), reply, files, get_settings().gmail_sender)))
        return out

    def mark_read(self, gmail_id: str) -> None:
        httpx.post(f"{self.API}/messages/{gmail_id}/modify", headers={"Authorization": f"Bearer {self._token()}"},
                   json={"removeLabelIds": ["UNREAD"]}, timeout=20)


PROVIDERS = {"test": TestProvider(), "meta": MetaWhatsApp(), "gmail": Gmail()}


def provider(name: str):
    return PROVIDERS[name]
