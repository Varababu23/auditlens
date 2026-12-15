"""Asks for your AWS keys, checks them against the bucket, and saves them in backend/.env. Changes nothing in AWS.
Run from backend/:   .venv/bin/python scripts/setup_s3.py            (add --window on a Mac to answer in pop-up windows)
The keys are typed hidden, never printed, and saved only after AWS accepts them."""
import argparse
import getpass
import os
import re
import sys
import warnings
from pathlib import Path
from typing import Dict

warnings.filterwarnings("ignore")
sys.path[:0] = [str(Path(__file__).resolve().parent), str(Path(__file__).resolve().parents[1])]

import boto3  # noqa: E402
from botocore.config import Config  # noqa: E402
from botocore.exceptions import BotoCoreError, ClientError  # noqa: E402

import setup_database as ui  # noqa: E402
from app.core.config import get_settings  # noqa: E402
from app.core.storage.keys import ROOT  # noqa: E402

ui.DIALOG = ui.DIALOG.replace("AuditLens database setup", "AuditLens S3 setup")


def save(new: Dict[str, str]) -> None:
    """Writes a new file next to .env first, so a full disk can never damage the old one."""
    lines = ui.ENV_FILE.read_text().splitlines()
    new = dict(new)
    out = [f"{k}={new.pop(k)}" if (k := x.split("=", 1)[0].strip()) in new else x for x in lines] + [f"{k}={v}" for k, v in new.items()]
    tmp = ui.ENV_FILE.with_name(".env.new")
    with os.fdopen(os.open(tmp, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        f.write("\n".join(out) + "\n")
        f.flush()
        os.fsync(f.fileno())
    os.replace(tmp, ui.ENV_FILE)


def hidden(question: str) -> str:
    return (ui.window("password", question) if ui.WINDOW else getpass.getpass(question + "\n(hidden): ")).strip()


def main() -> int:
    p = argparse.ArgumentParser()
    saved = get_settings()
    p.add_argument("--region", default=saved.aws_region or "us-east-1")
    p.add_argument("--bucket", default=saved.aws_storage_bucket_name or "auditlens1")
    p.add_argument("--window", action="store_true")
    a = p.parse_args()
    ui.WINDOW = a.window
    if not ui.ENV_FILE.exists():
        ui.tell("backend/.env is missing. Set up the database first.")
        return 1
    note = f"Bucket: {a.bucket}\nRegion: {a.region}\n\n"
    folder = ROOT + "/"  # the keys need access to this folder only
    while True:
        key = hidden(note + "Step 1 of 2. Paste the AWS ACCESS KEY ID of your NEW key (it starts with AKIA).")
        if not re.fullmatch(r"AKIA[A-Z0-9]{16}", key):
            ui.tell("That is not an access key ID. It starts with AKIA and has 20 letters and numbers.")
            continue
        secret = hidden(note + "Step 2 of 2. Paste the AWS SECRET ACCESS KEY (40 characters).")
        if not re.fullmatch(r"[A-Za-z0-9/+=]{40}", secret):
            ui.tell("That is not a secret access key. It has 40 characters. Please start again.")
            continue
        try:
            boto3.client("s3", region_name=a.region, aws_access_key_id=key, aws_secret_access_key=secret,
                         config=Config(connect_timeout=10, read_timeout=15, retries={"max_attempts": 2})).list_objects_v2(Bucket=a.bucket, Prefix=folder, MaxKeys=1)
            break
        except ClientError as e:
            code = e.response.get("Error", {}).get("Code", "")
            why = {"InvalidAccessKeyId": "AWS does not know this access key ID. It may be deleted or switched off.", "SignatureDoesNotMatch": "The secret key does not belong to this access key ID.",
                   "AccessDenied": f"The keys work, but they are not allowed to use the folder {folder} in {a.bucket}. Paste the policy from docs/AuditLens_S3_Storage_Plan.md (section 9) for this AWS user.",
                   "NoSuchBucket": f"The bucket {a.bucket} does not exist."}.get(code, f"AWS answered: {code}")
            if not ui.yes(why + "\n\nNothing was saved. Try again?"):
                return 1
        except BotoCoreError as e:
            if not ui.yes(f"AWS could not be reached ({type(e).__name__}). Nothing was saved. Try again?"):
                return 1
    save({"AWS_REGION": a.region, "AWS_STORAGE_BUCKET_NAME": a.bucket, "AWS_ACCESS_KEY_ID": key, "AWS_SECRET_ACCESS_KEY": secret})
    ui.tell("AWS accepted the keys. They are saved in backend/.env, which only you can read. Never share them.")
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except (KeyboardInterrupt, EOFError):
        print("\nStopped. Nothing was saved.")
        sys.exit(1)
