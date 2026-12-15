#!/usr/bin/env bash
# For developers: rebuilds database/full/AuditLens_Create_All.sql from the numbered files, after a migration is added.
# Uses its own temporary PostgreSQL, and proves that both ways give an identical database. Set PG_BIN if needed.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/../.." && pwd)"; export PATH="${PG_BIN:-/Library/PostgreSQL/18/bin}:$PATH"
T="$(mktemp -d /tmp/albuild.XXXXXX)"
trap 'pg_ctl -D "$T/data" -m fast stop >/dev/null 2>&1 || true; rm -rf "${T:?}"' EXIT
initdb -D "$T/data" -U test --auth=trust -E UTF8 >/dev/null
pg_ctl -D "$T/data" -o "-p 55463 -k $T -c listen_addresses=''" -l "$T/log" -w start >/dev/null
export PGHOST="$T" PGPORT=55463 PGUSER=test
dump() { pg_dump --schema-only --no-owner --no-privileges "$1" | grep -v restrict; }
createdb src; "$ROOT/backend/scripts/apply_migrations.sh" "postgresql://test@/src?host=$T&port=55463" >/dev/null 2>&1
dump src > "$T/src.sql"
python3 - "$T/src.sql" "$ROOT/database/full/AuditLens_Create_All.sql" "$(cd "$ROOT/database" && ls [0-9]*.sql | grep -oE 'M[0-9]{3}' | sort | tail -1)" <<'PY'
import re, sys
s, out, last = open(sys.argv[1]).read(), sys.argv[2], sys.argv[3]
s = s.replace("--\n-- PostgreSQL database dump\n--\n", "", 1).replace("--\n-- PostgreSQL database dump complete\n--\n", "")
s = re.sub(r"^-- Dumped (from|by).*\n", "", s, flags=re.M)
s = re.sub(r"^SET (statement_timeout|lock_timeout|idle_in_transaction_session_timeout|transaction_timeout|row_security|xmloption|client_encoding).*\n", "", s, flags=re.M)
s = re.sub(r"^SET (standard_conforming_strings|check_function_bodies|client_min_messages|default_tablespace|default_table_access_method)", r"SET LOCAL \1", s, flags=re.M)
s = s.replace("set_config('search_path', '', false)", "set_config('search_path', '', true)")
s = re.sub(r"^CREATE SCHEMA (\w+);", r"CREATE SCHEMA IF NOT EXISTS \1;", s, flags=re.M)
s = re.sub(r"\(\((\w+)\)::text = ANY \(\(ARRAY\[([^\]]*)\]\)::text\[\]\)\)", lambda m: "(" + m[1] + " IN (" + m[2].replace("::character varying", "") + "))", s)
s = re.sub(r"\n{3,}", "\n\n", s)
old = open(out).read()
head = old[:old.index("$guard$;") + 8]
head = re.sub(r"\d+ tables\)", f"{len(re.findall('^CREATE TABLE', s, flags=re.M))} tables)", head)
head = re.sub(r"\d+ schemas,", f"{len(re.findall('^CREATE SCHEMA', s, flags=re.M))} schemas,", head)
head = re.sub(r"M001-M\d+", f"M001-{last}", head)
open(out, "w").write(head.rstrip() + "\n\n" + s.strip() + "\n\nCOMMIT;\n")
PY
createdb dst; psql dst -v ON_ERROR_STOP=1 -q -f "$ROOT/database/full/AuditLens_Create_All.sql" >/dev/null
dump dst | diff "$T/src.sql" - && echo "Rebuilt. The one-file script and the numbered files give an identical database."
