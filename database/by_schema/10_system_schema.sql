-- =====================================================================
-- 10_system_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for system_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: email_templates; Type: TABLE; Schema: system_schema; Owner: -
--

CREATE TABLE system_schema.email_templates (
    template_id uuid NOT NULL,
    tenant_id uuid,
    event_type character varying(100) NOT NULL,
    subject character varying(500) NOT NULL,
    body_html text NOT NULL,
    variables jsonb,
    is_active boolean DEFAULT true NOT NULL
);

--
-- Name: report_instances; Type: TABLE; Schema: system_schema; Owner: -
--

CREATE TABLE system_schema.report_instances (
    instance_id uuid NOT NULL,
    template_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    generated_by uuid,
    parameters jsonb,
    output_path text,
    status character varying(15) DEFAULT 'queued'::character varying NOT NULL,
    generated_at timestamp with time zone,
    document_id uuid,
    CONSTRAINT report_instances_status_check CHECK ((status IN ('queued', 'generating', 'completed', 'failed')))
);

--
-- Name: report_templates; Type: TABLE; Schema: system_schema; Owner: -
--

CREATE TABLE system_schema.report_templates (
    template_id uuid NOT NULL,
    tenant_id uuid,
    name character varying(255) NOT NULL,
    report_type character varying(50) NOT NULL,
    config jsonb DEFAULT '{}'::jsonb NOT NULL,
    is_system boolean DEFAULT false NOT NULL,
    created_by uuid
);

--
-- Name: scheduled_jobs; Type: TABLE; Schema: system_schema; Owner: -
--

CREATE TABLE system_schema.scheduled_jobs (
    job_id uuid NOT NULL,
    tenant_id uuid,
    job_type character varying(100) NOT NULL,
    cron_expression character varying(50) NOT NULL,
    last_run_at timestamp with time zone,
    next_run_at timestamp with time zone,
    status character varying(15) DEFAULT 'active'::character varying,
    config jsonb DEFAULT '{}'::jsonb,
    CONSTRAINT scheduled_jobs_status_check CHECK ((status IN ('active', 'paused', 'failed')))
);

--
-- Name: system_settings; Type: TABLE; Schema: system_schema; Owner: -
--

CREATE TABLE system_schema.system_settings (
    setting_id uuid NOT NULL,
    scope character varying(10) NOT NULL,
    tenant_id uuid,
    key character varying(200) NOT NULL,
    value jsonb NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT system_settings_scope_check CHECK ((scope IN ('global', 'firm')))
);

--
-- Name: email_templates_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.email_templates_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: report_instances_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.report_instances_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: report_templates_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.report_templates_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: scheduled_jobs_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.scheduled_jobs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: system_settings_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.system_settings_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: email_templates_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.email_templates_number OWNED BY system_schema.email_templates.template_id;

--
-- Name: report_instances_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.report_instances_number OWNED BY system_schema.report_instances.instance_id;

--
-- Name: report_templates_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.report_templates_number OWNED BY system_schema.report_templates.template_id;

--
-- Name: scheduled_jobs_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.scheduled_jobs_number OWNED BY system_schema.scheduled_jobs.job_id;

--
-- Name: system_settings_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.system_settings_number OWNED BY system_schema.system_settings.setting_id;

--
-- Name: email_templates template_id; Type: DEFAULT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.email_templates ALTER COLUMN template_id SET DEFAULT core_schema.next_id('system_schema.email_templates_number'::regclass);

--
-- Name: report_instances instance_id; Type: DEFAULT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances ALTER COLUMN instance_id SET DEFAULT core_schema.next_id('system_schema.report_instances_number'::regclass);

--
-- Name: report_templates template_id; Type: DEFAULT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_templates ALTER COLUMN template_id SET DEFAULT core_schema.next_id('system_schema.report_templates_number'::regclass);

--
-- Name: scheduled_jobs job_id; Type: DEFAULT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.scheduled_jobs ALTER COLUMN job_id SET DEFAULT core_schema.next_id('system_schema.scheduled_jobs_number'::regclass);

--
-- Name: system_settings setting_id; Type: DEFAULT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.system_settings ALTER COLUMN setting_id SET DEFAULT core_schema.next_id('system_schema.system_settings_number'::regclass);

--
-- Name: email_templates email_templates_pkey; Type: CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.email_templates
    ADD CONSTRAINT email_templates_pkey PRIMARY KEY (template_id);

--
-- Name: report_instances report_instances_pkey; Type: CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT report_instances_pkey PRIMARY KEY (instance_id);

--
-- Name: report_templates report_templates_pkey; Type: CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_templates
    ADD CONSTRAINT report_templates_pkey PRIMARY KEY (template_id);

--
-- Name: scheduled_jobs scheduled_jobs_pkey; Type: CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.scheduled_jobs
    ADD CONSTRAINT scheduled_jobs_pkey PRIMARY KEY (job_id);

--
-- Name: system_settings system_settings_pkey; Type: CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.system_settings
    ADD CONSTRAINT system_settings_pkey PRIMARY KEY (setting_id);

--
-- Name: ix_report_instances_template; Type: INDEX; Schema: system_schema; Owner: -
--

CREATE INDEX ix_report_instances_template ON system_schema.report_instances USING btree (template_id);

--
-- Name: uq_system_settings; Type: INDEX; Schema: system_schema; Owner: -
--

CREATE UNIQUE INDEX uq_system_settings ON system_schema.system_settings USING btree (scope, COALESCE(tenant_id, '00000000-0000-0000-0000-000000000000'::uuid), key);

--
-- Name: report_instances report_instances_template_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT report_instances_template_id_fkey FOREIGN KEY (template_id) REFERENCES system_schema.report_templates(template_id);

COMMIT;
