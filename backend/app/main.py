import asyncio
import logging
import sys
from contextlib import asynccontextmanager

from fastapi import FastAPI, Request
from fastapi.encoders import jsonable_encoder
from fastapi.exceptions import RequestValidationError
from starlette.exceptions import HTTPException as StarletteHTTPException
from fastapi.middleware.cors import CORSMiddleware
from psycopg import OperationalError
from psycopg_pool import PoolTimeout

from app.core import db
from app.core.config import get_settings
from app.core.ids import NumberIdJSON, NumberIdMiddleware
from app.core.storage import jobs as storage_jobs
from app.modules.alerts.router import router as alerts_router
from app.modules.auth.router import router as auth_router
from app.modules.clients.router import router as clients_router
from app.modules.communication.router import router as comm_router, webhooks as webhooks_router
from app.modules.compliance.router import router as compliance_router
from app.modules.dashboard.router import router as dashboard_router
from app.modules.document_requests.router import router as requests_router
from app.modules.documents.router import router as documents_router
from app.modules.planner.router import router as planner_router
from app.modules.platform.router import router as platform_router
from app.modules.users.router import router as users_router
from app.modules.workcenter.router import router as workcenter_router


@asynccontextmanager
async def lifespan(_: FastAPI):
    db.get_pool()
    stop_jobs = asyncio.Event()
    jobs_task = None
    # Skip automatic background ticks under pytest so storage tests remain deterministic.
    if get_settings().storage_jobs_enabled and "pytest" not in sys.modules:
        jobs_task = asyncio.create_task(storage_jobs.scheduler_loop(stop_jobs))
    try:
        yield
    finally:
        if jobs_task is not None:
            stop_jobs.set()
            try:
                await jobs_task
            except asyncio.CancelledError:
                pass
        db.close_pool()


def create_app() -> FastAPI:
    s = get_settings()
    app = FastAPI(title="AuditLens API", version="0.1.0", lifespan=lifespan, default_response_class=NumberIdJSON)  # ids leave as numbers
    app.add_middleware(NumberIdMiddleware)  # and arrive as numbers
    app.add_middleware(CORSMiddleware, allow_origins=s.cors_list, allow_credentials=True, allow_methods=["*"], allow_headers=["*"])
    for r in (auth_router, users_router, clients_router, alerts_router, dashboard_router, comm_router, documents_router, requests_router,
              compliance_router, workcenter_router, planner_router, platform_router, webhooks_router):
        app.include_router(r, prefix="/api/v1")

    # FastAPI's own error answers also show ids as numbers
    @app.exception_handler(RequestValidationError)
    def invalid(_: Request, e: RequestValidationError):
        return NumberIdJSON({"detail": jsonable_encoder(e.errors())}, status_code=422)

    @app.exception_handler(StarletteHTTPException)
    def refused(_: Request, e: StarletteHTTPException):
        return NumberIdJSON({"detail": e.detail}, status_code=e.status_code, headers=getattr(e, "headers", None))

    @app.exception_handler(PoolTimeout)
    @app.exception_handler(OperationalError)
    def database_away(_: Request, e: Exception):
        logging.getLogger("uvicorn.error").warning("Database not reachable: %s", type(e).__name__)
        return NumberIdJSON({"detail": "The database is not answering. Check that the database computer is switched on, then try again."}, status_code=503)

    @app.get("/health")
    def health():
        with db.tx() as conn:
            conn.execute("SELECT 1")
        return {"status": "ok"}

    return app


app = create_app()
