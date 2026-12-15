#!/usr/bin/env bash
# Local throw-away dev PostgreSQL (unix socket only, port 55450) inside .devdb. Usage: scripts/dev_db.sh start|stop
set -euo pipefail
PG="${PG_BIN:-/Library/PostgreSQL/18/bin}"; D="$(cd "$(dirname "$0")/.." && pwd)/.devdb"
case "${1:-}" in
 start)
  if [ ! -d "$D/data" ]; then
    mkdir -p "$D"; "$PG/initdb" -D "$D/data" -U dev --auth=trust -E UTF8 >/dev/null
    "$PG/pg_ctl" -D "$D/data" -o "-p 55450 -k $D -c listen_addresses=''" -l "$D/log" -w start >/dev/null
    "$PG/createdb" -h "$D" -p 55450 -U dev auditlens_dev
    "$(dirname "$0")/apply_migrations.sh" "postgresql://dev@/auditlens_dev?host=$D&port=55450"
  else
    "$PG/pg_ctl" -D "$D/data" -o "-p 55450 -k $D -c listen_addresses=''" -l "$D/log" -w start >/dev/null
  fi
  echo "DATABASE_URL=postgresql://dev@/auditlens_dev?host=$D&port=55450";;
 stop) "$PG/pg_ctl" -D "$D/data" -m fast stop;;
 *) echo "usage: $0 start|stop"; exit 1;;
esac
