-- =====================================================================
-- 11_platform_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for platform_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: fn_firm_infrastructure_default(); Type: FUNCTION; Schema: platform_schema; Owner: -
--

CREATE FUNCTION platform_schema.fn_firm_infrastructure_default() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF NEW.tenant_code <> 'PLATFORM' THEN
    INSERT INTO platform_schema.firm_infrastructure (tenant_id) VALUES (NEW.tenant_id) ON CONFLICT (tenant_id) DO NOTHING;
  END IF;
  RETURN NEW;
END $$;

SET LOCAL default_tablespace = '';

SET LOCAL default_table_access_method = heap;

--
-- Name: firm_infrastructure; Type: TABLE; Schema: platform_schema; Owner: -
--

CREATE TABLE platform_schema.firm_infrastructure (
    infrastructure_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    db_mode character varying(10) DEFAULT 'managed'::character varying NOT NULL,
    db_engine character varying(20),
    db_engine_version character varying(20),
    db_host character varying(255),
    db_port integer,
    db_name character varying(63),
    db_user character varying(63),
    db_secret_ref character varying(512),
    db_tls_mode character varying(15),
    db_ca_cert_ref character varying(512),
    db_status character varying(15) DEFAULT 'not_checked'::character varying NOT NULL,
    db_checked_at timestamp with time zone,
    aws_mode character varying(10) DEFAULT 'managed'::character varying NOT NULL,
    aws_account_id character varying(12),
    aws_region character varying(30),
    s3_bucket character varying(63),
    s3_prefix character varying(255),
    iam_role_arn character varying(2048),
    external_id uuid DEFAULT gen_random_uuid() NOT NULL,
    kms_key_arn character varying(2048),
    aws_status character varying(15) DEFAULT 'not_checked'::character varying NOT NULL,
    aws_checked_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_by uuid,
    CONSTRAINT ck_infra_aws_account CHECK (((aws_account_id)::text ~ '^[0-9]{12}$'::text)),
    CONSTRAINT ck_infra_aws_managed CHECK ((((aws_mode)::text = 'firm'::text) OR ((aws_account_id IS NULL) AND (s3_bucket IS NULL) AND (iam_role_arn IS NULL) AND (kms_key_arn IS NULL)))),
    CONSTRAINT ck_infra_aws_mode CHECK ((aws_mode IN ('managed', 'firm'))),
    CONSTRAINT ck_infra_aws_status CHECK ((aws_status IN ('not_checked', 'ok', 'failed', 'unavailable'))),
    CONSTRAINT ck_infra_db_engine CHECK (((db_engine)::text = 'postgresql'::text)),
    CONSTRAINT ck_infra_db_managed CHECK ((((db_mode)::text = 'firm'::text) OR ((db_host IS NULL) AND (db_port IS NULL) AND (db_name IS NULL) AND (db_user IS NULL) AND (db_secret_ref IS NULL)))),
    CONSTRAINT ck_infra_db_mode CHECK ((db_mode IN ('managed', 'firm'))),
    CONSTRAINT ck_infra_db_port CHECK (((db_port >= 1) AND (db_port <= 65535))),
    CONSTRAINT ck_infra_db_status CHECK ((db_status IN ('not_checked', 'ok', 'failed', 'unavailable'))),
    CONSTRAINT ck_infra_db_tls CHECK ((db_tls_mode IN ('require', 'verify-ca', 'verify-full'))),
    CONSTRAINT ck_infra_kms_arn CHECK (((kms_key_arn)::text ~ '^arn:aws:kms:'::text)),
    CONSTRAINT ck_infra_prefix CHECK (((s3_prefix)::text !~ '(^/|\.\.)'::text)),
    CONSTRAINT ck_infra_role_arn CHECK (((iam_role_arn)::text ~ '^arn:aws:iam::[0-9]{12}:role/.+'::text))
);

--
-- Name: infrastructure_checks; Type: TABLE; Schema: platform_schema; Owner: -
--

CREATE TABLE platform_schema.infrastructure_checks (
    check_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    target character varying(10) NOT NULL,
    check_name character varying(50) NOT NULL,
    result character varying(10) NOT NULL,
    detail text,
    checked_by uuid,
    checked_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_infra_checks_result CHECK ((result IN ('passed', 'failed', 'skipped'))),
    CONSTRAINT ck_infra_checks_target CHECK ((target IN ('database', 'aws')))
);

--
-- Name: firm_infrastructure_number; Type: SEQUENCE; Schema: platform_schema; Owner: -
--

CREATE SEQUENCE platform_schema.firm_infrastructure_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: infrastructure_checks_number; Type: SEQUENCE; Schema: platform_schema; Owner: -
--

CREATE SEQUENCE platform_schema.infrastructure_checks_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: firm_infrastructure_number; Type: SEQUENCE OWNED BY; Schema: platform_schema; Owner: -
--

ALTER SEQUENCE platform_schema.firm_infrastructure_number OWNED BY platform_schema.firm_infrastructure.infrastructure_id;

--
-- Name: infrastructure_checks_number; Type: SEQUENCE OWNED BY; Schema: platform_schema; Owner: -
--

ALTER SEQUENCE platform_schema.infrastructure_checks_number OWNED BY platform_schema.infrastructure_checks.check_id;

--
-- Name: firm_infrastructure infrastructure_id; Type: DEFAULT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure ALTER COLUMN infrastructure_id SET DEFAULT core_schema.next_id('platform_schema.firm_infrastructure_number'::regclass);

--
-- Name: infrastructure_checks check_id; Type: DEFAULT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.infrastructure_checks ALTER COLUMN check_id SET DEFAULT core_schema.next_id('platform_schema.infrastructure_checks_number'::regclass);

--
-- Name: firm_infrastructure firm_infrastructure_pkey; Type: CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure
    ADD CONSTRAINT firm_infrastructure_pkey PRIMARY KEY (infrastructure_id);

--
-- Name: infrastructure_checks infrastructure_checks_pkey; Type: CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.infrastructure_checks
    ADD CONSTRAINT infrastructure_checks_pkey PRIMARY KEY (check_id);

--
-- Name: firm_infrastructure uq_firm_infrastructure_external_id; Type: CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure
    ADD CONSTRAINT uq_firm_infrastructure_external_id UNIQUE (external_id);

--
-- Name: firm_infrastructure uq_firm_infrastructure_tenant; Type: CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure
    ADD CONSTRAINT uq_firm_infrastructure_tenant UNIQUE (tenant_id);

--
-- Name: ix_infrastructure_checks_tenant; Type: INDEX; Schema: platform_schema; Owner: -
--

CREATE INDEX ix_infrastructure_checks_tenant ON platform_schema.infrastructure_checks USING btree (tenant_id, checked_at DESC);

COMMIT;
