-- =====================================================================
-- M023  Financial years per firm (open or closed, one is current), and what the S3 folders need:
--       {Firm}_{id} / FY_2026_2027 / {role} / {Name}_{id} / ...      Layout: docs/AuditLens_S3_Storage_Plan.md, section 1
-- Run after 110. One transaction. Stop the application first, and take a backup.
-- Undo: database/rollback/M023_rollback.sql (only before files were stored or moved with the new paths)
-- =====================================================================
BEGIN;
CREATE SEQUENCE core_schema.financial_years_number;
CREATE TABLE core_schema.financial_years (
  financial_year_id uuid PRIMARY KEY DEFAULT core_schema.next_id('core_schema.financial_years_number'::regclass),
  tenant_id   uuid        NOT NULL REFERENCES core_schema.tenants (tenant_id),
  year_code   varchar(7)  NOT NULL,                       -- 2026-27
  starts_on   date        NOT NULL,
  ends_on     date        NOT NULL,
  status      varchar(6)  NOT NULL DEFAULT 'open',
  is_current  boolean     NOT NULL DEFAULT false,
  closed_at   timestamptz NULL,
  closed_by   uuid        NULL,
  created_at  timestamptz NOT NULL DEFAULT now(),
  updated_at  timestamptz NOT NULL DEFAULT now(),
  row_version integer     NOT NULL DEFAULT 1,
  CONSTRAINT uq_financial_years UNIQUE (tenant_id, year_code),
  CONSTRAINT fk_financial_years_closed_by FOREIGN KEY (closed_by, tenant_id) REFERENCES core_schema.users (user_id, tenant_id),
  CONSTRAINT ck_financial_years_code CHECK (year_code ~ '^[0-9]{4}-[0-9]{2}$'),
  CONSTRAINT ck_financial_years_dates CHECK (
        starts_on = make_date(left(year_code, 4)::int, 4, 1)
    AND ends_on   = make_date(left(year_code, 4)::int + 1, 3, 31)
    AND right(year_code, 2)::int = (left(year_code, 4)::int + 1) % 100),
  CONSTRAINT ck_financial_years_status  CHECK (status IN ('open', 'closed')),
  CONSTRAINT ck_financial_years_current CHECK (NOT is_current OR status = 'open'),
  CONSTRAINT ck_financial_years_closed  CHECK ((status = 'closed') = (closed_at IS NOT NULL)));
ALTER SEQUENCE core_schema.financial_years_number OWNED BY core_schema.financial_years.financial_year_id;
CREATE UNIQUE INDEX uq_financial_years_current ON core_schema.financial_years (tenant_id) WHERE is_current;

-- the years already used in your records; the newest one becomes the current year (2026-27)
INSERT INTO core_schema.financial_years (tenant_id, year_code, starts_on, ends_on)
SELECT DISTINCT tenant_id, y, make_date(left(y, 4)::int, 4, 1), make_date(left(y, 4)::int + 1, 3, 31) FROM (
  SELECT tenant_id, financial_year AS y FROM document_schema.documents WHERE financial_year IS NOT NULL
  UNION SELECT tenant_id, financial_year FROM audit_schema.audit_engagements
  UNION SELECT tenant_id, financial_year FROM compliance_schema.gst_filings
  UNION SELECT tenant_id, financial_year FROM compliance_schema.tds_returns) x ORDER BY 1, 2;
UPDATE core_schema.financial_years f SET is_current = true
 WHERE year_code = (SELECT max(year_code) FROM core_schema.financial_years WHERE tenant_id = f.tenant_id);

-- the folder name of a firm, person or client: set once, then it stays
ALTER TABLE core_schema.tenants       ADD COLUMN storage_folder varchar(90) NULL;
ALTER TABLE core_schema.users         ADD COLUMN storage_folder varchar(90) NULL;
ALTER TABLE core_schema.organizations ADD COLUMN storage_folder varchar(90) NULL;

ALTER TABLE document_schema.documents ADD CONSTRAINT fk_documents_financial_year
  FOREIGN KEY (tenant_id, financial_year) REFERENCES core_schema.financial_years (tenant_id, year_code);

ALTER TABLE document_schema.parquet_files
  ADD COLUMN financial_year  varchar(7) NULL,
  ADD COLUMN organization_id uuid NULL,
  ADD COLUMN owner_user_id   uuid NULL,
  ADD CONSTRAINT ck_parquet_one_owner CHECK (organization_id IS NULL OR owner_user_id IS NULL),
  ADD CONSTRAINT fk_parquet_year   FOREIGN KEY (tenant_id, financial_year)  REFERENCES core_schema.financial_years (tenant_id, year_code),
  ADD CONSTRAINT fk_parquet_client FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id),
  ADD CONSTRAINT fk_parquet_user   FOREIGN KEY (owner_user_id, tenant_id)   REFERENCES core_schema.users (user_id, tenant_id);

COMMENT ON TABLE  core_schema.financial_years IS 'The financial years of a firm. Nothing can be added, replaced or deleted in a closed year; reading always works. Managed with backend/scripts/financial_year.py';
COMMENT ON COLUMN core_schema.financial_years.is_current IS 'The year for uploads where nobody chooses one: chat files, templates, requested documents';
COMMENT ON COLUMN core_schema.tenants.storage_folder IS 'Name of the S3 folder. Set at the first upload and never changed, also when the name changes';
COMMENT ON COLUMN core_schema.users.storage_folder IS 'Name of the S3 folder. Set at the first upload and never changed, also when the name or role changes';
COMMENT ON COLUMN core_schema.organizations.storage_folder IS 'Name of the S3 folder. Set at the first upload and never changed, also when the name changes';
COMMENT ON COLUMN document_schema.parquet_files.financial_year IS 'Year of the chat messages in this file';
COMMIT;
