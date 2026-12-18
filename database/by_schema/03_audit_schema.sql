-- =====================================================================
-- 03_audit_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for audit_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: audit_clause_responses; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_clause_responses (
    response_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    clause_id uuid NOT NULL,
    response_data jsonb NOT NULL,
    response_status character varying(30) NOT NULL,
    review_comments text,
    reviewed_by uuid,
    reviewed_at timestamp with time zone,
    evidence_count integer,
    risk_level character varying(20),
    is_exception boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL
);

--
-- Name: audit_clauses; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_clauses (
    clause_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    clause_number character varying(50) NOT NULL,
    clause_title character varying(255) NOT NULL,
    clause_description text,
    audit_area character varying(100) NOT NULL,
    risk_category character varying(50),
    mandatory_flag boolean NOT NULL,
    expected_evidence text,
    assigned_to uuid,
    due_date date,
    clause_status character varying(30) NOT NULL,
    completion_percentage numeric(5,2) NOT NULL,
    remarks text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL
);

--
-- Name: audit_engagements; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_engagements (
    audit_engagement_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    engagement_id uuid NOT NULL,
    audit_code character varying(50) NOT NULL,
    audit_name character varying(255) NOT NULL,
    audit_type character varying(50) NOT NULL,
    financial_year character varying(20) NOT NULL,
    audit_period_from date NOT NULL,
    audit_period_to date NOT NULL,
    internal_audit_required boolean NOT NULL,
    statutory_audit_required boolean NOT NULL,
    tax_audit_required boolean NOT NULL,
    concurrent_audit_required boolean NOT NULL,
    previous_auditor_name character varying(255),
    last_audit_date date,
    assigned_partner_id uuid,
    assigned_manager_id uuid,
    assigned_auditor_id uuid,
    risk_level character varying(20) NOT NULL,
    risk_score numeric(5,2),
    audit_status character varying(30) NOT NULL,
    completion_percentage numeric(5,2) NOT NULL,
    review_status character varying(30) NOT NULL,
    reviewed_by uuid,
    reviewed_at timestamp with time zone,
    start_date date NOT NULL,
    target_completion_date date,
    actual_completion_date date,
    remarks text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    materiality_overall numeric(18,2),
    materiality_performance numeric(18,2),
    materiality_trivial numeric(18,2)
);

--
-- Name: audit_evidence; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_evidence (
    evidence_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    clause_id uuid,
    observation_id uuid,
    document_id uuid,
    evidence_type character varying(50) NOT NULL,
    evidence_title character varying(255) NOT NULL,
    evidence_description text,
    file_name character varying(255) NOT NULL,
    file_path text,
    file_size bigint,
    uploaded_by uuid NOT NULL,
    uploaded_at timestamp with time zone NOT NULL,
    verified_by uuid,
    verified_at timestamp with time zone,
    verification_status character varying(30) NOT NULL,
    remarks text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    CONSTRAINT ck_audit_evidence_has_file CHECK (((document_id IS NOT NULL) OR (file_path IS NOT NULL)))
);

--
-- Name: audit_observations; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_observations (
    observation_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    clause_id uuid,
    observation_number character varying(50) NOT NULL,
    observation_title character varying(255) NOT NULL,
    observation_description text NOT NULL,
    observation_type character varying(50) NOT NULL,
    severity character varying(20) NOT NULL,
    risk_rating character varying(20) NOT NULL,
    root_cause text,
    recommendation text,
    management_response text,
    target_resolution_date date,
    actual_resolution_date date,
    status character varying(30) NOT NULL,
    assigned_to uuid,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    audit_area character varying(100)
);

--
-- Name: audit_questionnaire_responses; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_questionnaire_responses (
    response_id uuid NOT NULL,
    questionnaire_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    response_value text NOT NULL,
    responded_by uuid,
    responded_at timestamp with time zone DEFAULT now(),
    documentation character varying(30),
    location character varying(100),
    remarks text
);

