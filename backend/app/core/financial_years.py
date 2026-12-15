"""The financial years of a firm (core_schema.financial_years). Years are added and closed with scripts/financial_year.py."""
from datetime import date, datetime
from typing import Any, Dict, List, Optional
from zoneinfo import ZoneInfo
from uuid import UUID

from fastapi import HTTPException, status


def today() -> date:
    """Today in India: a new financial year begins at midnight India time on 1 April."""
    return datetime.now(ZoneInfo("Asia/Kolkata")).date()


def years(conn, tenant_id: UUID) -> List[Dict[str, Any]]:
    return conn.execute("SELECT year_code AS year, status, is_current FROM core_schema.financial_years WHERE tenant_id = %s ORDER BY year_code DESC", (tenant_id,)).fetchall()


def current(conn, tenant_id: UUID) -> str:
    """The year the firm works in now, as set by the firm. Never taken from today's date."""
    y = conn.execute("SELECT year_code FROM core_schema.financial_years WHERE tenant_id = %s AND is_current", (tenant_id,)).fetchone()
    if y is None:
        raise HTTPException(status.HTTP_409_CONFLICT, "No current financial year is set for this firm (scripts/financial_year.py)")
    return y["year_code"]


def require_open(conn, tenant_id: UUID, year: Optional[str]) -> None:
    """Refuses a change in an unknown or closed year, or in a year that has not started and is not the current one. Records without a year are always open."""
    if not year:
        return
    # FOR SHARE: the year cannot be closed while this change is being saved
    y = conn.execute("SELECT status, starts_on, is_current FROM core_schema.financial_years WHERE tenant_id = %s AND year_code = %s FOR SHARE", (tenant_id, year)).fetchone()
    if y is None:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "This financial year does not exist for the firm")
    if y["status"] != "open":
        raise HTTPException(status.HTTP_409_CONFLICT, f"Financial year {year} is closed. Its documents can only be read.")
    if y["starts_on"] > today() and not y["is_current"]:  # a year made current on purpose (financial_year.py --force) is allowed
        raise HTTPException(status.HTTP_409_CONFLICT, f"Financial year {year} starts on {y['starts_on']:%d %b %Y}. Files can be added from then.")
