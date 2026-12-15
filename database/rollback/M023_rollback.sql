-- Undo M023. Only before files were stored or moved with the new paths; afterwards restore the backup.
BEGIN;
ALTER TABLE document_schema.parquet_files DROP COLUMN financial_year, DROP COLUMN organization_id, DROP COLUMN owner_user_id;
ALTER TABLE document_schema.documents DROP CONSTRAINT fk_documents_financial_year;
ALTER TABLE core_schema.tenants DROP COLUMN storage_folder;
ALTER TABLE core_schema.users DROP COLUMN storage_folder;
ALTER TABLE core_schema.organizations DROP COLUMN storage_folder;
DROP TABLE core_schema.financial_years;
COMMIT;
