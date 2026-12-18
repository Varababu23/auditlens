-- =====================================================================
-- 00_extensions_and_schemas.sql
-- Creates pgcrypto extension and all 11 AuditLens schemas.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: audit_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS audit_schema;

--
-- Name: billing_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS billing_schema;

--
-- Name: communication_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS communication_schema;

--
-- Name: compliance_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS compliance_schema;

--
-- Name: core_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS core_schema;

--
-- Name: document_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS document_schema;

--
-- Name: notice_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS notice_schema;

--
-- Name: platform_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS platform_schema;

--
-- Name: SCHEMA platform_schema; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON SCHEMA platform_schema IS 'AuditLens control plane: how each firm is hosted (database, AWS) and the checks run on it';

--
-- Name: security_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS security_schema;

--
-- Name: system_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS system_schema;

--
-- Name: workflow_schema; Type: SCHEMA; Schema: -; Owner: -
--

CREATE SCHEMA IF NOT EXISTS workflow_schema;

--
-- Name: pgcrypto; Type: EXTENSION; Schema: -; Owner: -
--

CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;

--
-- Name: EXTENSION pgcrypto; Type: COMMENT; Schema: -; Owner: -
--

COMMENT ON EXTENSION pgcrypto IS 'cryptographic functions';

COMMIT;