--
-- Name: audit_questionnaires; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_questionnaires (
    questionnaire_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    section character varying(100),
    question_text text NOT NULL,
    question_type character varying(15) NOT NULL,
    options jsonb,
    CONSTRAINT audit_questionnaires_question_type_check CHECK ((question_type IN ('yes_no', 'yes_no_na', 'text', 'multiple', 'tabular')))
);

--
-- Name: audit_risk_assessments; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_risk_assessments (
    assessment_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    area character varying(100) NOT NULL,
    inherent_risk character varying(10),
    control_risk character varying(10),
    detection_risk character varying(10),
    overall_risk character varying(10),
    remarks text,
    likelihood smallint,
    impact smallint,
    risk_score numeric(5,2),
    CONSTRAINT audit_risk_assessments_control_risk_check CHECK ((control_risk IN ('low', 'medium', 'high'))),
    CONSTRAINT audit_risk_assessments_detection_risk_check CHECK ((detection_risk IN ('low', 'medium', 'high'))),
    CONSTRAINT audit_risk_assessments_inherent_risk_check CHECK ((inherent_risk IN ('low', 'medium', 'high'))),
    CONSTRAINT audit_risk_assessments_overall_risk_check CHECK ((overall_risk IN ('low', 'medium', 'high', 'critical'))),
    CONSTRAINT ck_audit_risk_impact CHECK (((impact >= 1) AND (impact <= 5))),
    CONSTRAINT ck_audit_risk_likelihood CHECK (((likelihood >= 1) AND (likelihood <= 5)))
);

--
-- Name: audit_sign_offs; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_sign_offs (
    sign_off_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    signed_by uuid NOT NULL,
    sign_off_level character varying(30),
    signed_at timestamp with time zone DEFAULT now() NOT NULL,
    comments text
);

--
-- Name: audit_stages; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_stages (
    stage_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    stage_name character varying(100) NOT NULL,
    stage_order smallint NOT NULL,
    status character varying(15) DEFAULT 'not_started'::character varying NOT NULL,
    completed_by uuid,
    completed_at timestamp with time zone,
    notes text,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT audit_stages_status_check CHECK ((status IN ('not_started', 'in_progress', 'completed', 'na')))
);

