-- =====================================================================
-- 09_security_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for security_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: activity_logs; Type: TABLE; Schema: security_schema; Owner: -
--

CREATE TABLE security_schema.activity_logs (
    activity_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid,
    entity_type character varying(50) NOT NULL,
    entity_id uuid NOT NULL,
    action character varying(20) NOT NULL,
    old_values jsonb,
    new_values jsonb,
    ip_address inet,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT activity_logs_action_check CHECK ((action IN ('create', 'update', 'delete', 'view', 'status_change')))
);

--
-- Name: audit_logs; Type: TABLE; Schema: security_schema; Owner: -
--

CREATE TABLE security_schema.audit_logs (
    audit_log_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid,
    entity_name character varying(100) NOT NULL,
    entity_id uuid,
    action_type character varying(50) NOT NULL,
    old_value jsonb,
    new_value jsonb,
    ip_address inet,
    device_info text,
    browser_info text,
    request_id character varying(100),
    action_timestamp timestamp with time zone NOT NULL,
    status character varying(30) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: activity_logs_number; Type: SEQUENCE; Schema: security_schema; Owner: -
--

CREATE SEQUENCE security_schema.activity_logs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_logs_number; Type: SEQUENCE; Schema: security_schema; Owner: -
--

CREATE SEQUENCE security_schema.audit_logs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: activity_logs_number; Type: SEQUENCE OWNED BY; Schema: security_schema; Owner: -
--

ALTER SEQUENCE security_schema.activity_logs_number OWNED BY security_schema.activity_logs.activity_id;

--
-- Name: audit_logs_number; Type: SEQUENCE OWNED BY; Schema: security_schema; Owner: -
--

ALTER SEQUENCE security_schema.audit_logs_number OWNED BY security_schema.audit_logs.audit_log_id;

--
-- Name: activity_logs activity_id; Type: DEFAULT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.activity_logs ALTER COLUMN activity_id SET DEFAULT core_schema.next_id('security_schema.activity_logs_number'::regclass);

--
-- Name: audit_logs audit_log_id; Type: DEFAULT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs ALTER COLUMN audit_log_id SET DEFAULT core_schema.next_id('security_schema.audit_logs_number'::regclass);

--
-- Name: activity_logs activity_logs_pkey; Type: CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.activity_logs
    ADD CONSTRAINT activity_logs_pkey PRIMARY KEY (activity_id);

--
-- Name: audit_logs audit_logs_pkey; Type: CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_pkey PRIMARY KEY (audit_log_id);

--
-- Name: ix_activity_entity; Type: INDEX; Schema: security_schema; Owner: -
--

CREATE INDEX ix_activity_entity ON security_schema.activity_logs USING btree (entity_type, entity_id, created_at DESC);

COMMIT;
