"""Locks and unlocks portal passwords. The key lives only in backend/.env (PORTAL_SECRET_KEY), never in the database."""
from cryptography.fernet import Fernet
from fastapi import HTTPException

from app.core.config import get_settings


def encrypt(text: str) -> str:
    key = get_settings().portal_secret_key
    if key is None or not key.get_secret_value():
        raise HTTPException(503, "Portal passwords cannot be saved yet: PORTAL_SECRET_KEY is missing on the server. Leave the passwords empty, or ask your administrator to run scripts/make_portal_key.py")
    return Fernet(key.get_secret_value().encode()).encrypt(text.encode()).decode()
