-- Step 1: Bootstrap schemas (optional if using Create_All_Tables.sql — it includes this)
-- If you see error 25P02, run: ROLLBACK;

CREATE EXTENSION IF NOT EXISTS pgcrypto;

CREATE SCHEMA IF NOT EXISTS core_schema;
CREATE SCHEMA IF NOT EXISTS compliance_schema;
CREATE SCHEMA IF NOT EXISTS audit_schema;
CREATE SCHEMA IF NOT EXISTS document_schema;
CREATE SCHEMA IF NOT EXISTS workflow_schema;
CREATE SCHEMA IF NOT EXISTS security_schema;
CREATE SCHEMA IF NOT EXISTS billing_schema;
CREATE SCHEMA IF NOT EXISTS notice_schema;
CREATE SCHEMA IF NOT EXISTS communication_schema;
CREATE SCHEMA IF NOT EXISTS system_schema;
