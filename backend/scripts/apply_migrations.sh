#!/usr/bin/env bash
# Usage: scripts/apply_migrations.sh "postgresql://user:pass@host:5432/dbname"
# Loads the baseline schema and the verified migrations into an EMPTY database. Never run against production data
# without a backup. Each file is run with ON_ERROR_STOP; the index file uses CREATE INDEX CONCURRENTLY (autocommit).
set -euo pipefail
URL="${1:?database url required}"
cd "$(dirname "$0")/../../database"
for f in 000_schemas.sql 010_baseline_tables.sql 020_core_migrations_M001-M011.sql 030_comm_docs_parquet_M013-M015.sql 040_indexes_M012_run_outside_transaction.sql 050_gst_tds_audit_M016.sql 060_file_storage_M017.sql 070_mapping_rules_M018.sql 080_article_reports_to_ca_M019.sql 090_simple_ids_M020.sql 100_checklist_notes_M021.sql 110_role_ids_M022.sql 120_financial_years_M023.sql 130_communication_M024.sql 140_platform_M025.sql 150_mfa_M026.sql; do
  echo ">> $f"; psql "$URL" -v ON_ERROR_STOP=1 -q -f "$f" >/dev/null
done
echo "done"