--
-- Name: audit_templates; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_templates (
    template_id uuid NOT NULL,
    tenant_id uuid,
    template_code character varying(50) NOT NULL,
    template_name character varying(255) NOT NULL,
    audit_type character varying(50) NOT NULL,
    description text,
    clause_structure jsonb DEFAULT '{}'::jsonb NOT NULL,
    is_system boolean DEFAULT false NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: audit_working_papers; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.audit_working_papers (
    paper_id uuid NOT NULL,
    audit_engagement_id uuid NOT NULL,
    stage_id uuid,
    paper_ref character varying(50),
    title character varying(255) NOT NULL,
    description text,
    prepared_by uuid,
    reviewed_by uuid,
    status character varying(20) DEFAULT 'draft'::character varying,
    document_id uuid,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: custom_audit_clauses; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.custom_audit_clauses (
    custom_clause_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    audit_type character varying(50) NOT NULL,
    financial_year character varying(20) NOT NULL,
    clause_code character varying(50) NOT NULL,
    clause_title character varying(255) NOT NULL,
    clause_description text,
    audit_area character varying(100),
    risk_category character varying(50),
    mandatory_flag boolean NOT NULL,
    expected_evidence text,
    clause_order integer,
    status character varying(30) NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL
);

--
-- Name: organization_clause_configurations; Type: TABLE; Schema: audit_schema; Owner: -
--

CREATE TABLE audit_schema.organization_clause_configurations (
    config_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    template_id uuid NOT NULL,
    audit_type character varying(50) NOT NULL,
    financial_year character varying(20) NOT NULL,
    enabled_clauses jsonb NOT NULL,
    disabled_clauses jsonb,
    custom_clauses jsonb,
    configuration_version integer CONSTRAINT organization_clause_configuratio_configuration_version_not_null NOT NULL,
    is_active boolean NOT NULL,
    created_by uuid NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: audit_clause_responses_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_clause_responses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_clauses_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_clauses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_engagements_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_engagements_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_evidence_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_evidence_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_observations_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_observations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_questionnaire_responses_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_questionnaire_responses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_questionnaires_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_questionnaires_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_risk_assessments_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_risk_assessments_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_sign_offs_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_sign_offs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_stages_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_stages_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_templates_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_templates_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_working_papers_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_working_papers_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: custom_audit_clauses_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.custom_audit_clauses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: organization_clause_configurations_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.organization_clause_configurations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_clause_responses_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_clause_responses_number OWNED BY audit_schema.audit_clause_responses.response_id;

--
-- Name: audit_clauses_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_clauses_number OWNED BY audit_schema.audit_clauses.clause_id;

--
-- Name: audit_engagements_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_engagements_number OWNED BY audit_schema.audit_engagements.audit_engagement_id;

--
-- Name: audit_evidence_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_evidence_number OWNED BY audit_schema.audit_evidence.evidence_id;

--
-- Name: audit_observations_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_observations_number OWNED BY audit_schema.audit_observations.observation_id;

--
-- Name: audit_questionnaire_responses_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_questionnaire_responses_number OWNED BY audit_schema.audit_questionnaire_responses.response_id;

--
-- Name: audit_questionnaires_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_questionnaires_number OWNED BY audit_schema.audit_questionnaires.questionnaire_id;

--
-- Name: audit_risk_assessments_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_risk_assessments_number OWNED BY audit_schema.audit_risk_assessments.assessment_id;

--
-- Name: audit_sign_offs_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_sign_offs_number OWNED BY audit_schema.audit_sign_offs.sign_off_id;

--
-- Name: audit_stages_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_stages_number OWNED BY audit_schema.audit_stages.stage_id;

--
-- Name: audit_templates_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_templates_number OWNED BY audit_schema.audit_templates.template_id;

--
-- Name: audit_working_papers_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_working_papers_number OWNED BY audit_schema.audit_working_papers.paper_id;

--
-- Name: custom_audit_clauses_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.custom_audit_clauses_number OWNED BY audit_schema.custom_audit_clauses.custom_clause_id;

--
-- Name: organization_clause_configurations_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.organization_clause_configurations_number OWNED BY audit_schema.organization_clause_configurations.config_id;

--
-- Name: audit_clause_responses response_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses ALTER COLUMN response_id SET DEFAULT core_schema.next_id('audit_schema.audit_clause_responses_number'::regclass);

--
-- Name: audit_clauses clause_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses ALTER COLUMN clause_id SET DEFAULT core_schema.next_id('audit_schema.audit_clauses_number'::regclass);

--
-- Name: audit_engagements audit_engagement_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements ALTER COLUMN audit_engagement_id SET DEFAULT core_schema.next_id('audit_schema.audit_engagements_number'::regclass);

--
-- Name: audit_evidence evidence_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence ALTER COLUMN evidence_id SET DEFAULT core_schema.next_id('audit_schema.audit_evidence_number'::regclass);

--
-- Name: audit_observations observation_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations ALTER COLUMN observation_id SET DEFAULT core_schema.next_id('audit_schema.audit_observations_number'::regclass);

--
-- Name: audit_questionnaire_responses response_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaire_responses ALTER COLUMN response_id SET DEFAULT core_schema.next_id('audit_schema.audit_questionnaire_responses_number'::regclass);

--
-- Name: audit_questionnaires questionnaire_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaires ALTER COLUMN questionnaire_id SET DEFAULT core_schema.next_id('audit_schema.audit_questionnaires_number'::regclass);

--
-- Name: audit_risk_assessments assessment_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_risk_assessments ALTER COLUMN assessment_id SET DEFAULT core_schema.next_id('audit_schema.audit_risk_assessments_number'::regclass);

--
-- Name: audit_sign_offs sign_off_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_sign_offs ALTER COLUMN sign_off_id SET DEFAULT core_schema.next_id('audit_schema.audit_sign_offs_number'::regclass);

--
-- Name: audit_stages stage_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_stages ALTER COLUMN stage_id SET DEFAULT core_schema.next_id('audit_schema.audit_stages_number'::regclass);

--
-- Name: audit_templates template_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates ALTER COLUMN template_id SET DEFAULT core_schema.next_id('audit_schema.audit_templates_number'::regclass);

--
-- Name: audit_working_papers paper_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers ALTER COLUMN paper_id SET DEFAULT core_schema.next_id('audit_schema.audit_working_papers_number'::regclass);

--
-- Name: custom_audit_clauses custom_clause_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses ALTER COLUMN custom_clause_id SET DEFAULT core_schema.next_id('audit_schema.custom_audit_clauses_number'::regclass);

--
-- Name: organization_clause_configurations config_id; Type: DEFAULT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations ALTER COLUMN config_id SET DEFAULT core_schema.next_id('audit_schema.organization_clause_configurations_number'::regclass);

--
-- Name: audit_clause_responses audit_clause_responses_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_pkey PRIMARY KEY (response_id);

--
-- Name: audit_clauses audit_clauses_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_pkey PRIMARY KEY (clause_id);

--
-- Name: audit_engagements audit_engagements_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_pkey PRIMARY KEY (audit_engagement_id);

--
-- Name: audit_evidence audit_evidence_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_pkey PRIMARY KEY (evidence_id);

--
-- Name: audit_observations audit_observations_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_pkey PRIMARY KEY (observation_id);

--
-- Name: audit_questionnaire_responses audit_questionnaire_responses_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaire_responses
    ADD CONSTRAINT audit_questionnaire_responses_pkey PRIMARY KEY (response_id);

--
-- Name: audit_questionnaires audit_questionnaires_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaires
    ADD CONSTRAINT audit_questionnaires_pkey PRIMARY KEY (questionnaire_id);

--
-- Name: audit_risk_assessments audit_risk_assessments_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_risk_assessments
    ADD CONSTRAINT audit_risk_assessments_pkey PRIMARY KEY (assessment_id);

--
-- Name: audit_sign_offs audit_sign_offs_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_sign_offs
    ADD CONSTRAINT audit_sign_offs_pkey PRIMARY KEY (sign_off_id);

--
-- Name: audit_stages audit_stages_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_stages
    ADD CONSTRAINT audit_stages_pkey PRIMARY KEY (stage_id);

--
-- Name: audit_templates audit_templates_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates
    ADD CONSTRAINT audit_templates_pkey PRIMARY KEY (template_id);

--
-- Name: audit_working_papers audit_working_papers_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_pkey PRIMARY KEY (paper_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_pkey PRIMARY KEY (custom_clause_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_pkey; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_pkey PRIMARY KEY (config_id);

--
-- Name: audit_clauses uq_audit_clauses_owner; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT uq_audit_clauses_owner UNIQUE (clause_id, audit_engagement_id);

--
-- Name: audit_engagements uq_audit_engagements_audit_code; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT uq_audit_engagements_audit_code UNIQUE (audit_code);

--
-- Name: audit_observations uq_audit_observations_observation_number; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT uq_audit_observations_observation_number UNIQUE (observation_number);

--
-- Name: audit_observations uq_audit_observations_owner; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT uq_audit_observations_owner UNIQUE (observation_id, audit_engagement_id);

--
-- Name: audit_questionnaires uq_audit_questionnaires_owner; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaires
    ADD CONSTRAINT uq_audit_questionnaires_owner UNIQUE (questionnaire_id, audit_engagement_id);

--
-- Name: audit_stages uq_audit_stages_owner; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_stages
    ADD CONSTRAINT uq_audit_stages_owner UNIQUE (stage_id, audit_engagement_id);

--
-- Name: audit_templates uq_audit_templates_code; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates
    ADD CONSTRAINT uq_audit_templates_code UNIQUE (template_code);

--
-- Name: custom_audit_clauses uq_custom_audit_clauses_clause_code; Type: CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT uq_custom_audit_clauses_clause_code UNIQUE (clause_code);

--
-- Name: ix_audit_clause_responses_audit_engagement; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_clause_responses_audit_engagement ON audit_schema.audit_clause_responses USING btree (audit_engagement_id);

--
-- Name: ix_audit_clause_responses_clause; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_clause_responses_clause ON audit_schema.audit_clause_responses USING btree (clause_id);

--
-- Name: ix_audit_clause_responses_organization; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_clause_responses_organization ON audit_schema.audit_clause_responses USING btree (organization_id);

--
-- Name: ix_audit_eng_selector; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_eng_selector ON audit_schema.audit_engagements USING btree (tenant_id, organization_id, financial_year, audit_type) WHERE (is_deleted = false);

--
-- Name: ix_audit_engagements_engagement; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_engagements_engagement ON audit_schema.audit_engagements USING btree (engagement_id);

--
-- Name: ix_audit_evidence_clause; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_evidence_clause ON audit_schema.audit_evidence USING btree (clause_id);

--
-- Name: ix_audit_evidence_document; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_evidence_document ON audit_schema.audit_evidence USING btree (document_id);

--
-- Name: ix_audit_evidence_eng; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_evidence_eng ON audit_schema.audit_evidence USING btree (audit_engagement_id) WHERE (is_deleted = false);

--
-- Name: ix_audit_evidence_observation; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_evidence_observation ON audit_schema.audit_evidence USING btree (observation_id);

--
-- Name: ix_audit_obs_eng_status; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_obs_eng_status ON audit_schema.audit_observations USING btree (audit_engagement_id, status) WHERE (is_deleted = false);

--
-- Name: ix_audit_observations_clause; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_observations_clause ON audit_schema.audit_observations USING btree (clause_id);

--
-- Name: ix_audit_questionnaire_responses_audit_engagement; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_questionnaire_responses_audit_engagement ON audit_schema.audit_questionnaire_responses USING btree (audit_engagement_id);

--
-- Name: ix_audit_questionnaire_responses_questionnaire; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_questionnaire_responses_questionnaire ON audit_schema.audit_questionnaire_responses USING btree (questionnaire_id);

--
-- Name: ix_audit_questionnaires_audit_engagement; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_questionnaires_audit_engagement ON audit_schema.audit_questionnaires USING btree (audit_engagement_id);

--
-- Name: ix_audit_risk_eng; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_risk_eng ON audit_schema.audit_risk_assessments USING btree (audit_engagement_id);

--
-- Name: ix_audit_sign_offs_audit_engagement; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_sign_offs_audit_engagement ON audit_schema.audit_sign_offs USING btree (audit_engagement_id);

--
-- Name: ix_audit_working_papers_document; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_working_papers_document ON audit_schema.audit_working_papers USING btree (document_id);

--
-- Name: ix_audit_working_papers_stage; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_working_papers_stage ON audit_schema.audit_working_papers USING btree (stage_id);

--
-- Name: ix_audit_wp_eng; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_audit_wp_eng ON audit_schema.audit_working_papers USING btree (audit_engagement_id);

--
-- Name: ix_custom_audit_clauses_organization; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_custom_audit_clauses_organization ON audit_schema.custom_audit_clauses USING btree (organization_id);

--
-- Name: ix_organization_clause_configurations_organization; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_organization_clause_configurations_organization ON audit_schema.organization_clause_configurations USING btree (organization_id);

--
-- Name: ix_organization_clause_configurations_template; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE INDEX ix_organization_clause_configurations_template ON audit_schema.organization_clause_configurations USING btree (template_id);

--
-- Name: uq_audit_clauses_no; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE UNIQUE INDEX uq_audit_clauses_no ON audit_schema.audit_clauses USING btree (audit_engagement_id, clause_number) WHERE (is_deleted = false);

--
-- Name: uq_audit_engagements_tenant_code; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE UNIQUE INDEX uq_audit_engagements_tenant_code ON audit_schema.audit_engagements USING btree (tenant_id, audit_code) WHERE (is_deleted = false);

--
-- Name: uq_audit_observations_tenant_no; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE UNIQUE INDEX uq_audit_observations_tenant_no ON audit_schema.audit_observations USING btree (tenant_id, observation_number) WHERE (is_deleted = false);

--
-- Name: uq_audit_stages; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE UNIQUE INDEX uq_audit_stages ON audit_schema.audit_stages USING btree (audit_engagement_id, stage_name);

--
-- Name: uq_custom_audit_clauses_tenant_code; Type: INDEX; Schema: audit_schema; Owner: -
--

CREATE UNIQUE INDEX uq_custom_audit_clauses_tenant_code ON audit_schema.custom_audit_clauses USING btree (tenant_id, clause_code) WHERE (is_deleted = false);

--
-- Name: audit_clause_responses audit_clause_responses_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_clause_responses audit_clause_responses_clause_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_clause_id_fkey FOREIGN KEY (clause_id) REFERENCES audit_schema.audit_clauses(clause_id);

--
-- Name: audit_clauses audit_clauses_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_evidence audit_evidence_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_evidence audit_evidence_clause_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_clause_id_fkey FOREIGN KEY (clause_id) REFERENCES audit_schema.audit_clauses(clause_id);

--
-- Name: audit_evidence audit_evidence_observation_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_observation_id_fkey FOREIGN KEY (observation_id) REFERENCES audit_schema.audit_observations(observation_id);

--
-- Name: audit_observations audit_observations_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_observations audit_observations_clause_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_clause_id_fkey FOREIGN KEY (clause_id) REFERENCES audit_schema.audit_clauses(clause_id);

--
-- Name: audit_questionnaire_responses audit_questionnaire_responses_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaire_responses
    ADD CONSTRAINT audit_questionnaire_responses_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_questionnaire_responses audit_questionnaire_responses_questionnaire_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaire_responses
    ADD CONSTRAINT audit_questionnaire_responses_questionnaire_id_fkey FOREIGN KEY (questionnaire_id) REFERENCES audit_schema.audit_questionnaires(questionnaire_id);

--
-- Name: audit_questionnaires audit_questionnaires_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaires
    ADD CONSTRAINT audit_questionnaires_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_risk_assessments audit_risk_assessments_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_risk_assessments
    ADD CONSTRAINT audit_risk_assessments_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_sign_offs audit_sign_offs_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_sign_offs
    ADD CONSTRAINT audit_sign_offs_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_stages audit_stages_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_stages
    ADD CONSTRAINT audit_stages_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_working_papers audit_working_papers_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_working_papers audit_working_papers_stage_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_stage_id_fkey FOREIGN KEY (stage_id) REFERENCES audit_schema.audit_stages(stage_id);

--
-- Name: audit_clause_responses fk_audit_clause_responses_same_clause; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT fk_audit_clause_responses_same_clause FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses(clause_id, audit_engagement_id);

--
-- Name: audit_evidence fk_audit_evidence_same_clause; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT fk_audit_evidence_same_clause FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses(clause_id, audit_engagement_id);

--
-- Name: audit_evidence fk_audit_evidence_same_observation; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT fk_audit_evidence_same_observation FOREIGN KEY (observation_id, audit_engagement_id) REFERENCES audit_schema.audit_observations(observation_id, audit_engagement_id);

--
-- Name: audit_observations fk_audit_observations_same_clause; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT fk_audit_observations_same_clause FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses(clause_id, audit_engagement_id);

--
-- Name: audit_questionnaire_responses fk_audit_questionnaire_responses_same_question; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaire_responses
    ADD CONSTRAINT fk_audit_questionnaire_responses_same_question FOREIGN KEY (questionnaire_id, audit_engagement_id) REFERENCES audit_schema.audit_questionnaires(questionnaire_id, audit_engagement_id);

--
-- Name: audit_working_papers fk_audit_working_papers_same_stage; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT fk_audit_working_papers_same_stage FOREIGN KEY (stage_id, audit_engagement_id) REFERENCES audit_schema.audit_stages(stage_id, audit_engagement_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_template_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_template_id_fkey FOREIGN KEY (template_id) REFERENCES audit_schema.audit_templates(template_id);

COMMIT;
