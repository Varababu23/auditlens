"""PostgreSQL access. Raw SQL via psycopg3 + a connection pool (the schema has 77+ tables; no ORM)."""
from contextlib import contextmanager
from typing import Iterator, Optional

import psycopg
from psycopg.rows import dict_row
from psycopg_pool import ConnectionPool

from app.core.config import get_settings

_pool: Optional[ConnectionPool] = None


def get_pool() -> ConnectionPool:
    global _pool
    if _pool is None:
        _pool = ConnectionPool(
            get_settings().database_url,
            min_size=1,
            max_size=10,
            # The database may be on another computer that sleeps or loses the network: notice that quickly, ...
            kwargs={"row_factory": dict_row, "connect_timeout": 5, "keepalives_idle": 10, "keepalives_interval": 5, "keepalives_count": 3},
            check=ConnectionPool.check_connection,  # ... never hand out a dead connection, and connect again by itself
            timeout=12,
            reconnect_timeout=20,
            open=True,
        )
    return _pool


def close_pool() -> None:
    global _pool
    if _pool is not None:
        _pool.close()
        _pool = None


@contextmanager
def tx() -> Iterator[psycopg.Connection]:
    """One transaction: commits on normal exit, rolls back on any exception."""
    with get_pool().connection() as conn:
        yield conn
