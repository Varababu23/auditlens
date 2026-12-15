-- =====================================================================
-- M017  File storage (S3) support + reuse of unique values after delete
-- Run after 050. One transaction: any error leaves the database unchanged.
-- Stores object keys and metadata only. Never store AWS keys or presigned URLs here.
-- documents.file_path = the S3 object key (no bucket, no leading slash, not a URL).
-- =====================================================================
BEGIN;

-- ---------------------------------------------------------------------
-- 1. documents: files that belong to a client, a staff member or the firm
-- ---------------------------------------------------------------------
ALTER TABLE document_schema.documents
  ALTER COLUMN organization_id DROP NOT NULL,
  ADD COLUMN owner_scope   VARCHAR(10) NOT NULL DEFAULT 'client',
  ADD COLUMN owner_user_id UUID NULL,
  ADD COLUMN module        VARCHAR(30) NOT NULL DEFAULT 'general',
  ADD COLUMN upload_status VARCHAR(10) NOT NULL DEFAULT 'available',
  ADD COLUMN upload_error  TEXT NULL,
  ADD COLUMN purged_at     TIMESTAMPTZ NULL;

ALTER TABLE document_schema.documents
  ADD CONSTRAINT ck_documents_owner CHECK (
       (owner_scope = 'client' AND organization_id IS NOT NULL AND owner_user_id IS NULL)
    OR (owner_scope = 'staff'  AND organization_id IS NULL     AND owner_user_id IS NOT NULL)
    OR (owner_scope = 'firm'   AND organization_id IS NULL     AND owner_user_id IS NULL)),
  -- format only, so new modules need no migration
  ADD CONSTRAINT ck_documents_module CHECK (module ~ '^[a-z][a-z0-9_]*$'),
  ADD CONSTRAINT ck_documents_upload_status CHECK (upload_status IN ('pending','scanning','available','rejected','failed')),
  ADD CONSTRAINT ck_documents_size CHECK (file_size_bytes >= 0),
  ADD CONSTRAINT ck_documents_purged CHECK (purged_at IS NULL OR is_deleted OR upload_status IN ('rejected','failed')),
  ADD CONSTRAINT ck_documents_key_not_url CHECK (
       storage_bucket IS NULL OR (file_path <> '' AND file_path !~ '^/' AND file_path !~ '://' AND file_path !~* 'x-amz-')),
  ADD CONSTRAINT fk_documents_owner_user FOREIGN KEY (owner_user_id, tenant_id) REFERENCES core_schema.users (user_id, tenant_id);

COMMENT ON COLUMN document_schema.documents.file_path     IS 'S3 object key when storage_bucket is set. Never a URL.';
COMMENT ON COLUMN document_schema.documents.upload_status IS 'pending -> scanning -> available; or rejected / failed. Only available files may be downloaded.';
COMMENT ON COLUMN document_schema.documents.purged_at     IS 'When the S3 object was physically removed; the row is kept for history.';

-- an object key is never reused, even after the document is soft-deleted
DROP INDEX document_schema.uq_documents_bucket_key;
CREATE UNIQUE INDEX uq_documents_bucket_key ON document_schema.documents (storage_bucket, file_path) WHERE storage_bucket IS NOT NULL;
CREATE INDEX ix_documents_unfinished ON document_schema.documents (created_at) WHERE upload_status IN ('pending','scanning');
CREATE INDEX ix_documents_owner_user ON document_schema.documents (tenant_id, owner_user_id) WHERE owner_user_id IS NOT NULL AND is_deleted = FALSE;
CREATE INDEX ix_documents_checksum   ON document_schema.documents (tenant_id, checksum_sha256) WHERE checksum_sha256 IS NOT NULL AND is_deleted = FALSE;

-- replacing a file adds a version; each version is its own S3 object
ALTER TABLE document_schema.document_versions
  ADD COLUMN upload_status VARCHAR(10) NOT NULL DEFAULT 'available',
  ADD COLUMN purged_at     TIMESTAMPTZ NULL,
  ADD CONSTRAINT ck_docversions_upload_status CHECK (upload_status IN ('pending','scanning','available','rejected','failed')),
  ADD CONSTRAINT ck_docversions_key_not_url CHECK (
       storage_bucket IS NULL OR (file_path <> '' AND file_path !~ '^/' AND file_path !~ '://' AND file_path !~* 'x-amz-'));
CREATE UNIQUE INDEX uq_docversions_bucket_key ON document_schema.document_versions (storage_bucket, file_path) WHERE storage_bucket IS NOT NULL;

