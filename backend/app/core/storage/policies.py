"""What may be uploaded where, by whom, and who may see it. Anything not listed here is refused."""
import zipfile
from dataclasses import dataclass
from typing import BinaryIO, Dict, FrozenSet, List, Optional, Tuple

MB = 1024 * 1024
STAFF = frozenset({"super_admin", "admin", "article"})
ADMINS = frozenset({"super_admin", "admin"})
STAFF_AND_CLIENT = STAFF | {"client"}

# The extension decides the stored content type; what the browser claims is not trusted.
MIME: Dict[str, str] = {
    "pdf": "application/pdf",
    "png": "image/png",
    "jpg": "image/jpeg",
    "jpeg": "image/jpeg",
    "xlsx": "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet",
    "xls": "application/vnd.ms-excel",
    "docx": "application/vnd.openxmlformats-officedocument.wordprocessingml.document",
    "csv": "text/csv",
    "txt": "text/plain",
    "fvu": "text/plain",
}
SCANS = frozenset({"pdf", "png", "jpg", "jpeg"})
SHEETS = frozenset({"xlsx", "xls", "csv"})
OFFICE = SCANS | SHEETS | {"docx"}


@dataclass(frozen=True)
class Policy:
    extensions: FrozenSet[str]
    max_bytes: int
    upload_roles: FrozenSet[str] = STAFF
    view_roles: FrozenSet[str] = STAFF      # "client" here means: the client the file belongs to
    scopes: FrozenSet[str] = frozenset({"client"})
    firm_folder: str = ""                   # folder under firm_documents/ (scope "firm" only)
    year: str = "given"                     # given: as chosen, may be empty | current: the firm's current year if none is chosen | never: no year
    personal: bool = False                  # only the uploader and the owner may replace or delete it


POLICIES: Dict[Tuple[str, str], Policy] = {
    ("onboarding", "certificate"): Policy(SCANS, 25 * MB, view_roles=STAFF_AND_CLIENT, year="never"),
    ("onboarding", "bulk_import"): Policy(frozenset({"csv", "xlsx"}), 50 * MB, ADMINS, ADMINS, frozenset({"firm"}), "client_import", year="never"),
    ("tasks", "requested"): Policy(OFFICE, 50 * MB, STAFF_AND_CLIENT, STAFF_AND_CLIENT, year="current"),
    ("gst", "import"): Policy(SHEETS, 50 * MB),
    ("gst", "reconciliation"): Policy(SHEETS, 50 * MB),
    ("gst", "acknowledgement"): Policy(SCANS, 25 * MB, view_roles=STAFF_AND_CLIENT),
    ("tds", "fvu"): Policy(frozenset({"txt", "fvu"}), 10 * MB),
    ("tds", "reconciliation"): Policy(SHEETS, 50 * MB),
    ("tds", "acknowledgement"): Policy(SCANS, 25 * MB, view_roles=STAFF_AND_CLIENT),
    ("audit", "requested"): Policy(OFFICE, 50 * MB, STAFF_AND_CLIENT, STAFF_AND_CLIENT, year="current"),
    ("audit", "evidence"): Policy(OFFICE, 50 * MB),
    ("audit", "working_paper"): Policy(OFFICE, 50 * MB),
    ("notices", "response"): Policy(SCANS | {"docx"}, 25 * MB, view_roles=STAFF_AND_CLIENT),
    # No view roles: only the uploader and the people in the chat can open these.
    ("communication", "attachment"): Policy(OFFICE, 25 * MB, STAFF_AND_CLIENT, frozenset(), frozenset({"client", "staff"}), year="current"),
    ("general", "document"): Policy(OFFICE, 50 * MB, view_roles=STAFF_AND_CLIENT),
    # The firm's own library: admins maintain it, all staff may use it.
    ("templates", "document"): Policy(frozenset({"pdf", "docx"}), 25 * MB, ADMINS, STAFF, frozenset({"firm"}), "templates", year="current"),
    ("checklists", "master"): Policy(frozenset({"pdf", "xlsx"}), 25 * MB, ADMINS, STAFF, frozenset({"firm"}), "checklists", year="current"),
    # No view roles: only the owner and a super admin.
    ("staff", "document"): Policy(OFFICE, 25 * MB, view_roles=frozenset(), scopes=frozenset({"staff"})),
    # A person's photo or a client's logo: the newest one counts. There is no screen for it yet.
    ("profile", "image"): Policy(frozenset({"png", "jpg", "jpeg"}), 2 * MB, STAFF_AND_CLIENT, STAFF_AND_CLIENT, frozenset({"client", "staff"}), year="never", personal=True),
}


def viewable_by(role: str) -> List[str]:
    """`module/category` values this role may see because of its role (chat and personal files are separate)."""
    return [f"{m}/{c}" for (m, c), p in POLICIES.items() if role in p.view_roles]


def extension_of(file_name: str) -> str:
    return file_name.rsplit(".", 1)[1].lower() if "." in file_name else ""


def content_problem(ext: str, f: BinaryIO) -> Optional[str]:
    """Checks that the bytes really are the type the extension claims. Returns a reason, or None if fine."""
    f.seek(0)
    head = f.read(8192)
    if not head:
        return "The file is empty"
    mismatch = f"The contents are not a valid .{ext} file"
    if ext == "pdf":
        return None if b"%PDF-" in head[:1024] else mismatch
    if ext == "png":
        return None if head.startswith(b"\x89PNG\r\n\x1a\n") else mismatch
    if ext in ("jpg", "jpeg"):
        return None if head.startswith(b"\xff\xd8\xff") else mismatch
    if ext == "xls":
        return None if head.startswith(b"\xd0\xcf\x11\xe0\xa1\xb1\x1a\xe1") else mismatch
    if ext in ("xlsx", "docx"):
        try:
            f.seek(0)
            names = zipfile.ZipFile(f).namelist()  # reads the index only; nothing is unpacked
        except (zipfile.BadZipFile, ValueError, OSError):
            return mismatch
        if "[Content_Types].xml" not in names or not any(n.startswith("xl/" if ext == "xlsx" else "word/") for n in names):
            return mismatch
        if any(n.lower().endswith("vbaproject.bin") for n in names):
            return "Files containing macros are not allowed"
        return None
    if ext in ("csv", "txt", "fvu"):
        if head.startswith((b"\xff\xfe", b"\xfe\xff")):  # UTF-16 text, as saved by Excel
            return None
        return mismatch if b"\x00" in head or head.startswith((b"%PDF-", b"MZ", b"PK\x03\x04")) else None
    return f"Files of type .{ext} are not allowed"
