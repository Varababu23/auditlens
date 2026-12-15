"""Creates the key that locks portal passwords, once, in backend/.env. The key is never printed.
Keep a copy of .env in a safe place: without this key, saved portal passwords cannot be read again."""
import os
from pathlib import Path

from cryptography.fernet import Fernet

ENV = Path(__file__).resolve().parents[1] / ".env"


def main() -> None:
    lines = ENV.read_text().splitlines()
    if any(l.startswith("PORTAL_SECRET_KEY=") and l.split("=", 1)[1].strip() for l in lines):
        print("The key already exists. Nothing changed.")
        return
    lines = [l for l in lines if not l.startswith("PORTAL_SECRET_KEY=")] + ["PORTAL_SECRET_KEY=" + Fernet.generate_key().decode()]
    new = ENV.with_name(".env.new")  # written next to the old file first, so a full disk cannot damage it
    with os.fdopen(os.open(new, os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600), "w") as f:
        f.write("\n".join(lines) + "\n")
    os.replace(new, ENV)
    print("Key created in backend/.env")


if __name__ == "__main__":
    main()