ALTER TABLE document_schema.parquet_files
  ADD CONSTRAINT ck_parquet_key_not_url CHECK (storage_key <> '' AND storage_key !~ '^/' AND storage_key !~ '://' AND storage_key !~* 'x-amz-');
ALTER TABLE communication_schema.message_attachments
  ADD CONSTRAINT ck_attachment_url_not_presigned CHECK (file_url IS NULL OR file_url !~* 'x-amz-');

-- ---------------------------------------------------------------------
-- 2. links from business records to their file (same firm enforced)
-- ---------------------------------------------------------------------
ALTER TABLE core_schema.organization_registrations ADD COLUMN document_id UUID NULL,
  ADD CONSTRAINT fk_org_registrations_document FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id);
ALTER TABLE compliance_schema.gst_registrations ADD COLUMN certificate_document_id UUID NULL,
  ADD CONSTRAINT fk_gst_registrations_certificate FOREIGN KEY (certificate_document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id);
ALTER TABLE compliance_schema.tds_configurations ADD COLUMN certificate_document_id UUID NULL,
  ADD CONSTRAINT fk_tds_configurations_certificate FOREIGN KEY (certificate_document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id);
ALTER TABLE compliance_schema.gst_filings
  ADD COLUMN import_document_id UUID NULL,
  ADD COLUMN acknowledgement_document_id UUID NULL,
  ADD CONSTRAINT fk_gst_filings_import_doc FOREIGN KEY (import_document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id),
  ADD CONSTRAINT fk_gst_filings_ack_doc FOREIGN KEY (acknowledgement_document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id);
ALTER TABLE compliance_schema.tds_returns
  ADD COLUMN fvu_document_id UUID NULL,
  ADD COLUMN acknowledgement_document_id UUID NULL,
  ADD CONSTRAINT fk_tds_returns_fvu_doc FOREIGN KEY (fvu_document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id),
  ADD CONSTRAINT fk_tds_returns_ack_doc FOREIGN KEY (acknowledgement_document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id);
ALTER TABLE document_schema.document_requests ADD COLUMN audit_engagement_id UUID NULL REFERENCES audit_schema.audit_engagements (audit_engagement_id);
ALTER TABLE system_schema.report_instances ADD COLUMN document_id UUID NULL,
  ADD CONSTRAINT fk_report_instances_document FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents (document_id, tenant_id);
-- evidence points to documents; its own copy of the path is no longer compulsory
ALTER TABLE audit_schema.audit_evidence ALTER COLUMN file_path DROP NOT NULL,
  ADD CONSTRAINT ck_audit_evidence_has_file CHECK (document_id IS NOT NULL OR file_path IS NOT NULL);
CREATE INDEX ix_document_requests_engagement ON document_schema.document_requests (audit_engagement_id) WHERE audit_engagement_id IS NOT NULL;

-- ---------------------------------------------------------------------
-- 3. deleted records no longer block reuse of their email, PAN, GSTIN ...
--    The tenant-scoped "not deleted" unique indexes (M011, M016) stay in force.
-- ---------------------------------------------------------------------
ALTER TABLE core_schema.users         DROP CONSTRAINT uq_users_email, DROP CONSTRAINT uq_users_mobile, DROP CONSTRAINT uq_users_employee_code;
CREATE UNIQUE INDEX uq_users_email_active  ON core_schema.users (lower(email)) WHERE is_deleted = FALSE;   -- login is by email only
CREATE UNIQUE INDEX uq_users_mobile_active ON core_schema.users (mobile) WHERE mobile IS NOT NULL AND is_deleted = FALSE;
ALTER TABLE core_schema.organizations DROP CONSTRAINT uq_organizations_pan_number, DROP CONSTRAINT uq_organizations_cin_number, DROP CONSTRAINT uq_organizations_llpin;
ALTER TABLE core_schema.branches      DROP CONSTRAINT uq_branches_branch_code, DROP CONSTRAINT uq_branches_gstin;
ALTER TABLE compliance_schema.gst_registrations  DROP CONSTRAINT uq_gst_registrations_gstin_number;
ALTER TABLE compliance_schema.tds_configurations DROP CONSTRAINT uq_tds_configurations_tan_number;
ALTER TABLE compliance_schema.vendors            DROP CONSTRAINT uq_vendors_vendor_code;
-- one person can be a director of several companies: DIN is unique per client, not overall
ALTER TABLE core_schema.key_management_persons   DROP CONSTRAINT uq_key_management_persons_din_number;
CREATE UNIQUE INDEX uq_kmp_org_din ON core_schema.key_management_persons (organization_id, din_number) WHERE din_number IS NOT NULL AND is_deleted = FALSE;

COMMIT;
