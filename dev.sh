#!/usr/bin/env bash
# One-command local dev:  ./dev.sh setup | up | down | test
# Uses the database saved in backend/.env if there is one, otherwise a private local PostgreSQL (port 55450). Needs Node, Python 3, PostgreSQL binaries.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")" && pwd)"; B="$ROOT/backend"; F="$ROOT/frontend"; RUN="$ROOT/.run"; mkdir -p "$RUN"
case "${1:-}" in
 setup)
  [ -d "$B/.venv" ] || python3 -m venv "$B/.venv"; "$B/.venv/bin/pip" -q install -r "$B/requirements.txt"
  (cd "$F" && npm install --no-audit --no-fund);;
 up)
  if grep -qE '^DATABASE_URL=.+' "$B/.env" 2>/dev/null && ! grep -q '^DATABASE_URL=.*USER:PASSWORD@HOST' "$B/.env"; then
    echo "Using the database saved in backend/.env"; OWN_DB=1
  else
    echo "Using the private local database (port 55450)"; OWN_DB=
    export DATABASE_URL=$("$B/scripts/dev_db.sh" start | sed -n 's/^DATABASE_URL=//p')
    export JWT_SECRET="${JWT_SECRET:-dev-only-secret-dev-only-secret-12345}" ENV=development
  fi
  (cd "$B" && nohup .venv/bin/uvicorn app.main:app --port 8000 >"$RUN/api.log" 2>&1 & echo $! >"$RUN/api.pid") </dev/null >/dev/null 2>&1
  sleep 3; [ -n "$OWN_DB" ] || curl -s -XPOST localhost:8000/api/v1/auth/seed-demo >/dev/null || true  # never adds demo users to your own database
  (cd "$F" && nohup npm run dev >"$RUN/web.log" 2>&1 & echo $! >"$RUN/web.pid") </dev/null >/dev/null 2>&1
  echo "App: http://localhost:5173   API docs: http://localhost:8000/docs"
  echo "Demo logins: admin@auditlens.demo / admin@123 (see frontend login page for others)";;
 down)
  stop_tree() { for c in $(pgrep -P "$1"); do stop_tree "$c"; done; kill "$1" 2>/dev/null || true; }
  for n in api web; do if [ -f "$RUN/$n.pid" ]; then stop_tree "$(cat "$RUN/$n.pid")"; rm -f "$RUN/$n.pid"; fi; done
  "$B/scripts/dev_db.sh" stop || true;;
 test) (cd "$B" && .venv/bin/python -m pytest -q);;
 *) echo "usage: $0 setup|up|down|test"; exit 1;;
esac
