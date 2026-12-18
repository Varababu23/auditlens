"""The only code that talks to AWS S3. Files stay private; browsers get short-lived links, which are never stored."""
import base64
import hashlib
from contextlib import contextmanager
from functools import lru_cache
from tempfile import SpooledTemporaryFile
from typing import Any, BinaryIO, Dict, Iterator, Optional, Tuple
from urllib.parse import quote

import boto3
from botocore.config import Config
from botocore.exceptions import BotoCoreError, ClientError

from app.core.config import get_settings

UPLOAD_LINK_SECONDS = 600
DOWNLOAD_LINK_SECONDS = 300


class StorageNotConfigured(Exception):
    """AWS_REGION / AWS_STORAGE_BUCKET_NAME are missing."""


class StorageError(Exception):
    """S3 could not be reached or refused the request."""


class KeyTaken(StorageError):
    """Another file is already stored at this key. It was not changed."""


def location() -> Tuple[str, str]:
    s = get_settings()
    if not s.aws_region or not s.aws_storage_bucket_name:
        raise StorageNotConfigured()
    return s.aws_region, s.aws_storage_bucket_name


@lru_cache
def _client():
    s = get_settings()
    region, _ = location()
    keys = {}
    if s.aws_access_key_id and s.aws_secret_access_key:
        key_id, secret = s.aws_access_key_id.get_secret_value(), s.aws_secret_access_key.get_secret_value()
        if key_id and secret:
            keys = {"aws_access_key_id": key_id, "aws_secret_access_key": secret}
    # Regional address + SigV4: newer regions such as ap-south-2 do not accept links for the global address.
    return boto3.client("s3", region_name=region, endpoint_url=s.s3_endpoint_url or None, **keys, config=Config(
        signature_version="s3v4", s3={"addressing_style": "path" if s.s3_endpoint_url else "virtual"},
        connect_timeout=5, read_timeout=30, retries={"max_attempts": 3, "mode": "standard"}))


@contextmanager
def _errors() -> Iterator[None]:
    try:
        yield
    except (ClientError, BotoCoreError) as e:
        raise StorageError(type(e).__name__) from e


def _code(e: ClientError) -> str:
    return str(e.response.get("Error", {}).get("Code", ""))


def upload_link(key: str, content_type: str, max_bytes: int) -> Dict[str, Any]:
    """Form-post link: S3 itself refuses another key, another type or a larger file."""
    with _errors():
        post = _client().generate_presigned_post(
            location()[1], key, Fields={"Content-Type": content_type},
            Conditions=[{"Content-Type": content_type}, ["content-length-range", 1, max_bytes]],
            ExpiresIn=UPLOAD_LINK_SECONDS)
    return {"method": "POST", "url": post["url"], "fields": post["fields"], "max_bytes": max_bytes, "expires_in": UPLOAD_LINK_SECONDS}


def download_link(bucket: str, key: str, file_name: str, content_type: str) -> Dict[str, Any]:
    plain = "".join(c if c.isascii() and c.isprintable() and c not in '"\;%' else "_" for c in file_name)
    with _errors():
        url = _client().generate_presigned_url("get_object", ExpiresIn=DOWNLOAD_LINK_SECONDS, Params={
            "Bucket": bucket, "Key": key, "ResponseContentType": content_type,
            "ResponseContentDisposition": f"attachment; filename=\"{plain}\"; filename*=UTF-8''{quote(file_name, safe='')}"})
    return {"url": url, "expires_in": DOWNLOAD_LINK_SECONDS}


def files(prefix: str) -> Iterator[Tuple[str, int]]:
    """(key, size) of every file whose key starts with `prefix`."""
    with _errors():
        for page in _client().get_paginator("list_objects_v2").paginate(Bucket=location()[1], Prefix=prefix):
            for o in page.get("Contents", []):
                yield o["Key"], o["Size"]


def size_of(key: str) -> Optional[int]:
    """Size in bytes, or None when there is no such file."""
    with _errors():
        try:
            return _client().head_object(Bucket=location()[1], Key=key)["ContentLength"]
        except ClientError as e:
            if _code(e) in ("404", "NoSuchKey", "NotFound"):
                return None
            raise


@contextmanager
def fetch(key: str) -> Iterator[Tuple[BinaryIO, str]]:
    """Yields (file, sha256). Small files stay in memory; larger ones use a temporary file."""
    with SpooledTemporaryFile(max_size=5 * 1024 * 1024) as f:
        with _errors():
            obj = _client().get_object(Bucket=location()[1], Key=key)
            sha = hashlib.sha256()
            for chunk in obj["Body"].iter_chunks(1024 * 1024):
                sha.update(chunk)
                f.write(chunk)
        yield f, sha.hexdigest()


def store(key: str, f: BinaryIO, sha256: str, content_type: str) -> Optional[str]:
    """Writes exactly the checked bytes to the permanent key, so a file swapped after the check can never get through.
    S3 verifies the checksum, and refuses to write over a file that is already there. Returns the S3 version id, if versioning is on."""
    f.seek(0)
    checksum = base64.b64encode(bytes.fromhex(sha256)).decode()
    with _errors():
        try:
            return _client().put_object(Bucket=location()[1], Key=key, Body=f, ContentType=content_type, ChecksumSHA256=checksum, IfNoneMatch="*").get("VersionId")
        except ClientError as e:
            if _code(e) not in ("PreconditionFailed", "412"):
                raise
            there = _client().get_object(Bucket=location()[1], Key=key)
            sha = hashlib.sha256()
            for chunk in there["Body"].iter_chunks(1024 * 1024):
                sha.update(chunk)
            if sha.hexdigest() != sha256:
                raise KeyTaken(key) from e
            return there.get("VersionId")  # the same file: an earlier attempt was interrupted after this step


def put_incoming(key: str, data: bytes, content_type: str) -> None:
    """A file that arrived by WhatsApp or e-mail goes to the same _incoming/ place as a browser upload, then the normal check runs."""
    with _errors():
        _client().put_object(Bucket=location()[1], Key=key, Body=data, ContentType=content_type)


def discard(key: str) -> None:
    """Best effort: leftovers in incoming/ are also removed by the bucket lifecycle rule."""
    try:
        _client().delete_object(Bucket=location()[1], Key=key)
    except (ClientError, BotoCoreError):
        pass


def delete(key: str) -> None:
    """Deletes an object from S3 and raises StorageError if S3 refuses or fails."""
    with _errors():
        _client().delete_object(Bucket=location()[1], Key=key)
