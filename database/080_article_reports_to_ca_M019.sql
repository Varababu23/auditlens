-- =====================================================================
-- M019  Which CA an article works under
-- Run after 070. One transaction. Adds one optional column; no existing data is changed.
-- =====================================================================
BEGIN;

ALTER TABLE core_schema.users
  ADD COLUMN reports_to UUID NULL,
  ADD CONSTRAINT ck_users_reports_to_other CHECK (reports_to <> user_id),
  ADD CONSTRAINT fk_users_reports_to_same_firm FOREIGN KEY (reports_to, tenant_id) REFERENCES core_schema.users (user_id, tenant_id);
CREATE INDEX ix_users_reports_to ON core_schema.users (reports_to);
COMMENT ON COLUMN core_schema.users.reports_to IS 'For an article: the CA (admin) they work under';

COMMIT;
