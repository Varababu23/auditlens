-- =====================================================================
-- AuditLens: complete database in ONE script (11 schemas, 111 tables)
-- Final state of the baseline + migrations M001-M026, including all
-- primary/foreign keys, checks, unique constraints, indexes and triggers.
--
-- * Run ONCE on an EMPTY PostgreSQL database (pgAdmin Query Tool or psql).
-- * Everything is one transaction: any error leaves the database unchanged.
-- * It drops nothing, and stops if AuditLens tables already exist.
-- * Creates structure only: no roles, firms, users or other data.
-- * Generated file: do not also run the numbered files in ../
-- =====================================================================

BEGIN;

DO $guard$
DECLARE n integer;
BEGIN
  SELECT count(*) INTO n FROM pg_catalog.pg_tables
   WHERE schemaname IN ('core_schema','compliance_schema','audit_schema','document_schema','workflow_schema',
                        'security_schema','billing_schema','notice_schema','communication_schema','system_schema');
  IF n > 0 THEN
    RAISE EXCEPTION 'AuditLens tables already exist in this database (% found). Nothing was changed. Use an empty database.', n;
  END IF;
END
$guard$;

SET LOCAL standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', true);
SET LOCAL check_function_bodies = false;
SET LOCAL client_min_messages = warning;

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

--
-- Name: fn_participants_max_two(); Type: FUNCTION; Schema: communication_schema; Owner: -
--

CREATE FUNCTION communication_schema.fn_participants_max_two() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM communication_schema.conversations c WHERE c.conversation_id = NEW.conversation_id AND NOT c.is_group AND c.channel IN ('internal', 'portal'))
     AND (SELECT count(*) FROM communication_schema.conversation_participants WHERE conversation_id = NEW.conversation_id) >= 2 THEN
    RAISE EXCEPTION 'conversation % already has two participants (a one-to-one chat)', NEW.conversation_id;
  END IF;
  RETURN NEW;
END $$;

--
-- Name: fn_tenant_status_sync(); Type: FUNCTION; Schema: core_schema; Owner: -
--

CREATE FUNCTION core_schema.fn_tenant_status_sync() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF TG_OP = 'INSERT' THEN
    IF NOT NEW.is_active AND NEW.status = 'active' THEN NEW.status := 'suspended'; END IF;
    NEW.is_active := NEW.status IN ('active', 'connection_unavailable');
  ELSIF NEW.status IS DISTINCT FROM OLD.status THEN
    NEW.is_active := NEW.status IN ('active', 'connection_unavailable');
  ELSIF NEW.is_active IS DISTINCT FROM OLD.is_active THEN
    NEW.status := CASE WHEN NEW.is_active THEN 'active' ELSE 'suspended' END;
  END IF;
  RETURN NEW;
END $$;

--
-- Name: give_role_id(); Type: FUNCTION; Schema: core_schema; Owner: -
--

CREATE FUNCTION core_schema.give_role_id() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF TG_OP = 'UPDATE' THEN
    IF NEW.role_id = OLD.role_id THEN
      NEW.employee_code := OLD.employee_code;  -- it cannot be changed by hand
      RETURN NEW;
    END IF;
  END IF;
  UPDATE core_schema.roles SET last_user_number = last_user_number + 1 WHERE role_id = NEW.role_id
    RETURNING left(role_code, 3) || '_' || lpad(last_user_number::text, GREATEST(3, length(last_user_number::text)), '0') INTO NEW.employee_code;
  RETURN NEW;
END $$;

--
-- Name: next_id(regclass); Type: FUNCTION; Schema: core_schema; Owner: -
--

CREATE FUNCTION core_schema.next_id(counter regclass) RETURNS uuid
    LANGUAGE sql
    AS $$ SELECT ('00000000-0000-0000-0000-' || lpad(nextval(counter)::text, 12, '0'))::uuid $$;

--
-- Name: FUNCTION next_id(counter regclass); Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON FUNCTION core_schema.next_id(counter regclass) IS 'Next simple id of a table: 1, 2, 3 ... written as a uuid';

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
-- Name: audit_clause_responses_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_clause_responses_number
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
-- Name: audit_clauses_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_clauses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_clauses_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_clauses_number OWNED BY audit_schema.audit_clauses.clause_id;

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
-- Name: audit_engagements_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_engagements_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_engagements_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_engagements_number OWNED BY audit_schema.audit_engagements.audit_engagement_id;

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
-- Name: audit_evidence_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_evidence_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_evidence_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_evidence_number OWNED BY audit_schema.audit_evidence.evidence_id;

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
-- Name: audit_observations_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_observations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_observations_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_observations_number OWNED BY audit_schema.audit_observations.observation_id;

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
-- Name: audit_questionnaire_responses_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_questionnaire_responses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_questionnaire_responses_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_questionnaire_responses_number OWNED BY audit_schema.audit_questionnaire_responses.response_id;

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
-- Name: audit_questionnaires_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_questionnaires_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_questionnaires_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_questionnaires_number OWNED BY audit_schema.audit_questionnaires.questionnaire_id;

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
-- Name: audit_risk_assessments_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_risk_assessments_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_risk_assessments_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_risk_assessments_number OWNED BY audit_schema.audit_risk_assessments.assessment_id;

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
-- Name: audit_sign_offs_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_sign_offs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_sign_offs_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_sign_offs_number OWNED BY audit_schema.audit_sign_offs.sign_off_id;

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
-- Name: audit_stages_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_stages_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_stages_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_stages_number OWNED BY audit_schema.audit_stages.stage_id;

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
-- Name: audit_templates_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_templates_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_templates_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_templates_number OWNED BY audit_schema.audit_templates.template_id;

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
-- Name: audit_working_papers_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.audit_working_papers_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_working_papers_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.audit_working_papers_number OWNED BY audit_schema.audit_working_papers.paper_id;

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
-- Name: custom_audit_clauses_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.custom_audit_clauses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: custom_audit_clauses_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.custom_audit_clauses_number OWNED BY audit_schema.custom_audit_clauses.custom_clause_id;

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
-- Name: organization_clause_configurations_number; Type: SEQUENCE; Schema: audit_schema; Owner: -
--

CREATE SEQUENCE audit_schema.organization_clause_configurations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: organization_clause_configurations_number; Type: SEQUENCE OWNED BY; Schema: audit_schema; Owner: -
--

ALTER SEQUENCE audit_schema.organization_clause_configurations_number OWNED BY audit_schema.organization_clause_configurations.config_id;

--
-- Name: pan_ledger; Type: TABLE; Schema: billing_schema; Owner: -
--

CREATE TABLE billing_schema.pan_ledger (
    ledger_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    pan character(10) NOT NULL,
    status character varying(10) NOT NULL,
    organization_id uuid,
    reserved_at timestamp with time zone DEFAULT now() NOT NULL,
    expires_at timestamp with time zone,
    confirmed_at timestamp with time zone,
    released_at timestamp with time zone,
    release_reason character varying(255),
    reserved_by uuid,
    CONSTRAINT ck_pan_ledger_active CHECK ((((status)::text <> 'active'::text) OR ((organization_id IS NOT NULL) AND (confirmed_at IS NOT NULL)))),
    CONSTRAINT ck_pan_ledger_pan CHECK ((pan ~ '^[A-Z]{5}[0-9]{4}[A-Z]$'::text)),
    CONSTRAINT ck_pan_ledger_released CHECK ((((status)::text <> 'released'::text) OR (released_at IS NOT NULL))),
    CONSTRAINT ck_pan_ledger_reserved CHECK ((((status)::text <> 'reserved'::text) OR (expires_at IS NOT NULL))),
    CONSTRAINT ck_pan_ledger_status CHECK ((status IN ('reserved', 'active', 'released')))
);

--
-- Name: pan_ledger_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.pan_ledger_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: pan_ledger_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.pan_ledger_number OWNED BY billing_schema.pan_ledger.ledger_id;

--
-- Name: payments; Type: TABLE; Schema: billing_schema; Owner: -
--

CREATE TABLE billing_schema.payments (
    payment_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    invoice_id uuid NOT NULL,
    amount numeric(18,2) NOT NULL,
    currency_code character varying(10) DEFAULT 'INR'::character varying NOT NULL,
    paid_on date NOT NULL,
    mode character varying(20) NOT NULL,
    reference character varying(100),
    status character varying(10) DEFAULT 'received'::character varying NOT NULL,
    note text,
    recorded_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_payments_amount CHECK ((amount > (0)::numeric)),
    CONSTRAINT ck_payments_mode CHECK ((mode IN ('bank_transfer', 'upi', 'cheque', 'card', 'cash', 'other'))),
    CONSTRAINT ck_payments_status CHECK ((status IN ('received', 'failed', 'refunded')))
);

--
-- Name: payments_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.payments_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: payments_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.payments_number OWNED BY billing_schema.payments.payment_id;

--
-- Name: subscription_history; Type: TABLE; Schema: billing_schema; Owner: -
--

CREATE TABLE billing_schema.subscription_history (
    history_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    subscription_id uuid NOT NULL,
    change_type character varying(20) NOT NULL,
    before_value jsonb,
    after_value jsonb,
    note text,
    changed_by uuid,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_subscription_history_type CHECK ((change_type IN ('created', 'backfilled', 'plan_changed', 'capacity_changed', 'renewed', 'status_changed', 'dates_changed')))
);

--
-- Name: subscription_history_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.subscription_history_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: subscription_history_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.subscription_history_number OWNED BY billing_schema.subscription_history.history_id;

--
-- Name: subscription_invoices; Type: TABLE; Schema: billing_schema; Owner: -
--

CREATE TABLE billing_schema.subscription_invoices (
    invoice_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    subscription_id uuid NOT NULL,
    invoice_no character varying(50) NOT NULL,
    amount numeric(10,2) NOT NULL,
    status character varying(10) DEFAULT 'unpaid'::character varying NOT NULL,
    due_date date NOT NULL,
    paid_at timestamp with time zone,
    CONSTRAINT subscription_invoices_status_check CHECK ((status IN ('paid', 'unpaid', 'overdue')))
);

--
-- Name: subscription_invoices_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.subscription_invoices_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: subscription_invoices_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.subscription_invoices_number OWNED BY billing_schema.subscription_invoices.invoice_id;

--
-- Name: subscription_plans; Type: TABLE; Schema: billing_schema; Owner: -
--

CREATE TABLE billing_schema.subscription_plans (
    plan_id uuid NOT NULL,
    name character varying(100) NOT NULL,
    billing_cycle character varying(10) NOT NULL,
    max_clients integer,
    max_users integer,
    features jsonb DEFAULT '{}'::jsonb NOT NULL,
    price numeric(10,2) NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    plan_code character varying(30) NOT NULL,
    currency_code character varying(10) DEFAULT 'INR'::character varying NOT NULL,
    tax_percent numeric(5,2),
    trial_days integer,
    grace_days integer,
    description text,
    CONSTRAINT ck_plans_capacity CHECK (((max_clients >= 0) AND (max_users >= 0) AND (price >= (0)::numeric))),
    CONSTRAINT ck_plans_grace CHECK ((grace_days >= 0)),
    CONSTRAINT ck_plans_tax CHECK (((tax_percent >= (0)::numeric) AND (tax_percent <= (100)::numeric))),
    CONSTRAINT ck_plans_trial CHECK ((trial_days >= 0)),
    CONSTRAINT subscription_plans_billing_cycle_check CHECK ((billing_cycle IN ('monthly', 'annual')))
);

--
-- Name: subscription_plans_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.subscription_plans_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: subscription_plans_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.subscription_plans_number OWNED BY billing_schema.subscription_plans.plan_id;

--
-- Name: subscriptions; Type: TABLE; Schema: billing_schema; Owner: -
--

CREATE TABLE billing_schema.subscriptions (
    subscription_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    subscription_code character varying(50) NOT NULL,
    plan_name character varying(100) NOT NULL,
    plan_type character varying(50) NOT NULL,
    purchased_units integer NOT NULL,
    used_units integer NOT NULL,
    max_organizations integer NOT NULL,
    max_users integer NOT NULL,
    storage_limit_gb integer NOT NULL,
    billing_frequency character varying(30) NOT NULL,
    start_date date NOT NULL,
    expiry_date date NOT NULL,
    renewal_date date,
    subscription_status character varying(30) NOT NULL,
    amount_paid numeric(18,2),
    currency_code character varying(10),
    auto_renewal boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    plan_id uuid,
    extra_pan_capacity integer DEFAULT 0 NOT NULL,
    trial_ends_on date,
    grace_ends_on date,
    CONSTRAINT ck_subscriptions_capacity CHECK (((max_organizations >= 0) AND (extra_pan_capacity >= 0) AND (max_users >= 0))),
    CONSTRAINT ck_subscriptions_dates CHECK ((expiry_date >= start_date)),
    CONSTRAINT ck_subscriptions_status CHECK ((subscription_status IN ('trial', 'active', 'grace', 'expired', 'suspended', 'cancelled')))
);

--
-- Name: subscriptions_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.subscriptions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: subscriptions_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.subscriptions_number OWNED BY billing_schema.subscriptions.subscription_id;

--
-- Name: access_log; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.access_log (
    access_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    conversation_id uuid NOT NULL,
    reason text,
    opened_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: access_log_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.access_log_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: access_log_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.access_log_number OWNED BY communication_schema.access_log.access_id;

--
-- Name: channel_settings; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.channel_settings (
    channel_setting_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    channel character varying(10) NOT NULL,
    provider character varying(10) DEFAULT 'test'::character varying NOT NULL,
    is_enabled boolean DEFAULT false NOT NULL,
    sender_address character varying(255),
    auto_reminders boolean DEFAULT true NOT NULL,
    reminder_days integer DEFAULT 3 NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_channel_settings_channel CHECK ((channel IN ('whatsapp', 'email'))),
    CONSTRAINT ck_channel_settings_days CHECK (((reminder_days >= 0) AND (reminder_days <= 30))),
    CONSTRAINT ck_channel_settings_provider CHECK ((provider IN ('test', 'meta', 'gmail')))
);

--
-- Name: channel_settings_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.channel_settings_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: channel_settings_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.channel_settings_number OWNED BY communication_schema.channel_settings.channel_setting_id;

--
-- Name: conversation_participants; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.conversation_participants (
    participant_id uuid NOT NULL,
    conversation_id uuid NOT NULL,
    user_id uuid NOT NULL,
    role character varying(10) DEFAULT 'member'::character varying NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL,
    tenant_id uuid NOT NULL,
    CONSTRAINT conversation_participants_role_check CHECK ((role IN ('owner', 'member')))
);

--
-- Name: conversation_participants_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.conversation_participants_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: conversation_participants_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.conversation_participants_number OWNED BY communication_schema.conversation_participants.participant_id;

--
-- Name: conversations; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.conversations (
    conversation_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    task_id uuid,
    channel character varying(15) NOT NULL,
    title character varying(255),
    is_resolved boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    is_group boolean DEFAULT false NOT NULL,
    is_sensitive boolean DEFAULT false NOT NULL,
    status character varying(12) DEFAULT 'open'::character varying NOT NULL,
    external_address character varying(255),
    assigned_to uuid,
    audit_engagement_id uuid,
    created_by uuid,
    CONSTRAINT ck_conversations_group_internal CHECK (((NOT is_group) OR ((channel)::text = 'internal'::text))),
    CONSTRAINT ck_conversations_status CHECK ((status IN ('open', 'unassigned', 'closed'))),
    CONSTRAINT ck_conversations_unassigned CHECK ((((status)::text = 'unassigned'::text) = ((channel IN ('whatsapp', 'email')) AND (organization_id IS NULL)))),
    CONSTRAINT conversations_channel_check CHECK ((channel IN ('internal', 'whatsapp', 'email', 'sms', 'portal')))
);

--
-- Name: conversations_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.conversations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: conversations_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.conversations_number OWNED BY communication_schema.conversations.conversation_id;

--
-- Name: message_attachments; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.message_attachments (
    attachment_id uuid NOT NULL,
    message_id uuid NOT NULL,
    document_id uuid,
    file_name character varying(500),
    file_url text,
    tenant_id uuid NOT NULL,
    CONSTRAINT ck_attachment_has_target CHECK (((document_id IS NOT NULL) OR (file_name IS NOT NULL))),
    CONSTRAINT ck_attachment_url_not_presigned CHECK (((file_url IS NULL) OR (file_url !~* 'x-amz-'::text)))
);

--
-- Name: message_attachments_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.message_attachments_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: message_attachments_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.message_attachments_number OWNED BY communication_schema.message_attachments.attachment_id;

--
-- Name: messages; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.messages (
    message_id uuid NOT NULL,
    conversation_id uuid NOT NULL,
    sender_id uuid,
    content text NOT NULL,
    message_type character varying(15) DEFAULT 'text'::character varying NOT NULL,
    source character varying(15) DEFAULT 'internal'::character varying NOT NULL,
    sent_at timestamp with time zone DEFAULT now() NOT NULL,
    is_read boolean DEFAULT false NOT NULL,
    subject character varying(500),
    external_ref character varying(255),
    read_at timestamp with time zone,
    tenant_id uuid NOT NULL,
    direction character varying(8) DEFAULT 'internal'::character varying NOT NULL,
    purpose character varying(20),
    delivery_status character varying(10),
    delivery_error text,
    delivery_updated_at timestamp with time zone,
    document_request_id uuid,
    external_address character varying(255),
    CONSTRAINT ck_messages_delivery CHECK ((delivery_status IN ('queued', 'sent', 'delivered', 'read', 'failed', 'received'))),
    CONSTRAINT ck_messages_direction CHECK ((direction IN ('internal', 'in', 'out'))),
    CONSTRAINT ck_messages_direction_source CHECK ((((direction)::text = 'internal'::text) = ((source)::text = 'internal'::text))),
    CONSTRAINT ck_messages_purpose CHECK ((purpose IN ('message', 'document_request', 'reminder', 'overdue', 'query', 'query_reply', 'update'))),
    CONSTRAINT ck_messages_read_at_needs_read CHECK (((read_at IS NULL) OR is_read)),
    CONSTRAINT messages_message_type_check CHECK ((message_type IN ('text', 'document', 'system'))),
    CONSTRAINT messages_source_check CHECK ((source IN ('internal', 'whatsapp', 'email', 'portal')))
);

--
-- Name: messages_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.messages_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: messages_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.messages_number OWNED BY communication_schema.messages.message_id;

--
-- Name: reminder_log; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.reminder_log (
    request_id uuid NOT NULL,
    kind character varying(8) NOT NULL,
    sent_on date NOT NULL,
    message_id uuid,
    CONSTRAINT ck_reminder_log_kind CHECK ((kind IN ('reminder', 'overdue')))
);

--
-- Name: compliance_master; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.compliance_master (
    master_id uuid NOT NULL,
    master_type character varying(100) NOT NULL,
    master_category character varying(100),
    master_code character varying(100) NOT NULL,
    master_name character varying(255) NOT NULL,
    description text,
    parent_master_code character varying(100),
    gst_rate numeric(5,2),
    display_order integer,
    effective_from date,
    effective_to date,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: compliance_master_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.compliance_master_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: compliance_master_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.compliance_master_number OWNED BY compliance_schema.compliance_master.master_id;

--
-- Name: gst_challans; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_challans (
    challan_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    challan_no character varying(50),
    bsr_code character varying(7),
    deposit_date date NOT NULL,
    amount numeric(18,2) NOT NULL,
    mode character varying(10),
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT gst_challans_mode_check CHECK ((mode IN ('online', 'offline')))
);

--
-- Name: gst_challans_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_challans_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_challans_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_challans_number OWNED BY compliance_schema.gst_challans.challan_id;

--
-- Name: gst_filings; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_filings (
    filing_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    gst_registration_id uuid NOT NULL,
    return_type character varying(20) NOT NULL,
    financial_year character varying(20) NOT NULL,
    tax_period character varying(20) NOT NULL,
    due_date date NOT NULL,
    filed_date date,
    filing_status character varying(30) NOT NULL,
    acknowledgement_number character varying(100),
    taxable_turnover numeric(18,2),
    output_tax numeric(18,2),
    input_tax_credit numeric(18,2),
    net_tax_liability numeric(18,2),
    late_fee numeric(18,2),
    interest_amount numeric(18,2),
    remarks text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    preparation_mode character varying(10),
    import_document_id uuid,
    acknowledgement_document_id uuid,
    CONSTRAINT ck_gst_filings_preparation_mode CHECK ((preparation_mode IN ('nil', 'online', 'import')))
);

--
-- Name: gst_filings_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_filings_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_filings_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_filings_number OWNED BY compliance_schema.gst_filings.filing_id;

--
-- Name: gst_reconciliation_items; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_reconciliation_items (
    item_id uuid NOT NULL,
    run_id uuid NOT NULL,
    invoice_no character varying(50),
    invoice_date date,
    gstin character varying(15),
    party_name character varying(255),
    books_amount numeric(18,2),
    portal_amount numeric(18,2),
    difference numeric(18,2) GENERATED ALWAYS AS ((COALESCE(books_amount, (0)::numeric) - COALESCE(portal_amount, (0)::numeric))) STORED,
    match_status character varying(20) NOT NULL,
    remarks text,
    row_version integer DEFAULT 1 NOT NULL,
    CONSTRAINT gst_reconciliation_items_match_status_check CHECK ((match_status IN ('matched', 'partial', 'mismatched', 'missing', 'duplicate')))
);

--
-- Name: gst_reconciliation_items_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_reconciliation_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_reconciliation_items_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_reconciliation_items_number OWNED BY compliance_schema.gst_reconciliation_items.item_id;

--
-- Name: gst_registrations; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_registrations (
    gst_registration_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    gstin_number character varying(15) NOT NULL,
    gst_registration_type character varying(50) NOT NULL,
    legal_name character varying(255) NOT NULL,
    trade_name character varying(255),
    registration_date date,
    gst_filing_frequency character varying(30) NOT NULL,
    return_types jsonb,
    e_invoicing_applicable boolean NOT NULL,
    lut_applicable boolean NOT NULL,
    export_applicable boolean NOT NULL,
    reverse_charge_applicable boolean NOT NULL,
    hsn_summary_required boolean NOT NULL,
    is_sez_taxpayer boolean NOT NULL,
    gst_username character varying(255),
    encrypted_gst_password text,
    last_sync_at timestamp with time zone,
    status character varying(30) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    certificate_document_id uuid
);

--
-- Name: gst_registrations_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_registrations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_registrations_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_registrations_number OWNED BY compliance_schema.gst_registrations.gst_registration_id;

--
-- Name: gst_return_3b_entries; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_3b_entries (
    entry_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    section_code character varying(10) NOT NULL,
    line_label character varying(255) NOT NULL,
    line_order smallint DEFAULT 0 NOT NULL,
    taxable_value numeric(18,2),
    igst numeric(18,2),
    cgst numeric(18,2),
    sgst numeric(18,2),
    cess numeric(18,2),
    inter_state_value numeric(18,2),
    intra_state_value numeric(18,2),
    tax_payable numeric(18,2),
    itc_paid numeric(18,2),
    cash_paid numeric(18,2),
    additional_cash_required numeric(18,2),
    CONSTRAINT gst_return_3b_entries_section_code_check CHECK ((section_code IN ('3.1', '4', '5', '6.1')))
);

--
-- Name: gst_return_3b_entries_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_3b_entries_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_3b_entries_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_3b_entries_number OWNED BY compliance_schema.gst_return_3b_entries.entry_id;

--
-- Name: gst_return_annual_entries; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_annual_entries (
    annual_entry_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    particulars character varying(255) NOT NULL,
    line_order smallint DEFAULT 0 NOT NULL,
    books_value numeric(18,2),
    returns_value numeric(18,2)
);

--
-- Name: gst_return_annual_entries_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_annual_entries_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_annual_entries_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_annual_entries_number OWNED BY compliance_schema.gst_return_annual_entries.annual_entry_id;

--
-- Name: gst_return_b2b_invoices; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_b2b_invoices (
    invoice_line_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    invoice_no character varying(50) NOT NULL,
    invoice_date date NOT NULL,
    buyer_gstin character varying(15) NOT NULL,
    taxable_value numeric(18,2) NOT NULL,
    igst numeric(18,2) DEFAULT 0,
    cgst numeric(18,2) DEFAULT 0,
    sgst numeric(18,2) DEFAULT 0,
    cess numeric(18,2) DEFAULT 0,
    invoice_type character varying(20),
    receiver_name character varying(255),
    invoice_value numeric(18,2),
    place_of_supply character varying(2),
    rate numeric(5,2),
    CONSTRAINT gst_return_b2b_invoices_invoice_type_check CHECK ((invoice_type IN ('regular', 'debit_note', 'credit_note', 'advance', 'revised')))
);

--
-- Name: gst_return_b2b_invoices_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_b2b_invoices_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_b2b_invoices_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_b2b_invoices_number OWNED BY compliance_schema.gst_return_b2b_invoices.invoice_line_id;

--
-- Name: gst_return_b2cl_invoices; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_b2cl_invoices (
    b2cl_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    invoice_no character varying(50) NOT NULL,
    invoice_date date NOT NULL,
    invoice_value numeric(18,2) NOT NULL,
    place_of_supply character varying(2) NOT NULL,
    rate numeric(5,2) NOT NULL,
    taxable_value numeric(18,2) NOT NULL,
    igst numeric(18,2) DEFAULT 0,
    cess numeric(18,2) DEFAULT 0
);

--
-- Name: gst_return_b2cl_invoices_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_b2cl_invoices_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_b2cl_invoices_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_b2cl_invoices_number OWNED BY compliance_schema.gst_return_b2cl_invoices.b2cl_id;

--
-- Name: gst_return_b2cs_items; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_b2cs_items (
    b2cs_item_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    state_code character varying(2) NOT NULL,
    rate numeric(5,2) NOT NULL,
    taxable_value numeric(18,2) NOT NULL,
    igst numeric(18,2) DEFAULT 0,
    cgst numeric(18,2) DEFAULT 0,
    sgst numeric(18,2) DEFAULT 0,
    supply_type character varying(10),
    cess numeric(18,2) DEFAULT 0
);

--
-- Name: gst_return_b2cs_items_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_b2cs_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_b2cs_items_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_b2cs_items_number OWNED BY compliance_schema.gst_return_b2cs_items.b2cs_item_id;

--
-- Name: gst_return_credit_debit_notes; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_credit_debit_notes (
    note_line_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    is_registered boolean NOT NULL,
    buyer_gstin character varying(15),
    receiver_name character varying(255),
    ur_type character varying(30),
    note_no character varying(50) NOT NULL,
    note_date date NOT NULL,
    note_type character varying(10) NOT NULL,
    note_value numeric(18,2),
    place_of_supply character varying(2),
    rate numeric(5,2),
    taxable_value numeric(18,2) NOT NULL,
    igst numeric(18,2) DEFAULT 0,
    cgst numeric(18,2) DEFAULT 0,
    sgst numeric(18,2) DEFAULT 0,
    cess numeric(18,2) DEFAULT 0,
    CONSTRAINT gst_return_credit_debit_notes_note_type_check CHECK ((note_type IN ('credit', 'debit')))
);

--
-- Name: gst_return_credit_debit_notes_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_credit_debit_notes_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_credit_debit_notes_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_credit_debit_notes_number OWNED BY compliance_schema.gst_return_credit_debit_notes.note_line_id;

--
-- Name: gst_return_documents_issued; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_documents_issued (
    doc_issued_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    nature_of_document character varying(255) NOT NULL,
    sr_no_from character varying(50),
    sr_no_to character varying(50),
    total_issued integer DEFAULT 0 NOT NULL,
    cancelled integer DEFAULT 0 NOT NULL
);

--
-- Name: gst_return_documents_issued_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_documents_issued_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_documents_issued_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_documents_issued_number OWNED BY compliance_schema.gst_return_documents_issued.doc_issued_id;

--
-- Name: gst_return_exempt_supplies; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_exempt_supplies (
    exempt_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    description character varying(255) NOT NULL,
    nature character varying(50),
    inter_state_value numeric(18,2) DEFAULT 0,
    intra_state_value numeric(18,2) DEFAULT 0
);

--
-- Name: gst_return_exempt_supplies_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_exempt_supplies_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_exempt_supplies_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_exempt_supplies_number OWNED BY compliance_schema.gst_return_exempt_supplies.exempt_id;

--
-- Name: gst_return_hsn_summary; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_return_hsn_summary (
    hsn_summary_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    hsn_code character varying(8) NOT NULL,
    description character varying(255),
    uom character varying(10),
    total_qty numeric(18,3),
    taxable_value numeric(18,2) NOT NULL,
    igst numeric(18,2) DEFAULT 0,
    cgst numeric(18,2) DEFAULT 0,
    sgst numeric(18,2) DEFAULT 0,
    cess numeric(18,2) DEFAULT 0,
    total_value numeric(18,2),
    rate numeric(5,2)
);

--
-- Name: gst_return_hsn_summary_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_hsn_summary_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_return_hsn_summary_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_hsn_summary_number OWNED BY compliance_schema.gst_return_hsn_summary.hsn_summary_id;

--
-- Name: gst_tds_challans; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.gst_tds_challans (
    gst_tds_challan_id uuid NOT NULL,
    filing_id uuid NOT NULL,
    deductor_gstin character varying(15) NOT NULL,
    deductee_gstin character varying(15) NOT NULL,
    gross_value numeric(18,2) NOT NULL,
    tds_amount numeric(18,2) NOT NULL,
    challan_date date NOT NULL
);

--
-- Name: gst_tds_challans_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_tds_challans_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: gst_tds_challans_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_tds_challans_number OWNED BY compliance_schema.gst_tds_challans.gst_tds_challan_id;

--
-- Name: hsn_sac_master; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.hsn_sac_master (
    hsn_sac_id uuid NOT NULL,
    code_type character varying(20) NOT NULL,
    code character varying(20) NOT NULL,
    description text NOT NULL,
    short_description character varying(255),
    chapter_code character varying(10),
    chapter_name character varying(255),
    section_code character varying(10),
    section_name character varying(255),
    gst_rate numeric(5,2),
    cgst_rate numeric(5,2),
    sgst_rate numeric(5,2),
    igst_rate numeric(5,2),
    cess_rate numeric(5,2),
    reverse_charge_applicable boolean NOT NULL,
    rcm_category character varying(100),
    itc_eligible boolean NOT NULL,
    goods_or_services character varying(20) NOT NULL,
    effective_from date,
    effective_to date,
    notification_reference character varying(255),
    risk_category character varying(50),
    keywords jsonb,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: hsn_sac_master_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.hsn_sac_master_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: hsn_sac_master_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.hsn_sac_master_number OWNED BY compliance_schema.hsn_sac_master.hsn_sac_id;

--
-- Name: organization_filing_configurations; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.organization_filing_configurations (
    filing_configuration_id uuid CONSTRAINT organization_filing_configurat_filing_configuration_id_not_null NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    compliance_type character varying(100) NOT NULL,
    return_type character varying(100),
    registration_type character varying(100),
    filing_frequency character varying(50) NOT NULL,
    default_reviewer_user_id uuid,
    default_approver_user_id uuid,
    applicable_from date NOT NULL,
    applicable_to date,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: organization_filing_configurations_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.organization_filing_configurations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: organization_filing_configurations_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.organization_filing_configurations_number OWNED BY compliance_schema.organization_filing_configurations.filing_configuration_id;

--
-- Name: portal_credentials; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.portal_credentials (
    credential_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    portal_type character varying(100) NOT NULL,
    portal_username character varying(255) NOT NULL,
    encrypted_password text NOT NULL,
    encryption_key_reference character varying(255),
    registered_mobile character varying(20),
    registered_email character varying(255),
    otp_required boolean NOT NULL,
    last_verified_at timestamp with time zone,
    credential_status character varying(30) NOT NULL,
    remarks text,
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
-- Name: portal_credentials_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.portal_credentials_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: portal_credentials_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.portal_credentials_number OWNED BY compliance_schema.portal_credentials.credential_id;

--
-- Name: reconciliation_runs; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.reconciliation_runs (
    run_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    module character varying(5) NOT NULL,
    recon_type character varying(50) NOT NULL,
    financial_year character varying(20),
    period_from character varying(20),
    period_to character varying(20),
    source_document_id_a uuid,
    source_document_id_b uuid,
    status character varying(20) DEFAULT 'draft'::character varying NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT reconciliation_runs_module_check CHECK ((module IN ('gst', 'tds')))
);

--
-- Name: reconciliation_runs_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.reconciliation_runs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: reconciliation_runs_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.reconciliation_runs_number OWNED BY compliance_schema.reconciliation_runs.run_id;

--
-- Name: tds_challans; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.tds_challans (
    tds_challan_id uuid NOT NULL,
    tds_return_id uuid NOT NULL,
    bsr_code character varying(7) NOT NULL,
    challan_date date NOT NULL,
    challan_no character varying(5),
    deposit_amount numeric(18,2) NOT NULL,
    tds_amount numeric(18,2) NOT NULL,
    interest numeric(18,2) DEFAULT 0,
    late_fee numeric(18,2) DEFAULT 0,
    payment_mode character varying(10),
    minor_head character varying(3),
    CONSTRAINT tds_challans_payment_mode_check CHECK ((payment_mode IN ('online', 'offline')))
);

--
-- Name: tds_challans_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_challans_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tds_challans_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_challans_number OWNED BY compliance_schema.tds_challans.tds_challan_id;

--
-- Name: tds_configurations; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.tds_configurations (
    tds_configuration_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    tan_number character varying(20) NOT NULL,
    tan_registration_date date,
    salary_tds_applicable boolean NOT NULL,
    vendor_tds_applicable boolean NOT NULL,
    contractor_tds_applicable boolean NOT NULL,
    tds_filing_frequency character varying(30) NOT NULL,
    payroll_integration boolean NOT NULL,
    rule_configuration jsonb,
    last_filing_date date,
    next_due_date date,
    status character varying(30) NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    certificate_document_id uuid
);

--
-- Name: tds_configurations_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_configurations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tds_configurations_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_configurations_number OWNED BY compliance_schema.tds_configurations.tds_configuration_id;

--
-- Name: tds_deductee_details; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.tds_deductee_details (
    deductee_id uuid NOT NULL,
    tds_return_id uuid NOT NULL,
    tds_challan_id uuid,
    deductee_name character varying(255) NOT NULL,
    pan character varying(10),
    amount_paid numeric(18,2) NOT NULL,
    tds_deducted numeric(18,2) NOT NULL,
    tds_rate numeric(5,2),
    section_code character varying(10),
    remarks character varying(300)
);

--
-- Name: tds_deductee_details_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_deductee_details_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tds_deductee_details_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_deductee_details_number OWNED BY compliance_schema.tds_deductee_details.deductee_id;

--
-- Name: tds_reconciliation_items; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.tds_reconciliation_items (
    item_id uuid NOT NULL,
    run_id uuid NOT NULL,
    voucher_no character varying(100),
    voucher_date date,
    pan character varying(10),
    party_name character varying(255),
    amount_paid numeric(18,2),
    tds_books numeric(18,2),
    tds_challan numeric(18,2),
    tds_ais numeric(18,2),
    match_status character varying(20) NOT NULL,
    remarks text,
    row_version integer DEFAULT 1 NOT NULL,
    CONSTRAINT tds_reconciliation_items_match_status_check CHECK ((match_status IN ('matched', 'partial', 'mismatched', 'missing', 'duplicate')))
);

--
-- Name: tds_reconciliation_items_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_reconciliation_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tds_reconciliation_items_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_reconciliation_items_number OWNED BY compliance_schema.tds_reconciliation_items.item_id;

--
-- Name: tds_returns; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.tds_returns (
    tds_return_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    tan character varying(10) NOT NULL,
    form_type character varying(5) NOT NULL,
    quarter character varying(6) NOT NULL,
    financial_year character varying(7) NOT NULL,
    status character varying(20) DEFAULT 'draft'::character varying NOT NULL,
    filing_date date,
    ack_no character varying(50),
    assigned_to uuid,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    tds_configuration_id uuid,
    fvu_document_id uuid,
    acknowledgement_document_id uuid,
    CONSTRAINT tds_returns_form_type_check CHECK ((form_type IN ('24Q', '26Q', '27Q', '27EQ'))),
    CONSTRAINT tds_returns_status_check CHECK ((status IN ('draft', 'in_review', 'submitted', 'filed')))
);

--
-- Name: tds_returns_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_returns_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tds_returns_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_returns_number OWNED BY compliance_schema.tds_returns.tds_return_id;

--
-- Name: tds_section_master; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.tds_section_master (
    section_id uuid NOT NULL,
    form_type character varying(5) NOT NULL,
    section_code character varying(20) NOT NULL,
    description character varying(255),
    default_rate numeric(5,2) NOT NULL,
    threshold_amount numeric(18,2),
    effective_from date DEFAULT '1900-01-01'::date NOT NULL,
    effective_to date,
    is_active boolean DEFAULT true NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT tds_section_master_form_type_check CHECK ((form_type IN ('24Q', '26Q', '27Q', '27EQ')))
);

--
-- Name: tds_section_master_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_section_master_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tds_section_master_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_section_master_number OWNED BY compliance_schema.tds_section_master.section_id;

--
-- Name: tds_transactions; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.tds_transactions (
    tds_transaction_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    vendor_id uuid NOT NULL,
    tds_configuration_id uuid NOT NULL,
    transaction_date date NOT NULL,
    voucher_number character varying(100),
    invoice_number character varying(100),
    section_code character varying(20) NOT NULL,
    transaction_amount numeric(18,2) NOT NULL,
    threshold_amount numeric(18,2),
    taxable_amount numeric(18,2) NOT NULL,
    tds_rate numeric(5,2) NOT NULL,
    tds_amount numeric(18,2) NOT NULL,
    payment_date date,
    challan_number character varying(100),
    filing_status character varying(30) NOT NULL,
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
-- Name: tds_transactions_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_transactions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tds_transactions_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_transactions_number OWNED BY compliance_schema.tds_transactions.tds_transaction_id;

--
-- Name: vendors; Type: TABLE; Schema: compliance_schema; Owner: -
--

CREATE TABLE compliance_schema.vendors (
    vendor_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    vendor_code character varying(50) NOT NULL,
    vendor_name character varying(255) NOT NULL,
    vendor_type character varying(50),
    pan_number character varying(10),
    gstin_number character varying(15),
    contact_person character varying(255),
    mobile_number character varying(20),
    email character varying(255),
    address text,
    city character varying(100),
    state character varying(100),
    pincode character varying(10),
    payment_terms character varying(100),
    risk_category character varying(30),
    status character varying(30) NOT NULL,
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
-- Name: vendors_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.vendors_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: vendors_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.vendors_number OWNED BY compliance_schema.vendors.vendor_id;

--
-- Name: branches; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.branches (
    branch_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_name character varying(255) NOT NULL,
    branch_code character varying(50) NOT NULL,
    gstin character varying(15),
    branch_manager character varying(255),
    state_code character varying(10) NOT NULL,
    branch_email character varying(255),
    branch_mobile character varying(20),
    branch_address text,
    is_gst_applicable boolean NOT NULL,
    is_tds_applicable boolean NOT NULL,
    is_audit_applicable boolean NOT NULL,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    pan_number character varying(10),
    tenant_id uuid NOT NULL
);

--
-- Name: branches_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.branches_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: branches_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.branches_number OWNED BY core_schema.branches.branch_id;

--
-- Name: client_notes; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.client_notes (
    note_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    engagement_id uuid,
    created_by uuid NOT NULL,
    communication_type character varying(50) NOT NULL,
    communication_channel character varying(50) NOT NULL,
    subject character varying(255),
    summary text,
    ai_summary text,
    storage_provider character varying(50) NOT NULL,
    storage_container character varying(255),
    storage_file_path text NOT NULL,
    file_name character varying(255),
    file_size_bytes bigint,
    message_count integer,
    attachment_count integer,
    conversation_start_at timestamp with time zone,
    conversation_end_at timestamp with time zone,
    last_message_at timestamp with time zone,
    follow_up_required boolean NOT NULL,
    follow_up_date date,
    follow_up_status character varying(30),
    tags jsonb,
    communication_metadata jsonb,
    is_internal boolean NOT NULL,
    is_important boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: client_notes_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.client_notes_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: client_notes_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.client_notes_number OWNED BY core_schema.client_notes.note_id;

--
-- Name: engagements; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.engagements (
    engagement_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid NOT NULL,
    engagement_code character varying(50) NOT NULL,
    engagement_name character varying(255) NOT NULL,
    engagement_type character varying(100) NOT NULL,
    engagement_category character varying(100),
    service_line character varying(100),
    financial_year character varying(20) NOT NULL,
    start_date date NOT NULL,
    end_date date,
    billing_frequency character varying(50),
    engagement_value numeric(18,2),
    assigned_partner_id uuid,
    engagement_status character varying(30) NOT NULL,
    priority_level character varying(20),
    remarks text,
    is_renewable boolean NOT NULL,
    renewal_date date,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    tenant_id uuid NOT NULL
);

--
-- Name: engagements_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.engagements_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: engagements_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.engagements_number OWNED BY core_schema.engagements.engagement_id;

--
-- Name: financial_years; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.financial_years (
    financial_year_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    year_code character varying(7) NOT NULL,
    starts_on date NOT NULL,
    ends_on date NOT NULL,
    status character varying(6) DEFAULT 'open'::character varying NOT NULL,
    is_current boolean DEFAULT false NOT NULL,
    closed_at timestamp with time zone,
    closed_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    CONSTRAINT ck_financial_years_closed CHECK ((((status)::text = 'closed'::text) = (closed_at IS NOT NULL))),
    CONSTRAINT ck_financial_years_code CHECK (((year_code)::text ~ '^[0-9]{4}-[0-9]{2}$'::text)),
    CONSTRAINT ck_financial_years_current CHECK (((NOT is_current) OR ((status)::text = 'open'::text))),
    CONSTRAINT ck_financial_years_dates CHECK (((starts_on = make_date(("left"((year_code)::text, 4))::integer, 4, 1)) AND (ends_on = make_date((("left"((year_code)::text, 4))::integer + 1), 3, 31)) AND (("right"((year_code)::text, 2))::integer = ((("left"((year_code)::text, 4))::integer + 1) % 100)))),
    CONSTRAINT ck_financial_years_status CHECK ((status IN ('open', 'closed')))
);

--
-- Name: TABLE financial_years; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON TABLE core_schema.financial_years IS 'The financial years of a firm. Nothing can be added, replaced or deleted in a closed year; reading always works. Managed with backend/scripts/financial_year.py';

--
-- Name: COLUMN financial_years.is_current; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.financial_years.is_current IS 'The year for uploads where nobody chooses one: chat files, templates, requested documents';

--
-- Name: financial_years_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.financial_years_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: financial_years_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.financial_years_number OWNED BY core_schema.financial_years.financial_year_id;

--
-- Name: key_management_persons; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.key_management_persons (
    kmp_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    full_name character varying(255) NOT NULL,
    designation character varying(100) NOT NULL,
    din_number character varying(30),
    pan_number character varying(10),
    mobile character varying(20),
    email character varying(255),
    date_of_birth date,
    joining_date date,
    status character varying(30) NOT NULL,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: key_management_persons_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.key_management_persons_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: key_management_persons_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.key_management_persons_number OWNED BY core_schema.key_management_persons.kmp_id;

--
-- Name: onboarding_status; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.onboarding_status (
    onboarding_status_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    profile_completion_percentage numeric(5,2) NOT NULL,
    gst_setup_completed boolean NOT NULL,
    tds_setup_completed boolean NOT NULL,
    audit_setup_completed boolean NOT NULL,
    document_setup_completed boolean NOT NULL,
    user_setup_completed boolean NOT NULL,
    branch_setup_completed boolean NOT NULL,
    engagement_setup_completed boolean NOT NULL,
    activation_ready boolean NOT NULL,
    onboarding_stage character varying(50) NOT NULL,
    onboarding_owner uuid,
    last_reviewed_at timestamp with time zone,
    reviewed_by uuid,
    onboarding_notes text,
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
-- Name: onboarding_status_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.onboarding_status_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: onboarding_status_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.onboarding_status_number OWNED BY core_schema.onboarding_status.onboarding_status_id;

--
-- Name: organization_addresses; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.organization_addresses (
    address_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    address_type character varying(50) NOT NULL,
    address_line_1 text NOT NULL,
    address_line_2 text,
    city character varying(100) NOT NULL,
    district character varying(100),
    state character varying(100) NOT NULL,
    state_code character varying(10) NOT NULL,
    country character varying(100) NOT NULL,
    pincode character varying(10) NOT NULL,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: organization_addresses_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.organization_addresses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: organization_addresses_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organization_addresses_number OWNED BY core_schema.organization_addresses.address_id;

--
-- Name: organization_bank_accounts; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.organization_bank_accounts (
    bank_account_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    bank_name character varying(100) NOT NULL,
    account_no character varying(30) NOT NULL,
    ifsc character varying(11) NOT NULL,
    branch character varying(100),
    account_type character varying(20),
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT organization_bank_accounts_account_type_check CHECK ((account_type IN ('current', 'savings', 'cc', 'od')))
);

--
-- Name: organization_bank_accounts_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.organization_bank_accounts_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: organization_bank_accounts_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organization_bank_accounts_number OWNED BY core_schema.organization_bank_accounts.bank_account_id;

--
-- Name: organization_contacts; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.organization_contacts (
    contact_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    contact_type character varying(50),
    name character varying(255) NOT NULL,
    email character varying(255),
    phone character varying(20),
    is_primary boolean DEFAULT false NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    designation character varying(100)
);

--
-- Name: organization_contacts_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.organization_contacts_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: organization_contacts_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organization_contacts_number OWNED BY core_schema.organization_contacts.contact_id;

--
-- Name: organization_registrations; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.organization_registrations (
    registration_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    registration_type character varying(50) NOT NULL,
    registration_number character varying(100),
    details jsonb,
    valid_from date,
    valid_to date,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    document_id uuid
);

--
-- Name: organization_registrations_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.organization_registrations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: organization_registrations_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organization_registrations_number OWNED BY core_schema.organization_registrations.registration_id;

--
-- Name: organizations; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.organizations (
    organization_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    display_name character varying(255) NOT NULL,
    legal_name character varying(255) NOT NULL,
    trade_name character varying(255),
    organization_type character varying(50) NOT NULL,
    pan_number character varying(10),
    aadhaar_number character varying(12),
    cin_number character varying(21),
    llpin character varying(20),
    incorporation_date date,
    nature_of_business text,
    industry_type character varying(100),
    annual_turnover numeric(18,2),
    employee_count integer,
    website_url character varying(500),
    primary_contact_name character varying(255) NOT NULL,
    primary_contact_email character varying(255) NOT NULL,
    primary_contact_mobile character varying(20) NOT NULL,
    lead_source character varying(100),
    client_category character varying(50),
    risk_category character varying(50),
    priority_level character varying(20),
    sla_classification character varying(50),
    relationship_manager_id uuid,
    assigned_auditor_id uuid,
    escalation_manager_id uuid,
    compliance_configuration jsonb,
    communication_preferences jsonb,
    storage_limit_gb integer,
    storage_used_gb integer,
    onboarding_status character varying(30) NOT NULL,
    activation_ready boolean NOT NULL,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    pan_holder_name character varying(255),
    authorized_capital numeric(18,2),
    paid_up_capital numeric(18,2),
    gst_enabled boolean DEFAULT false NOT NULL,
    tds_enabled boolean DEFAULT false NOT NULL,
    audit_enabled boolean DEFAULT false NOT NULL,
    assigned_article_id uuid,
    storage_folder character varying(90)
);

--
-- Name: COLUMN organizations.storage_folder; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.organizations.storage_folder IS 'Name of the S3 folder. Set at the first upload and never changed, also when the name changes';

--
-- Name: organizations_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.organizations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: organizations_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organizations_number OWNED BY core_schema.organizations.organization_id;

--
-- Name: roles; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.roles (
    role_id uuid NOT NULL,
    role_name character varying(100) NOT NULL,
    role_code character varying(50) NOT NULL,
    permissions jsonb NOT NULL,
    description text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    last_user_number integer DEFAULT 0 NOT NULL
);

--
-- Name: COLUMN roles.last_user_number; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.roles.last_user_number IS 'Last number given to a user of this role (12 = adm_012)';

--
-- Name: roles_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.roles_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: roles_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.roles_number OWNED BY core_schema.roles.role_id;

--
-- Name: tenants; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.tenants (
    tenant_id uuid NOT NULL,
    tenant_code character varying(50) NOT NULL,
    company_name character varying(255) NOT NULL,
    company_email character varying(255) NOT NULL,
    company_mobile character varying(20) NOT NULL,
    gstin character varying(15),
    pan_number character varying(10),
    subscription_plan character varying(50) NOT NULL,
    max_users integer NOT NULL,
    storage_limit_gb integer NOT NULL,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    storage_folder character varying(90),
    public_id uuid DEFAULT gen_random_uuid() NOT NULL,
    status character varying(30) DEFAULT 'active'::character varying NOT NULL,
    display_name character varying(255),
    firm_type character varying(20),
    registration_no character varying(50),
    icai_frn character varying(20),
    tan character varying(10),
    website character varying(255),
    address_line1 character varying(255),
    address_line2 character varying(255),
    city character varying(100),
    district character varying(100),
    state character varying(100),
    country character varying(100) DEFAULT 'India'::character varying NOT NULL,
    pin_code character varying(10),
    timezone character varying(50) DEFAULT 'Asia/Kolkata'::character varying NOT NULL,
    fy_start_month smallint DEFAULT 4 NOT NULL,
    logo_path character varying(1024),
    billing_contact_name character varying(255),
    billing_email character varying(255),
    billing_mobile character varying(20),
    billing_address text,
    CONSTRAINT ck_tenants_active_status CHECK ((is_active = (status IN ('active', 'connection_unavailable')))),
    CONSTRAINT ck_tenants_firm_type CHECK ((firm_type IN ('proprietorship', 'partnership', 'llp', 'company', 'other'))),
    CONSTRAINT ck_tenants_fy_month CHECK (((fy_start_month >= 1) AND (fy_start_month <= 12))),
    CONSTRAINT ck_tenants_pin CHECK ((((pin_code)::text ~ '^[0-9]{6}$'::text) OR ((country)::text <> 'India'::text))),
    CONSTRAINT ck_tenants_status CHECK ((status IN ('pending_configuration', 'pending_validation', 'validation_failed', 'provisioning', 'active', 'connection_unavailable', 'suspended', 'archived'))),
    CONSTRAINT ck_tenants_tan CHECK (((tan)::text ~ '^[A-Z]{4}[0-9]{5}[A-Z]$'::text))
);

--
-- Name: COLUMN tenants.storage_folder; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.tenants.storage_folder IS 'Name of the S3 folder. Set at the first upload and never changed, also when the name changes';

--
-- Name: tenants_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.tenants_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tenants_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.tenants_number OWNED BY core_schema.tenants.tenant_id;

--
-- Name: user_invitations; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.user_invitations (
    invitation_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    purpose character varying(20) NOT NULL,
    token_hash character(64) NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    used_at timestamp with time zone,
    revoked_at timestamp with time zone,
    created_by uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_user_invitations_expiry CHECK ((expires_at > created_at)),
    CONSTRAINT ck_user_invitations_hash CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text)),
    CONSTRAINT ck_user_invitations_purpose CHECK ((purpose IN ('activation', 'password_reset')))
);

--
-- Name: user_invitations_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.user_invitations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: user_invitations_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_invitations_number OWNED BY core_schema.user_invitations.invitation_id;

--
-- Name: user_mfa; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.user_mfa (
    mfa_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    secret_encrypted text NOT NULL,
    enabled_at timestamp with time zone,
    last_step bigint,
    recovery_hashes text[] DEFAULT '{}'::text[] NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_user_mfa_recovery CHECK ((cardinality(recovery_hashes) <= 10)),
    CONSTRAINT ck_user_mfa_secret CHECK ((secret_encrypted ~~ 'gAAAAA%'::text))
);

--
-- Name: user_mfa_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.user_mfa_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: user_mfa_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_mfa_number OWNED BY core_schema.user_mfa.mfa_id;

--
-- Name: user_organizations; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.user_organizations (
    user_organization_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    is_primary boolean DEFAULT false NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: user_organizations_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.user_organizations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: user_organizations_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_organizations_number OWNED BY core_schema.user_organizations.user_organization_id;

--
-- Name: user_permissions; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.user_permissions (
    permission_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    screen character varying(100) NOT NULL,
    can_view boolean DEFAULT false NOT NULL,
    can_edit boolean DEFAULT false NOT NULL,
    can_delete boolean DEFAULT false NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    can_create boolean DEFAULT false NOT NULL
);

--
-- Name: user_permissions_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.user_permissions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: user_permissions_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_permissions_number OWNED BY core_schema.user_permissions.permission_id;

--
-- Name: user_sessions; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.user_sessions (
    session_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    refresh_token text NOT NULL,
    ip_address inet,
    device_info text,
    login_at timestamp with time zone NOT NULL,
    expires_at timestamp with time zone NOT NULL,
    revoked_at timestamp with time zone,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    refresh_token_hash character(64)
);

--
-- Name: user_sessions_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.user_sessions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: user_sessions_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_sessions_number OWNED BY core_schema.user_sessions.session_id;

--
-- Name: users; Type: TABLE; Schema: core_schema; Owner: -
--

CREATE TABLE core_schema.users (
    user_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    role_id uuid NOT NULL,
    employee_code character varying(50) NOT NULL,
    first_name character varying(100) NOT NULL,
    last_name character varying(100),
    full_name character varying(255) NOT NULL,
    email character varying(255) NOT NULL,
    mobile character varying(20),
    password_hash text NOT NULL,
    designation character varying(100),
    department character varying(100),
    joining_date date,
    last_login_at timestamp with time zone,
    password_changed_at timestamp with time zone,
    failed_login_attempts integer NOT NULL,
    account_locked_until timestamp with time zone,
    email_verified boolean NOT NULL,
    mobile_verified boolean NOT NULL,
    mfa_enabled boolean NOT NULL,
    is_active boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    emergency_contact_name character varying(255),
    emergency_contact_mobile character varying(20),
    reports_to uuid,
    storage_folder character varying(90),
    CONSTRAINT ck_users_reports_to_other CHECK ((reports_to <> user_id))
);

--
-- Name: COLUMN users.employee_code; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.users.employee_code IS 'Role-based id shown in the application: sup_001, adm_001, art_001, cli_001';

--
-- Name: COLUMN users.reports_to; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.users.reports_to IS 'For an article: the CA (admin) they work under';

--
-- Name: COLUMN users.storage_folder; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.users.storage_folder IS 'Name of the S3 folder. Set at the first upload and never changed, also when the name or role changes';

--
-- Name: users_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.users_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: users_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.users_number OWNED BY core_schema.users.user_id;

--
-- Name: document_folders; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.document_folders (
    folder_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    parent_folder_id uuid,
    name character varying(255) NOT NULL,
    path text NOT NULL,
    created_by uuid,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: document_folders_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.document_folders_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: document_folders_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.document_folders_number OWNED BY document_schema.document_folders.folder_id;

--
-- Name: document_request_items; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.document_request_items (
    item_id uuid NOT NULL,
    request_id uuid NOT NULL,
    document_name character varying(255) NOT NULL,
    is_required boolean DEFAULT true NOT NULL,
    is_received boolean DEFAULT false NOT NULL,
    document_id uuid,
    received_at timestamp with time zone,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    description text
);

--
-- Name: document_request_items_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.document_request_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: document_request_items_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.document_request_items_number OWNED BY document_schema.document_request_items.item_id;

--
-- Name: document_requests; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.document_requests (
    request_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    task_id uuid,
    requested_by uuid,
    title character varying(255) NOT NULL,
    description text,
    due_date date,
    status character varying(10) DEFAULT 'pending'::character varying NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    audit_engagement_id uuid,
    CONSTRAINT document_requests_status_check CHECK ((status IN ('pending', 'partial', 'complete')))
);

--
-- Name: document_requests_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.document_requests_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: document_requests_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.document_requests_number OWNED BY document_schema.document_requests.request_id;

--
-- Name: document_versions; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.document_versions (
    version_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    document_id uuid NOT NULL,
    version_number integer NOT NULL,
    version_label character varying(50),
    file_name character varying(255) NOT NULL,
    file_path text NOT NULL,
    file_size_bytes bigint NOT NULL,
    change_summary text,
    uploaded_by uuid NOT NULL,
    uploaded_at timestamp with time zone NOT NULL,
    approval_status character varying(30) NOT NULL,
    approved_by uuid,
    approved_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    storage_provider character varying(10),
    storage_region character varying(30),
    storage_bucket character varying(63),
    storage_version_id character varying(255),
    checksum_sha256 character(64),
    storage_uri text GENERATED ALWAYS AS (
CASE
    WHEN (storage_bucket IS NOT NULL) THEN ((('s3://'::text || (storage_bucket)::text) || '/'::text) || file_path)
    ELSE NULL::text
END) STORED,
    upload_status character varying(10) DEFAULT 'available'::character varying NOT NULL,
    purged_at timestamp with time zone,
    CONSTRAINT ck_docversions_bucket_when_provider CHECK (((storage_provider IS NULL) = (storage_bucket IS NULL))),
    CONSTRAINT ck_docversions_key_not_url CHECK (((storage_bucket IS NULL) OR ((file_path <> ''::text) AND (file_path !~ '^/'::text) AND (file_path !~ '://'::text) AND (file_path !~* 'x-amz-'::text)))),
    CONSTRAINT ck_docversions_storage_provider CHECK (((storage_provider IS NULL) OR ((storage_provider)::text = 's3'::text))),
    CONSTRAINT ck_docversions_upload_status CHECK ((upload_status IN ('pending', 'scanning', 'available', 'rejected', 'failed')))
);

--
-- Name: document_versions_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.document_versions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: document_versions_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.document_versions_number OWNED BY document_schema.document_versions.version_id;

--
-- Name: documents; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.documents (
    document_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    document_code character varying(50) NOT NULL,
    document_name character varying(255) NOT NULL,
    document_type character varying(100) NOT NULL,
    document_category character varying(100) NOT NULL,
    financial_year character varying(20),
    document_source character varying(50),
    file_name character varying(255) NOT NULL,
    original_file_name character varying(255) NOT NULL,
    file_path text NOT NULL,
    file_extension character varying(20) NOT NULL,
    mime_type character varying(100) NOT NULL,
    file_size_bytes bigint NOT NULL,
    uploaded_by uuid NOT NULL,
    uploaded_at timestamp with time zone NOT NULL,
    expiry_date date,
    retention_until date,
    document_status character varying(30) NOT NULL,
    ocr_status character varying(30),
    ocr_processed_at timestamp with time zone,
    ai_classification character varying(100),
    ai_confidence_score numeric(5,2),
    extracted_data jsonb,
    tags jsonb,
    remarks text,
    is_locked boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    storage_provider character varying(10),
    storage_region character varying(30),
    storage_bucket character varying(63),
    storage_version_id character varying(255),
    checksum_sha256 character(64),
    storage_uri text GENERATED ALWAYS AS (
CASE
    WHEN (storage_bucket IS NOT NULL) THEN ((('s3://'::text || (storage_bucket)::text) || '/'::text) || file_path)
    ELSE NULL::text
END) STORED,
    owner_scope character varying(10) DEFAULT 'client'::character varying NOT NULL,
    owner_user_id uuid,
    module character varying(30) DEFAULT 'general'::character varying NOT NULL,
    upload_status character varying(10) DEFAULT 'available'::character varying NOT NULL,
    upload_error text,
    purged_at timestamp with time zone,
    CONSTRAINT ck_documents_bucket_when_provider CHECK (((storage_provider IS NULL) = (storage_bucket IS NULL))),
    CONSTRAINT ck_documents_key_not_url CHECK (((storage_bucket IS NULL) OR ((file_path <> ''::text) AND (file_path !~ '^/'::text) AND (file_path !~ '://'::text) AND (file_path !~* 'x-amz-'::text)))),
    CONSTRAINT ck_documents_module CHECK (((module)::text ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT ck_documents_owner CHECK (((((owner_scope)::text = 'client'::text) AND (organization_id IS NOT NULL) AND (owner_user_id IS NULL)) OR (((owner_scope)::text = 'staff'::text) AND (organization_id IS NULL) AND (owner_user_id IS NOT NULL)) OR (((owner_scope)::text = 'firm'::text) AND (organization_id IS NULL) AND (owner_user_id IS NULL)))),
    CONSTRAINT ck_documents_purged CHECK (((purged_at IS NULL) OR is_deleted OR (upload_status IN ('rejected', 'failed')))),
    CONSTRAINT ck_documents_size CHECK ((file_size_bytes >= 0)),
    CONSTRAINT ck_documents_storage_provider CHECK (((storage_provider IS NULL) OR ((storage_provider)::text = 's3'::text))),
    CONSTRAINT ck_documents_upload_status CHECK ((upload_status IN ('pending', 'scanning', 'available', 'rejected', 'failed')))
);

--
-- Name: COLUMN documents.file_path; Type: COMMENT; Schema: document_schema; Owner: -
--

COMMENT ON COLUMN document_schema.documents.file_path IS 'S3 object key when storage_bucket is set. Never a URL.';

--
-- Name: COLUMN documents.upload_status; Type: COMMENT; Schema: document_schema; Owner: -
--

COMMENT ON COLUMN document_schema.documents.upload_status IS 'pending -> scanning -> available; or rejected / failed. Only available files may be downloaded.';

--
-- Name: COLUMN documents.purged_at; Type: COMMENT; Schema: document_schema; Owner: -
--

COMMENT ON COLUMN document_schema.documents.purged_at IS 'When the S3 object was physically removed; the row is kept for history.';

--
-- Name: documents_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.documents_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: documents_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.documents_number OWNED BY document_schema.documents.document_id;

--
-- Name: file_processing_jobs; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.file_processing_jobs (
    job_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    document_id uuid NOT NULL,
    job_type character varying(50) NOT NULL,
    processing_engine character varying(100),
    job_status character varying(30) NOT NULL,
    queue_time timestamp with time zone,
    started_at timestamp with time zone,
    completed_at timestamp with time zone,
    processing_duration_seconds integer,
    records_extracted integer,
    confidence_score numeric(5,2),
    output_data jsonb,
    error_message text,
    retry_count integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL
);

--
-- Name: file_processing_jobs_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.file_processing_jobs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: file_processing_jobs_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.file_processing_jobs_number OWNED BY document_schema.file_processing_jobs.job_id;

--
-- Name: parquet_files; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.parquet_files (
    parquet_file_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    dataset_type character varying(30) NOT NULL,
    conversation_id uuid,
    storage_provider character varying(10) DEFAULT 's3'::character varying NOT NULL,
    storage_region character varying(30),
    storage_bucket character varying(63) NOT NULL,
    storage_key text NOT NULL,
    storage_version_id character varying(255),
    storage_uri text GENERATED ALWAYS AS (((('s3://'::text || (storage_bucket)::text) || '/'::text) || storage_key)) STORED,
    file_name character varying(255) NOT NULL,
    file_size_bytes bigint,
    checksum_sha256 character(64),
    schema_version character varying(20),
    record_count integer,
    period_from timestamp with time zone,
    period_to timestamp with time zone,
    partition_info jsonb,
    storage_status character varying(15) DEFAULT 'available'::character varying NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    financial_year character varying(7),
    organization_id uuid,
    owner_user_id uuid,
    CONSTRAINT ck_parquet_key_not_url CHECK (((storage_key <> ''::text) AND (storage_key !~ '^/'::text) AND (storage_key !~ '://'::text) AND (storage_key !~* 'x-amz-'::text))),
    CONSTRAINT ck_parquet_one_owner CHECK (((organization_id IS NULL) OR (owner_user_id IS NULL))),
    CONSTRAINT ck_parquet_period CHECK (((period_from IS NULL) OR (period_to IS NULL) OR (period_from <= period_to))),
    CONSTRAINT parquet_files_dataset_type_check CHECK ((dataset_type IN ('communication', 'document_metadata', 'other'))),
    CONSTRAINT parquet_files_storage_provider_check CHECK (((storage_provider)::text = 's3'::text)),
    CONSTRAINT parquet_files_storage_status_check CHECK ((storage_status IN ('pending', 'available', 'failed', 'archived')))
);

--
-- Name: COLUMN parquet_files.financial_year; Type: COMMENT; Schema: document_schema; Owner: -
--

COMMENT ON COLUMN document_schema.parquet_files.financial_year IS 'Year of the chat messages in this file';

--
-- Name: parquet_files_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.parquet_files_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: parquet_files_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.parquet_files_number OWNED BY document_schema.parquet_files.parquet_file_id;

--
-- Name: parquet_record_refs; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.parquet_record_refs (
    ref_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    parquet_file_id uuid NOT NULL,
    message_id uuid,
    document_id uuid,
    row_number integer,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_parquet_ref_target CHECK (((message_id IS NOT NULL) OR (document_id IS NOT NULL)))
);

--
-- Name: parquet_record_refs_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.parquet_record_refs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: parquet_record_refs_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.parquet_record_refs_number OWNED BY document_schema.parquet_record_refs.ref_id;

--
-- Name: notice_responses; Type: TABLE; Schema: notice_schema; Owner: -
--

CREATE TABLE notice_schema.notice_responses (
    response_id uuid NOT NULL,
    notice_id uuid NOT NULL,
    response_date date NOT NULL,
    response_text text,
    filed_by uuid,
    ack_no character varying(100),
    document_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: notice_responses_number; Type: SEQUENCE; Schema: notice_schema; Owner: -
--

CREATE SEQUENCE notice_schema.notice_responses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notice_responses_number; Type: SEQUENCE OWNED BY; Schema: notice_schema; Owner: -
--

ALTER SEQUENCE notice_schema.notice_responses_number OWNED BY notice_schema.notice_responses.response_id;

--
-- Name: notice_workflow_history; Type: TABLE; Schema: notice_schema; Owner: -
--

CREATE TABLE notice_schema.notice_workflow_history (
    history_id uuid NOT NULL,
    notice_id uuid NOT NULL,
    from_stage character varying(50),
    to_stage character varying(50) NOT NULL,
    changed_by uuid,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    note text
);

--
-- Name: notice_workflow_history_number; Type: SEQUENCE; Schema: notice_schema; Owner: -
--

CREATE SEQUENCE notice_schema.notice_workflow_history_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notice_workflow_history_number; Type: SEQUENCE OWNED BY; Schema: notice_schema; Owner: -
--

ALTER SEQUENCE notice_schema.notice_workflow_history_number OWNED BY notice_schema.notice_workflow_history.history_id;

--
-- Name: notices; Type: TABLE; Schema: notice_schema; Owner: -
--

CREATE TABLE notice_schema.notices (
    notice_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    notice_no character varying(100),
    notice_type character varying(100) NOT NULL,
    issuing_authority character varying(255) NOT NULL,
    notice_date date NOT NULL,
    response_due_date date,
    severity character varying(10) DEFAULT 'medium'::character varying NOT NULL,
    status character varying(20) DEFAULT 'open'::character varying NOT NULL,
    assigned_to uuid,
    workflow_stage character varying(50),
    description text,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    subject character varying(500),
    notice_sub_type character varying(100),
    CONSTRAINT notices_severity_check CHECK ((severity IN ('low', 'medium', 'high', 'critical'))),
    CONSTRAINT notices_status_check CHECK ((status IN ('open', 'in_progress', 'responded', 'closed')))
);

--
-- Name: notices_number; Type: SEQUENCE; Schema: notice_schema; Owner: -
--

CREATE SEQUENCE notice_schema.notices_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notices_number; Type: SEQUENCE OWNED BY; Schema: notice_schema; Owner: -
--

ALTER SEQUENCE notice_schema.notices_number OWNED BY notice_schema.notices.notice_id;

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
-- Name: firm_infrastructure_number; Type: SEQUENCE; Schema: platform_schema; Owner: -
--

CREATE SEQUENCE platform_schema.firm_infrastructure_number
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
-- Name: infrastructure_checks_number; Type: SEQUENCE; Schema: platform_schema; Owner: -
--

CREATE SEQUENCE platform_schema.infrastructure_checks_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: infrastructure_checks_number; Type: SEQUENCE OWNED BY; Schema: platform_schema; Owner: -
--

ALTER SEQUENCE platform_schema.infrastructure_checks_number OWNED BY platform_schema.infrastructure_checks.check_id;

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
-- Name: activity_logs_number; Type: SEQUENCE; Schema: security_schema; Owner: -
--

CREATE SEQUENCE security_schema.activity_logs_number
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
-- Name: audit_logs_number; Type: SEQUENCE; Schema: security_schema; Owner: -
--

CREATE SEQUENCE security_schema.audit_logs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: audit_logs_number; Type: SEQUENCE OWNED BY; Schema: security_schema; Owner: -
--

ALTER SEQUENCE security_schema.audit_logs_number OWNED BY security_schema.audit_logs.audit_log_id;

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
-- Name: email_templates_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.email_templates_number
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
-- Name: report_instances_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.report_instances_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: report_instances_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.report_instances_number OWNED BY system_schema.report_instances.instance_id;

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
-- Name: report_templates_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.report_templates_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: report_templates_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.report_templates_number OWNED BY system_schema.report_templates.template_id;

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
-- Name: scheduled_jobs_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.scheduled_jobs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: scheduled_jobs_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.scheduled_jobs_number OWNED BY system_schema.scheduled_jobs.job_id;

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
-- Name: system_settings_number; Type: SEQUENCE; Schema: system_schema; Owner: -
--

CREATE SEQUENCE system_schema.system_settings_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: system_settings_number; Type: SEQUENCE OWNED BY; Schema: system_schema; Owner: -
--

ALTER SEQUENCE system_schema.system_settings_number OWNED BY system_schema.system_settings.setting_id;

--
-- Name: approval_requests; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.approval_requests (
    approval_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    approval_type character varying(40) NOT NULL,
    entity_type character varying(50),
    entity_id uuid,
    target_user_id uuid,
    requested_by uuid NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    status character varying(15) DEFAULT 'pending'::character varying NOT NULL,
    reject_reason text,
    resolved_by uuid,
    resolved_at timestamp with time zone,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT approval_requests_status_check CHECK ((status IN ('pending', 'approved', 'rejected', 'cancelled')))
);

--
-- Name: approval_requests_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.approval_requests_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: approval_requests_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.approval_requests_number OWNED BY workflow_schema.approval_requests.approval_id;

--
-- Name: calendar_event_shares; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.calendar_event_shares (
    share_id uuid NOT NULL,
    event_id uuid NOT NULL,
    user_id uuid NOT NULL
);

--
-- Name: calendar_event_shares_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.calendar_event_shares_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: calendar_event_shares_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.calendar_event_shares_number OWNED BY workflow_schema.calendar_event_shares.share_id;

--
-- Name: calendar_events; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.calendar_events (
    event_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    owner_user_id uuid NOT NULL,
    title character varying(255) NOT NULL,
    description text,
    event_date date NOT NULL,
    start_time time without time zone,
    end_time time without time zone,
    event_type character varying(30) NOT NULL,
    remind_minutes integer DEFAULT 30 NOT NULL,
    is_completed boolean DEFAULT false NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: calendar_events_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.calendar_events_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: calendar_events_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.calendar_events_number OWNED BY workflow_schema.calendar_events.event_id;

--
-- Name: checklist_assignees; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.checklist_assignees (
    checklist_id uuid NOT NULL,
    user_id uuid NOT NULL
);

--
-- Name: checklist_items; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.checklist_items (
    item_id uuid NOT NULL,
    sub_head_id uuid NOT NULL,
    label character varying(500) NOT NULL,
    sort_order smallint DEFAULT 0 NOT NULL,
    is_done boolean DEFAULT false NOT NULL,
    done_by uuid,
    done_at timestamp with time zone
);

--
-- Name: checklist_items_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.checklist_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: checklist_items_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.checklist_items_number OWNED BY workflow_schema.checklist_items.item_id;

--
-- Name: checklist_sub_heads; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.checklist_sub_heads (
    sub_head_id uuid NOT NULL,
    checklist_id uuid NOT NULL,
    title character varying(255) NOT NULL,
    sort_order smallint DEFAULT 0 NOT NULL
);

--
-- Name: checklist_sub_heads_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.checklist_sub_heads_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: checklist_sub_heads_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.checklist_sub_heads_number OWNED BY workflow_schema.checklist_sub_heads.sub_head_id;

--
-- Name: checklists; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.checklists (
    checklist_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    task_id uuid,
    scope character varying(15) NOT NULL,
    title character varying(255) NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT checklists_scope_check CHECK ((scope IN ('custom', 'work_item')))
);

--
-- Name: checklists_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.checklists_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: checklists_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.checklists_number OWNED BY workflow_schema.checklists.checklist_id;

--
-- Name: comments; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.comments (
    comment_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    entity_type character varying(50) NOT NULL,
    entity_id uuid NOT NULL,
    user_id uuid NOT NULL,
    content text NOT NULL,
    is_resolved boolean DEFAULT false NOT NULL,
    parent_comment_id uuid,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: comments_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.comments_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: comments_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.comments_number OWNED BY workflow_schema.comments.comment_id;

--
-- Name: notification_preferences; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.notification_preferences (
    preference_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    event_type character varying(50) NOT NULL,
    channel character varying(15) NOT NULL,
    is_enabled boolean DEFAULT true NOT NULL,
    CONSTRAINT notification_preferences_channel_check CHECK ((channel IN ('in_app', 'email', 'sms', 'whatsapp')))
);

--
-- Name: notification_preferences_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.notification_preferences_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notification_preferences_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.notification_preferences_number OWNED BY workflow_schema.notification_preferences.preference_id;

--
-- Name: notifications; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.notifications (
    notification_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    user_id uuid,
    notification_type character varying(50) NOT NULL,
    channel character varying(20) NOT NULL,
    subject character varying(255),
    message_body text NOT NULL,
    reference_entity character varying(100),
    reference_id uuid,
    scheduled_at timestamp with time zone,
    sent_at timestamp with time zone,
    delivery_status character varying(30) NOT NULL,
    delivery_response text,
    retry_count integer NOT NULL,
    is_read boolean NOT NULL,
    read_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    severity character varying(10) DEFAULT 'info'::character varying NOT NULL,
    CONSTRAINT ck_notifications_severity CHECK ((severity IN ('info', 'warning', 'danger')))
);

--
-- Name: notifications_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.notifications_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notifications_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.notifications_number OWNED BY workflow_schema.notifications.notification_id;

--
-- Name: pending_actions; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.pending_actions (
    action_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    action_type character varying(30) NOT NULL,
    task_id uuid,
    requested_by uuid,
    assigned_to uuid,
    note text,
    new_date date,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    resolved_by uuid,
    row_version integer DEFAULT 1 NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    CONSTRAINT pending_actions_action_type_check CHECK ((action_type IN ('in_review', 'extension_request', 'doc_request', 'query')))
);

--
-- Name: pending_actions_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.pending_actions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: pending_actions_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.pending_actions_number OWNED BY workflow_schema.pending_actions.action_id;

--
-- Name: personal_items; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.personal_items (
    personal_item_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    owner_user_id uuid NOT NULL,
    item_kind character varying(20) NOT NULL,
    title character varying(255) NOT NULL,
    detail text,
    item_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT personal_items_item_kind_check CHECK ((item_kind IN ('task', 'reminder', 'meeting', 'communication', 'document', 'alert')))
);

--
-- Name: personal_items_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.personal_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: personal_items_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.personal_items_number OWNED BY workflow_schema.personal_items.personal_item_id;

--
-- Name: queries; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.queries (
    query_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    task_id uuid NOT NULL,
    raised_by uuid NOT NULL,
    assigned_to uuid,
    question text NOT NULL,
    response text,
    status character varying(10) DEFAULT 'open'::character varying NOT NULL,
    raised_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    row_version integer DEFAULT 1 NOT NULL,
    CONSTRAINT queries_status_check CHECK ((status IN ('open', 'resolved')))
);

--
-- Name: queries_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.queries_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: queries_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.queries_number OWNED BY workflow_schema.queries.query_id;

--
-- Name: task_assignees; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.task_assignees (
    task_assignee_id uuid NOT NULL,
    task_id uuid NOT NULL,
    user_id uuid NOT NULL,
    is_lead boolean DEFAULT false NOT NULL,
    assigned_by uuid,
    assigned_at timestamp with time zone DEFAULT now() NOT NULL,
    removed_at timestamp with time zone
);

--
-- Name: task_assignees_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.task_assignees_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: task_assignees_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.task_assignees_number OWNED BY workflow_schema.task_assignees.task_assignee_id;

--
-- Name: task_extension_requests; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.task_extension_requests (
    request_id uuid NOT NULL,
    task_id uuid NOT NULL,
    requested_by uuid NOT NULL,
    original_due_date date NOT NULL,
    proposed_due_date date NOT NULL,
    reason text NOT NULL,
    status character varying(10) DEFAULT 'pending'::character varying NOT NULL,
    resolved_by uuid,
    resolved_at timestamp with time zone,
    resolution_note text,
    CONSTRAINT task_extension_requests_status_check CHECK ((status IN ('pending', 'approved', 'rejected')))
);

--
-- Name: task_extension_requests_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.task_extension_requests_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: task_extension_requests_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.task_extension_requests_number OWNED BY workflow_schema.task_extension_requests.request_id;

--
-- Name: task_reminders; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.task_reminders (
    reminder_id uuid NOT NULL,
    task_id uuid NOT NULL,
    user_id uuid NOT NULL,
    remind_at timestamp with time zone NOT NULL,
    note text,
    is_sent boolean DEFAULT false NOT NULL
);

--
-- Name: task_reminders_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.task_reminders_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: task_reminders_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.task_reminders_number OWNED BY workflow_schema.task_reminders.reminder_id;

--
-- Name: task_status_history; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.task_status_history (
    history_id uuid NOT NULL,
    task_id uuid NOT NULL,
    from_status character varying(50),
    to_status character varying(50) NOT NULL,
    changed_by uuid,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    note text
);

--
-- Name: task_status_history_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.task_status_history_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: task_status_history_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.task_status_history_number OWNED BY workflow_schema.task_status_history.history_id;

--
-- Name: tasks; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.tasks (
    task_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    audit_engagement_id uuid,
    task_code character varying(50) NOT NULL,
    task_title character varying(255) NOT NULL,
    task_description text,
    task_type character varying(50) NOT NULL,
    task_category character varying(50),
    task_source character varying(50),
    assignee_type character varying(30),
    priority character varying(20) NOT NULL,
    assigned_to uuid,
    assigned_by uuid,
    assigned_at timestamp with time zone,
    start_date date,
    due_date date,
    due_time timestamp with time zone,
    reminder_date timestamp with time zone,
    completed_date date,
    completed_at timestamp with time zone,
    escalation_required boolean NOT NULL,
    escalation_level integer,
    escalated_to uuid,
    escalated_at timestamp with time zone,
    workflow_data jsonb,
    status character varying(30) NOT NULL,
    completion_percentage numeric(5,2) NOT NULL,
    remarks text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_active boolean NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: tasks_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.tasks_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tasks_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.tasks_number OWNED BY workflow_schema.tasks.task_id;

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
-- Name: pan_ledger ledger_id; Type: DEFAULT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.pan_ledger ALTER COLUMN ledger_id SET DEFAULT core_schema.next_id('billing_schema.pan_ledger_number'::regclass);

--
-- Name: payments payment_id; Type: DEFAULT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.payments ALTER COLUMN payment_id SET DEFAULT core_schema.next_id('billing_schema.payments_number'::regclass);

--
-- Name: subscription_history history_id; Type: DEFAULT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_history ALTER COLUMN history_id SET DEFAULT core_schema.next_id('billing_schema.subscription_history_number'::regclass);

--
-- Name: subscription_invoices invoice_id; Type: DEFAULT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices ALTER COLUMN invoice_id SET DEFAULT core_schema.next_id('billing_schema.subscription_invoices_number'::regclass);

--
-- Name: subscription_plans plan_id; Type: DEFAULT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_plans ALTER COLUMN plan_id SET DEFAULT core_schema.next_id('billing_schema.subscription_plans_number'::regclass);

--
-- Name: subscriptions subscription_id; Type: DEFAULT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions ALTER COLUMN subscription_id SET DEFAULT core_schema.next_id('billing_schema.subscriptions_number'::regclass);

--
-- Name: access_log access_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.access_log ALTER COLUMN access_id SET DEFAULT core_schema.next_id('communication_schema.access_log_number'::regclass);

--
-- Name: channel_settings channel_setting_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings ALTER COLUMN channel_setting_id SET DEFAULT core_schema.next_id('communication_schema.channel_settings_number'::regclass);

--
-- Name: conversation_participants participant_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants ALTER COLUMN participant_id SET DEFAULT core_schema.next_id('communication_schema.conversation_participants_number'::regclass);

--
-- Name: conversations conversation_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations ALTER COLUMN conversation_id SET DEFAULT core_schema.next_id('communication_schema.conversations_number'::regclass);

--
-- Name: message_attachments attachment_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments ALTER COLUMN attachment_id SET DEFAULT core_schema.next_id('communication_schema.message_attachments_number'::regclass);

--
-- Name: messages message_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages ALTER COLUMN message_id SET DEFAULT core_schema.next_id('communication_schema.messages_number'::regclass);

--
-- Name: compliance_master master_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.compliance_master ALTER COLUMN master_id SET DEFAULT core_schema.next_id('compliance_schema.compliance_master_number'::regclass);

--
-- Name: gst_challans challan_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_challans ALTER COLUMN challan_id SET DEFAULT core_schema.next_id('compliance_schema.gst_challans_number'::regclass);

--
-- Name: gst_filings filing_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings ALTER COLUMN filing_id SET DEFAULT core_schema.next_id('compliance_schema.gst_filings_number'::regclass);

--
-- Name: gst_reconciliation_items item_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_reconciliation_items ALTER COLUMN item_id SET DEFAULT core_schema.next_id('compliance_schema.gst_reconciliation_items_number'::regclass);

--
-- Name: gst_registrations gst_registration_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations ALTER COLUMN gst_registration_id SET DEFAULT core_schema.next_id('compliance_schema.gst_registrations_number'::regclass);

--
-- Name: gst_return_3b_entries entry_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_3b_entries ALTER COLUMN entry_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_3b_entries_number'::regclass);

--
-- Name: gst_return_annual_entries annual_entry_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_annual_entries ALTER COLUMN annual_entry_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_annual_entries_number'::regclass);

--
-- Name: gst_return_b2b_invoices invoice_line_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2b_invoices ALTER COLUMN invoice_line_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_b2b_invoices_number'::regclass);

--
-- Name: gst_return_b2cl_invoices b2cl_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2cl_invoices ALTER COLUMN b2cl_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_b2cl_invoices_number'::regclass);

--
-- Name: gst_return_b2cs_items b2cs_item_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2cs_items ALTER COLUMN b2cs_item_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_b2cs_items_number'::regclass);

--
-- Name: gst_return_credit_debit_notes note_line_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_credit_debit_notes ALTER COLUMN note_line_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_credit_debit_notes_number'::regclass);

--
-- Name: gst_return_documents_issued doc_issued_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_documents_issued ALTER COLUMN doc_issued_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_documents_issued_number'::regclass);

--
-- Name: gst_return_exempt_supplies exempt_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_exempt_supplies ALTER COLUMN exempt_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_exempt_supplies_number'::regclass);

--
-- Name: gst_return_hsn_summary hsn_summary_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_hsn_summary ALTER COLUMN hsn_summary_id SET DEFAULT core_schema.next_id('compliance_schema.gst_return_hsn_summary_number'::regclass);

--
-- Name: gst_tds_challans gst_tds_challan_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_tds_challans ALTER COLUMN gst_tds_challan_id SET DEFAULT core_schema.next_id('compliance_schema.gst_tds_challans_number'::regclass);

--
-- Name: hsn_sac_master hsn_sac_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.hsn_sac_master ALTER COLUMN hsn_sac_id SET DEFAULT core_schema.next_id('compliance_schema.hsn_sac_master_number'::regclass);

--
-- Name: organization_filing_configurations filing_configuration_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations ALTER COLUMN filing_configuration_id SET DEFAULT core_schema.next_id('compliance_schema.organization_filing_configurations_number'::regclass);

--
-- Name: portal_credentials credential_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials ALTER COLUMN credential_id SET DEFAULT core_schema.next_id('compliance_schema.portal_credentials_number'::regclass);

--
-- Name: reconciliation_runs run_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs ALTER COLUMN run_id SET DEFAULT core_schema.next_id('compliance_schema.reconciliation_runs_number'::regclass);

--
-- Name: tds_challans tds_challan_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_challans ALTER COLUMN tds_challan_id SET DEFAULT core_schema.next_id('compliance_schema.tds_challans_number'::regclass);

--
-- Name: tds_configurations tds_configuration_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations ALTER COLUMN tds_configuration_id SET DEFAULT core_schema.next_id('compliance_schema.tds_configurations_number'::regclass);

--
-- Name: tds_deductee_details deductee_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_deductee_details ALTER COLUMN deductee_id SET DEFAULT core_schema.next_id('compliance_schema.tds_deductee_details_number'::regclass);

--
-- Name: tds_reconciliation_items item_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_reconciliation_items ALTER COLUMN item_id SET DEFAULT core_schema.next_id('compliance_schema.tds_reconciliation_items_number'::regclass);

--
-- Name: tds_returns tds_return_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns ALTER COLUMN tds_return_id SET DEFAULT core_schema.next_id('compliance_schema.tds_returns_number'::regclass);

--
-- Name: tds_section_master section_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_section_master ALTER COLUMN section_id SET DEFAULT core_schema.next_id('compliance_schema.tds_section_master_number'::regclass);

--
-- Name: tds_transactions tds_transaction_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions ALTER COLUMN tds_transaction_id SET DEFAULT core_schema.next_id('compliance_schema.tds_transactions_number'::regclass);

--
-- Name: vendors vendor_id; Type: DEFAULT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors ALTER COLUMN vendor_id SET DEFAULT core_schema.next_id('compliance_schema.vendors_number'::regclass);

--
-- Name: branches branch_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.branches ALTER COLUMN branch_id SET DEFAULT core_schema.next_id('core_schema.branches_number'::regclass);

--
-- Name: client_notes note_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes ALTER COLUMN note_id SET DEFAULT core_schema.next_id('core_schema.client_notes_number'::regclass);

--
-- Name: engagements engagement_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements ALTER COLUMN engagement_id SET DEFAULT core_schema.next_id('core_schema.engagements_number'::regclass);

--
-- Name: financial_years financial_year_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.financial_years ALTER COLUMN financial_year_id SET DEFAULT core_schema.next_id('core_schema.financial_years_number'::regclass);

--
-- Name: key_management_persons kmp_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.key_management_persons ALTER COLUMN kmp_id SET DEFAULT core_schema.next_id('core_schema.key_management_persons_number'::regclass);

--
-- Name: onboarding_status onboarding_status_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status ALTER COLUMN onboarding_status_id SET DEFAULT core_schema.next_id('core_schema.onboarding_status_number'::regclass);

--
-- Name: organization_addresses address_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_addresses ALTER COLUMN address_id SET DEFAULT core_schema.next_id('core_schema.organization_addresses_number'::regclass);

--
-- Name: organization_bank_accounts bank_account_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_bank_accounts ALTER COLUMN bank_account_id SET DEFAULT core_schema.next_id('core_schema.organization_bank_accounts_number'::regclass);

--
-- Name: organization_contacts contact_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_contacts ALTER COLUMN contact_id SET DEFAULT core_schema.next_id('core_schema.organization_contacts_number'::regclass);

--
-- Name: organization_registrations registration_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations ALTER COLUMN registration_id SET DEFAULT core_schema.next_id('core_schema.organization_registrations_number'::regclass);

--
-- Name: organizations organization_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations ALTER COLUMN organization_id SET DEFAULT core_schema.next_id('core_schema.organizations_number'::regclass);

--
-- Name: roles role_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.roles ALTER COLUMN role_id SET DEFAULT core_schema.next_id('core_schema.roles_number'::regclass);

--
-- Name: tenants tenant_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants ALTER COLUMN tenant_id SET DEFAULT core_schema.next_id('core_schema.tenants_number'::regclass);

--
-- Name: user_invitations invitation_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_invitations ALTER COLUMN invitation_id SET DEFAULT core_schema.next_id('core_schema.user_invitations_number'::regclass);

--
-- Name: user_mfa mfa_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_mfa ALTER COLUMN mfa_id SET DEFAULT core_schema.next_id('core_schema.user_mfa_number'::regclass);

--
-- Name: user_organizations user_organization_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_organizations ALTER COLUMN user_organization_id SET DEFAULT core_schema.next_id('core_schema.user_organizations_number'::regclass);

--
-- Name: user_permissions permission_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_permissions ALTER COLUMN permission_id SET DEFAULT core_schema.next_id('core_schema.user_permissions_number'::regclass);

--
-- Name: user_sessions session_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_sessions ALTER COLUMN session_id SET DEFAULT core_schema.next_id('core_schema.user_sessions_number'::regclass);

--
-- Name: users user_id; Type: DEFAULT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.users ALTER COLUMN user_id SET DEFAULT core_schema.next_id('core_schema.users_number'::regclass);

--
-- Name: document_folders folder_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders ALTER COLUMN folder_id SET DEFAULT core_schema.next_id('document_schema.document_folders_number'::regclass);

--
-- Name: document_request_items item_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_request_items ALTER COLUMN item_id SET DEFAULT core_schema.next_id('document_schema.document_request_items_number'::regclass);

--
-- Name: document_requests request_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests ALTER COLUMN request_id SET DEFAULT core_schema.next_id('document_schema.document_requests_number'::regclass);

--
-- Name: document_versions version_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions ALTER COLUMN version_id SET DEFAULT core_schema.next_id('document_schema.document_versions_number'::regclass);

--
-- Name: documents document_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents ALTER COLUMN document_id SET DEFAULT core_schema.next_id('document_schema.documents_number'::regclass);

--
-- Name: file_processing_jobs job_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs ALTER COLUMN job_id SET DEFAULT core_schema.next_id('document_schema.file_processing_jobs_number'::regclass);

--
-- Name: parquet_files parquet_file_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files ALTER COLUMN parquet_file_id SET DEFAULT core_schema.next_id('document_schema.parquet_files_number'::regclass);

--
-- Name: parquet_record_refs ref_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs ALTER COLUMN ref_id SET DEFAULT core_schema.next_id('document_schema.parquet_record_refs_number'::regclass);

--
-- Name: notice_responses response_id; Type: DEFAULT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses ALTER COLUMN response_id SET DEFAULT core_schema.next_id('notice_schema.notice_responses_number'::regclass);

--
-- Name: notice_workflow_history history_id; Type: DEFAULT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_workflow_history ALTER COLUMN history_id SET DEFAULT core_schema.next_id('notice_schema.notice_workflow_history_number'::regclass);

--
-- Name: notices notice_id; Type: DEFAULT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices ALTER COLUMN notice_id SET DEFAULT core_schema.next_id('notice_schema.notices_number'::regclass);

--
-- Name: firm_infrastructure infrastructure_id; Type: DEFAULT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure ALTER COLUMN infrastructure_id SET DEFAULT core_schema.next_id('platform_schema.firm_infrastructure_number'::regclass);

--
-- Name: infrastructure_checks check_id; Type: DEFAULT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.infrastructure_checks ALTER COLUMN check_id SET DEFAULT core_schema.next_id('platform_schema.infrastructure_checks_number'::regclass);

--
-- Name: activity_logs activity_id; Type: DEFAULT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.activity_logs ALTER COLUMN activity_id SET DEFAULT core_schema.next_id('security_schema.activity_logs_number'::regclass);

--
-- Name: audit_logs audit_log_id; Type: DEFAULT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs ALTER COLUMN audit_log_id SET DEFAULT core_schema.next_id('security_schema.audit_logs_number'::regclass);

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
-- Name: approval_requests approval_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests ALTER COLUMN approval_id SET DEFAULT core_schema.next_id('workflow_schema.approval_requests_number'::regclass);

--
-- Name: calendar_event_shares share_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares ALTER COLUMN share_id SET DEFAULT core_schema.next_id('workflow_schema.calendar_event_shares_number'::regclass);

--
-- Name: calendar_events event_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_events ALTER COLUMN event_id SET DEFAULT core_schema.next_id('workflow_schema.calendar_events_number'::regclass);

--
-- Name: checklist_items item_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_items ALTER COLUMN item_id SET DEFAULT core_schema.next_id('workflow_schema.checklist_items_number'::regclass);

--
-- Name: checklist_sub_heads sub_head_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_sub_heads ALTER COLUMN sub_head_id SET DEFAULT core_schema.next_id('workflow_schema.checklist_sub_heads_number'::regclass);

--
-- Name: checklists checklist_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists ALTER COLUMN checklist_id SET DEFAULT core_schema.next_id('workflow_schema.checklists_number'::regclass);

--
-- Name: comments comment_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments ALTER COLUMN comment_id SET DEFAULT core_schema.next_id('workflow_schema.comments_number'::regclass);

--
-- Name: notification_preferences preference_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notification_preferences ALTER COLUMN preference_id SET DEFAULT core_schema.next_id('workflow_schema.notification_preferences_number'::regclass);

--
-- Name: notifications notification_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications ALTER COLUMN notification_id SET DEFAULT core_schema.next_id('workflow_schema.notifications_number'::regclass);

--
-- Name: pending_actions action_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions ALTER COLUMN action_id SET DEFAULT core_schema.next_id('workflow_schema.pending_actions_number'::regclass);

--
-- Name: personal_items personal_item_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.personal_items ALTER COLUMN personal_item_id SET DEFAULT core_schema.next_id('workflow_schema.personal_items_number'::regclass);

--
-- Name: queries query_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries ALTER COLUMN query_id SET DEFAULT core_schema.next_id('workflow_schema.queries_number'::regclass);

--
-- Name: task_assignees task_assignee_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees ALTER COLUMN task_assignee_id SET DEFAULT core_schema.next_id('workflow_schema.task_assignees_number'::regclass);

--
-- Name: task_extension_requests request_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests ALTER COLUMN request_id SET DEFAULT core_schema.next_id('workflow_schema.task_extension_requests_number'::regclass);

--
-- Name: task_reminders reminder_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_reminders ALTER COLUMN reminder_id SET DEFAULT core_schema.next_id('workflow_schema.task_reminders_number'::regclass);

--
-- Name: task_status_history history_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_status_history ALTER COLUMN history_id SET DEFAULT core_schema.next_id('workflow_schema.task_status_history_number'::regclass);

--
-- Name: tasks task_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks ALTER COLUMN task_id SET DEFAULT core_schema.next_id('workflow_schema.tasks_number'::regclass);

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
-- Name: pan_ledger pan_ledger_pkey; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.pan_ledger
    ADD CONSTRAINT pan_ledger_pkey PRIMARY KEY (ledger_id);

--
-- Name: payments payments_pkey; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.payments
    ADD CONSTRAINT payments_pkey PRIMARY KEY (payment_id);

--
-- Name: subscription_history subscription_history_pkey; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_history
    ADD CONSTRAINT subscription_history_pkey PRIMARY KEY (history_id);

--
-- Name: subscription_invoices subscription_invoices_pkey; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices
    ADD CONSTRAINT subscription_invoices_pkey PRIMARY KEY (invoice_id);

--
-- Name: subscription_plans subscription_plans_pkey; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_plans
    ADD CONSTRAINT subscription_plans_pkey PRIMARY KEY (plan_id);

--
-- Name: subscriptions subscriptions_pkey; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_pkey PRIMARY KEY (subscription_id);

--
-- Name: subscription_invoices uq_subscription_invoices_id_tenant; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices
    ADD CONSTRAINT uq_subscription_invoices_id_tenant UNIQUE (invoice_id, tenant_id);

--
-- Name: subscription_invoices uq_subscription_invoices_invoice_no; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices
    ADD CONSTRAINT uq_subscription_invoices_invoice_no UNIQUE (invoice_no);

--
-- Name: subscription_invoices uq_subscription_invoices_no; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices
    ADD CONSTRAINT uq_subscription_invoices_no UNIQUE (invoice_no);

--
-- Name: subscription_plans uq_subscription_plans_code; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_plans
    ADD CONSTRAINT uq_subscription_plans_code UNIQUE (plan_code);

--
-- Name: subscription_plans uq_subscription_plans_name; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_plans
    ADD CONSTRAINT uq_subscription_plans_name UNIQUE (name);

--
-- Name: subscriptions uq_subscriptions_id_tenant; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT uq_subscriptions_id_tenant UNIQUE (subscription_id, tenant_id);

--
-- Name: subscriptions uq_subscriptions_subscription_code; Type: CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT uq_subscriptions_subscription_code UNIQUE (subscription_code);

--
-- Name: access_log access_log_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.access_log
    ADD CONSTRAINT access_log_pkey PRIMARY KEY (access_id);

--
-- Name: channel_settings channel_settings_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings
    ADD CONSTRAINT channel_settings_pkey PRIMARY KEY (channel_setting_id);

--
-- Name: conversation_participants conversation_participants_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT conversation_participants_pkey PRIMARY KEY (participant_id);

--
-- Name: conversations conversations_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_pkey PRIMARY KEY (conversation_id);

--
-- Name: message_attachments message_attachments_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT message_attachments_pkey PRIMARY KEY (attachment_id);

--
-- Name: messages messages_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT messages_pkey PRIMARY KEY (message_id);

--
-- Name: reminder_log reminder_log_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.reminder_log
    ADD CONSTRAINT reminder_log_pkey PRIMARY KEY (request_id, kind, sent_on);

--
-- Name: channel_settings uq_channel_settings; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings
    ADD CONSTRAINT uq_channel_settings UNIQUE (tenant_id, channel);

--
-- Name: conversation_participants uq_conversation_participants; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT uq_conversation_participants UNIQUE (conversation_id, user_id);

--
-- Name: conversations uq_conversations_id_tenant; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT uq_conversations_id_tenant UNIQUE (conversation_id, tenant_id);

--
-- Name: messages uq_messages_id_tenant; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT uq_messages_id_tenant UNIQUE (message_id, tenant_id);

--
-- Name: compliance_master compliance_master_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.compliance_master
    ADD CONSTRAINT compliance_master_pkey PRIMARY KEY (master_id);

--
-- Name: gst_challans gst_challans_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_challans
    ADD CONSTRAINT gst_challans_pkey PRIMARY KEY (challan_id);

--
-- Name: gst_filings gst_filings_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_pkey PRIMARY KEY (filing_id);

--
-- Name: gst_reconciliation_items gst_reconciliation_items_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_reconciliation_items
    ADD CONSTRAINT gst_reconciliation_items_pkey PRIMARY KEY (item_id);

--
-- Name: gst_registrations gst_registrations_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_pkey PRIMARY KEY (gst_registration_id);

--
-- Name: gst_return_3b_entries gst_return_3b_entries_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_3b_entries
    ADD CONSTRAINT gst_return_3b_entries_pkey PRIMARY KEY (entry_id);

--
-- Name: gst_return_annual_entries gst_return_annual_entries_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_annual_entries
    ADD CONSTRAINT gst_return_annual_entries_pkey PRIMARY KEY (annual_entry_id);

--
-- Name: gst_return_b2b_invoices gst_return_b2b_invoices_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2b_invoices
    ADD CONSTRAINT gst_return_b2b_invoices_pkey PRIMARY KEY (invoice_line_id);

--
-- Name: gst_return_b2cl_invoices gst_return_b2cl_invoices_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2cl_invoices
    ADD CONSTRAINT gst_return_b2cl_invoices_pkey PRIMARY KEY (b2cl_id);

--
-- Name: gst_return_b2cs_items gst_return_b2cs_items_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2cs_items
    ADD CONSTRAINT gst_return_b2cs_items_pkey PRIMARY KEY (b2cs_item_id);

--
-- Name: gst_return_credit_debit_notes gst_return_credit_debit_notes_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_credit_debit_notes
    ADD CONSTRAINT gst_return_credit_debit_notes_pkey PRIMARY KEY (note_line_id);

--
-- Name: gst_return_documents_issued gst_return_documents_issued_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_documents_issued
    ADD CONSTRAINT gst_return_documents_issued_pkey PRIMARY KEY (doc_issued_id);

--
-- Name: gst_return_exempt_supplies gst_return_exempt_supplies_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_exempt_supplies
    ADD CONSTRAINT gst_return_exempt_supplies_pkey PRIMARY KEY (exempt_id);

--
-- Name: gst_return_hsn_summary gst_return_hsn_summary_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_hsn_summary
    ADD CONSTRAINT gst_return_hsn_summary_pkey PRIMARY KEY (hsn_summary_id);

--
-- Name: gst_tds_challans gst_tds_challans_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_tds_challans
    ADD CONSTRAINT gst_tds_challans_pkey PRIMARY KEY (gst_tds_challan_id);

--
-- Name: hsn_sac_master hsn_sac_master_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.hsn_sac_master
    ADD CONSTRAINT hsn_sac_master_pkey PRIMARY KEY (hsn_sac_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_pkey PRIMARY KEY (filing_configuration_id);

--
-- Name: portal_credentials portal_credentials_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_pkey PRIMARY KEY (credential_id);

--
-- Name: reconciliation_runs reconciliation_runs_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_pkey PRIMARY KEY (run_id);

--
-- Name: tds_challans tds_challans_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_challans
    ADD CONSTRAINT tds_challans_pkey PRIMARY KEY (tds_challan_id);

--
-- Name: tds_configurations tds_configurations_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_pkey PRIMARY KEY (tds_configuration_id);

--
-- Name: tds_deductee_details tds_deductee_details_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_deductee_details
    ADD CONSTRAINT tds_deductee_details_pkey PRIMARY KEY (deductee_id);

--
-- Name: tds_reconciliation_items tds_reconciliation_items_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_reconciliation_items
    ADD CONSTRAINT tds_reconciliation_items_pkey PRIMARY KEY (item_id);

--
-- Name: tds_returns tds_returns_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_pkey PRIMARY KEY (tds_return_id);

--
-- Name: tds_section_master tds_section_master_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_section_master
    ADD CONSTRAINT tds_section_master_pkey PRIMARY KEY (section_id);

--
-- Name: tds_transactions tds_transactions_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_pkey PRIMARY KEY (tds_transaction_id);

--
-- Name: gst_filings uq_gst_filings_acknowledgement_number; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT uq_gst_filings_acknowledgement_number UNIQUE (acknowledgement_number);

--
-- Name: hsn_sac_master uq_hsn_sac_master_code; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.hsn_sac_master
    ADD CONSTRAINT uq_hsn_sac_master_code UNIQUE (code);

--
-- Name: tds_challans uq_tds_challans_owner; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_challans
    ADD CONSTRAINT uq_tds_challans_owner UNIQUE (tds_challan_id, tds_return_id);

--
-- Name: tds_configurations uq_tds_configurations_owner; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT uq_tds_configurations_owner UNIQUE (tds_configuration_id, organization_id);

--
-- Name: tds_section_master uq_tds_section_master; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_section_master
    ADD CONSTRAINT uq_tds_section_master UNIQUE (form_type, section_code, effective_from);

--
-- Name: vendors uq_vendors_owner; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT uq_vendors_owner UNIQUE (vendor_id, organization_id);

--
-- Name: vendors vendors_pkey; Type: CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_pkey PRIMARY KEY (vendor_id);

--
-- Name: branches branches_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.branches
    ADD CONSTRAINT branches_pkey PRIMARY KEY (branch_id);

--
-- Name: client_notes client_notes_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT client_notes_pkey PRIMARY KEY (note_id);

--
-- Name: engagements engagements_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT engagements_pkey PRIMARY KEY (engagement_id);

--
-- Name: financial_years financial_years_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.financial_years
    ADD CONSTRAINT financial_years_pkey PRIMARY KEY (financial_year_id);

--
-- Name: key_management_persons key_management_persons_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.key_management_persons
    ADD CONSTRAINT key_management_persons_pkey PRIMARY KEY (kmp_id);

--
-- Name: onboarding_status onboarding_status_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status
    ADD CONSTRAINT onboarding_status_pkey PRIMARY KEY (onboarding_status_id);

--
-- Name: organization_addresses organization_addresses_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_addresses
    ADD CONSTRAINT organization_addresses_pkey PRIMARY KEY (address_id);

--
-- Name: organization_bank_accounts organization_bank_accounts_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_bank_accounts
    ADD CONSTRAINT organization_bank_accounts_pkey PRIMARY KEY (bank_account_id);

--
-- Name: organization_contacts organization_contacts_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_contacts
    ADD CONSTRAINT organization_contacts_pkey PRIMARY KEY (contact_id);

--
-- Name: organization_registrations organization_registrations_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT organization_registrations_pkey PRIMARY KEY (registration_id);

--
-- Name: organizations organizations_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT organizations_pkey PRIMARY KEY (organization_id);

--
-- Name: roles roles_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.roles
    ADD CONSTRAINT roles_pkey PRIMARY KEY (role_id);

--
-- Name: tenants tenants_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT tenants_pkey PRIMARY KEY (tenant_id);

--
-- Name: branches uq_branches_owner; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.branches
    ADD CONSTRAINT uq_branches_owner UNIQUE (branch_id, organization_id);

--
-- Name: engagements uq_engagements_engagement_code; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT uq_engagements_engagement_code UNIQUE (engagement_code);

--
-- Name: engagements uq_engagements_owner; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT uq_engagements_owner UNIQUE (engagement_id, organization_id);

--
-- Name: financial_years uq_financial_years; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.financial_years
    ADD CONSTRAINT uq_financial_years UNIQUE (tenant_id, year_code);

--
-- Name: organizations uq_organizations_org_tenant; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT uq_organizations_org_tenant UNIQUE (organization_id, tenant_id);

--
-- Name: roles uq_roles_role_code; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.roles
    ADD CONSTRAINT uq_roles_role_code UNIQUE (role_code);

--
-- Name: roles uq_roles_role_name; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.roles
    ADD CONSTRAINT uq_roles_role_name UNIQUE (role_name);

--
-- Name: tenants uq_tenants_company_email; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT uq_tenants_company_email UNIQUE (company_email);

--
-- Name: tenants uq_tenants_gstin; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT uq_tenants_gstin UNIQUE (gstin);

--
-- Name: tenants uq_tenants_pan_number; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT uq_tenants_pan_number UNIQUE (pan_number);

--
-- Name: tenants uq_tenants_public_id; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT uq_tenants_public_id UNIQUE (public_id);

--
-- Name: tenants uq_tenants_tan; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT uq_tenants_tan UNIQUE (tan);

--
-- Name: tenants uq_tenants_tenant_code; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT uq_tenants_tenant_code UNIQUE (tenant_code);

--
-- Name: user_invitations uq_user_invitations_token; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_invitations
    ADD CONSTRAINT uq_user_invitations_token UNIQUE (token_hash);

--
-- Name: user_mfa uq_user_mfa_user; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_mfa
    ADD CONSTRAINT uq_user_mfa_user UNIQUE (user_id);

--
-- Name: user_sessions uq_user_sessions_refresh_token; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_sessions
    ADD CONSTRAINT uq_user_sessions_refresh_token UNIQUE (refresh_token);

--
-- Name: users uq_users_id_tenant; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.users
    ADD CONSTRAINT uq_users_id_tenant UNIQUE (user_id, tenant_id);

--
-- Name: user_invitations user_invitations_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_invitations
    ADD CONSTRAINT user_invitations_pkey PRIMARY KEY (invitation_id);

--
-- Name: user_mfa user_mfa_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_mfa
    ADD CONSTRAINT user_mfa_pkey PRIMARY KEY (mfa_id);

--
-- Name: user_organizations user_organizations_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_organizations
    ADD CONSTRAINT user_organizations_pkey PRIMARY KEY (user_organization_id);

--
-- Name: user_permissions user_permissions_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_permissions
    ADD CONSTRAINT user_permissions_pkey PRIMARY KEY (permission_id);

--
-- Name: user_sessions user_sessions_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_sessions
    ADD CONSTRAINT user_sessions_pkey PRIMARY KEY (session_id);

--
-- Name: users users_pkey; Type: CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.users
    ADD CONSTRAINT users_pkey PRIMARY KEY (user_id);

--
-- Name: document_folders document_folders_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_pkey PRIMARY KEY (folder_id);

--
-- Name: document_request_items document_request_items_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_request_items
    ADD CONSTRAINT document_request_items_pkey PRIMARY KEY (item_id);

--
-- Name: document_requests document_requests_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_pkey PRIMARY KEY (request_id);

--
-- Name: document_versions document_versions_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_pkey PRIMARY KEY (version_id);

--
-- Name: documents documents_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_pkey PRIMARY KEY (document_id);

--
-- Name: file_processing_jobs file_processing_jobs_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_pkey PRIMARY KEY (job_id);

--
-- Name: parquet_files parquet_files_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT parquet_files_pkey PRIMARY KEY (parquet_file_id);

--
-- Name: parquet_record_refs parquet_record_refs_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT parquet_record_refs_pkey PRIMARY KEY (ref_id);

--
-- Name: documents uq_documents_document_code; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT uq_documents_document_code UNIQUE (document_code);

--
-- Name: documents uq_documents_id_tenant; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT uq_documents_id_tenant UNIQUE (document_id, tenant_id);

--
-- Name: parquet_files uq_parquet_files_id_tenant; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT uq_parquet_files_id_tenant UNIQUE (parquet_file_id, tenant_id);

--
-- Name: notice_responses notice_responses_pkey; Type: CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses
    ADD CONSTRAINT notice_responses_pkey PRIMARY KEY (response_id);

--
-- Name: notice_workflow_history notice_workflow_history_pkey; Type: CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_workflow_history
    ADD CONSTRAINT notice_workflow_history_pkey PRIMARY KEY (history_id);

--
-- Name: notices notices_pkey; Type: CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_pkey PRIMARY KEY (notice_id);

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
-- Name: approval_requests approval_requests_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_pkey PRIMARY KEY (approval_id);

--
-- Name: calendar_event_shares calendar_event_shares_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares
    ADD CONSTRAINT calendar_event_shares_pkey PRIMARY KEY (share_id);

--
-- Name: calendar_events calendar_events_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_events
    ADD CONSTRAINT calendar_events_pkey PRIMARY KEY (event_id);

--
-- Name: checklist_assignees checklist_assignees_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_assignees
    ADD CONSTRAINT checklist_assignees_pkey PRIMARY KEY (checklist_id, user_id);

--
-- Name: checklist_items checklist_items_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_items
    ADD CONSTRAINT checklist_items_pkey PRIMARY KEY (item_id);

--
-- Name: checklist_sub_heads checklist_sub_heads_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_sub_heads
    ADD CONSTRAINT checklist_sub_heads_pkey PRIMARY KEY (sub_head_id);

--
-- Name: checklists checklists_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_pkey PRIMARY KEY (checklist_id);

--
-- Name: comments comments_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments
    ADD CONSTRAINT comments_pkey PRIMARY KEY (comment_id);

--
-- Name: notification_preferences notification_preferences_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notification_preferences
    ADD CONSTRAINT notification_preferences_pkey PRIMARY KEY (preference_id);

--
-- Name: notifications notifications_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (notification_id);

--
-- Name: pending_actions pending_actions_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_pkey PRIMARY KEY (action_id);

--
-- Name: personal_items personal_items_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.personal_items
    ADD CONSTRAINT personal_items_pkey PRIMARY KEY (personal_item_id);

--
-- Name: queries queries_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_pkey PRIMARY KEY (query_id);

--
-- Name: task_assignees task_assignees_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees
    ADD CONSTRAINT task_assignees_pkey PRIMARY KEY (task_assignee_id);

--
-- Name: task_extension_requests task_extension_requests_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests
    ADD CONSTRAINT task_extension_requests_pkey PRIMARY KEY (request_id);

--
-- Name: task_reminders task_reminders_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_reminders
    ADD CONSTRAINT task_reminders_pkey PRIMARY KEY (reminder_id);

--
-- Name: task_status_history task_status_history_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_status_history
    ADD CONSTRAINT task_status_history_pkey PRIMARY KEY (history_id);

--
-- Name: tasks tasks_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_pkey PRIMARY KEY (task_id);

--
-- Name: calendar_event_shares uq_calendar_event_shares; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares
    ADD CONSTRAINT uq_calendar_event_shares UNIQUE (event_id, user_id);

--
-- Name: tasks uq_tasks_task_code; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT uq_tasks_task_code UNIQUE (task_code);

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
-- Name: ix_pan_ledger_org; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE INDEX ix_pan_ledger_org ON billing_schema.pan_ledger USING btree (tenant_id, organization_id);

--
-- Name: ix_payments_invoice; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE INDEX ix_payments_invoice ON billing_schema.payments USING btree (invoice_id);

--
-- Name: ix_subscription_history_sub; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE INDEX ix_subscription_history_sub ON billing_schema.subscription_history USING btree (subscription_id, changed_at DESC);

--
-- Name: ix_subscription_invoices_subscription; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE INDEX ix_subscription_invoices_subscription ON billing_schema.subscription_invoices USING btree (subscription_id);

--
-- Name: ix_subscriptions_plan; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE INDEX ix_subscriptions_plan ON billing_schema.subscriptions USING btree (plan_id);

--
-- Name: ix_subscriptions_status; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE INDEX ix_subscriptions_status ON billing_schema.subscriptions USING btree (tenant_id, subscription_status) WHERE (is_deleted = false);

--
-- Name: uq_pan_ledger_open; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE UNIQUE INDEX uq_pan_ledger_open ON billing_schema.pan_ledger USING btree (tenant_id, pan) WHERE ((status)::text <> 'released'::text);

--
-- Name: uq_payments_reference; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE UNIQUE INDEX uq_payments_reference ON billing_schema.payments USING btree (tenant_id, mode, reference) WHERE (reference IS NOT NULL);

--
-- Name: uq_subscriptions_current; Type: INDEX; Schema: billing_schema; Owner: -
--

CREATE UNIQUE INDEX uq_subscriptions_current ON billing_schema.subscriptions USING btree (tenant_id) WHERE (is_active AND (NOT is_deleted));

--
-- Name: ix_access_log_tenant; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_access_log_tenant ON communication_schema.access_log USING btree (tenant_id, opened_at DESC);

--
-- Name: ix_attachments_document; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_attachments_document ON communication_schema.message_attachments USING btree (document_id) WHERE (document_id IS NOT NULL);

--
-- Name: ix_attachments_message; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_attachments_message ON communication_schema.message_attachments USING btree (message_id);

--
-- Name: ix_conv_participants_user; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_conv_participants_user ON communication_schema.conversation_participants USING btree (user_id);

--
-- Name: ix_conversations_org; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_conversations_org ON communication_schema.conversations USING btree (tenant_id, organization_id);

--
-- Name: ix_conversations_task; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_conversations_task ON communication_schema.conversations USING btree (task_id);

--
-- Name: ix_messages_content_search; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_messages_content_search ON communication_schema.messages USING gin (to_tsvector('simple'::regconfig, content));

--
-- Name: ix_messages_conv_sent; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_messages_conv_sent ON communication_schema.messages USING btree (conversation_id, sent_at);

--
-- Name: ix_messages_document_request; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_messages_document_request ON communication_schema.messages USING btree (document_request_id) WHERE (document_request_id IS NOT NULL);

--
-- Name: ix_messages_unread; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_messages_unread ON communication_schema.messages USING btree (conversation_id, sender_id) WHERE (is_read = false);

--
-- Name: uq_attachment_message_document; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_attachment_message_document ON communication_schema.message_attachments USING btree (message_id, document_id) WHERE (document_id IS NOT NULL);

--
-- Name: uq_conv_participants; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_conv_participants ON communication_schema.conversation_participants USING btree (conversation_id, user_id);

--
-- Name: uq_conversations_client_channel; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_conversations_client_channel ON communication_schema.conversations USING btree (tenant_id, organization_id, channel) WHERE ((channel IN ('whatsapp', 'email')) AND (organization_id IS NOT NULL));

--
-- Name: uq_conversations_unknown_sender; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_conversations_unknown_sender ON communication_schema.conversations USING btree (tenant_id, channel, lower((external_address)::text)) WHERE ((status)::text = 'unassigned'::text);

--
-- Name: uq_messages_external_ref; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_messages_external_ref ON communication_schema.messages USING btree (tenant_id, source, external_ref) WHERE (external_ref IS NOT NULL);

--
-- Name: ix_gst_3b_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_3b_filing ON compliance_schema.gst_return_3b_entries USING btree (filing_id);

--
-- Name: ix_gst_annual_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_annual_filing ON compliance_schema.gst_return_annual_entries USING btree (filing_id);

--
-- Name: ix_gst_b2b_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_b2b_filing ON compliance_schema.gst_return_b2b_invoices USING btree (filing_id);

--
-- Name: ix_gst_b2cl_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_b2cl_filing ON compliance_schema.gst_return_b2cl_invoices USING btree (filing_id);

--
-- Name: ix_gst_b2cs_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_b2cs_filing ON compliance_schema.gst_return_b2cs_items USING btree (filing_id);

--
-- Name: ix_gst_cdn_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_cdn_filing ON compliance_schema.gst_return_credit_debit_notes USING btree (filing_id);

--
-- Name: ix_gst_challans_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_challans_filing ON compliance_schema.gst_challans USING btree (filing_id);

--
-- Name: ix_gst_docs_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_docs_filing ON compliance_schema.gst_return_documents_issued USING btree (filing_id);

--
-- Name: ix_gst_exempt_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_exempt_filing ON compliance_schema.gst_return_exempt_supplies USING btree (filing_id);

--
-- Name: ix_gst_filings_reg_period; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_filings_reg_period ON compliance_schema.gst_filings USING btree (gst_registration_id, financial_year, tax_period) WHERE (is_deleted = false);

--
-- Name: ix_gst_filings_status_due; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_filings_status_due ON compliance_schema.gst_filings USING btree (tenant_id, filing_status, due_date) WHERE (is_deleted = false);

--
-- Name: ix_gst_hsn_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_hsn_filing ON compliance_schema.gst_return_hsn_summary USING btree (filing_id);

--
-- Name: ix_gst_recon_items_run; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_recon_items_run ON compliance_schema.gst_reconciliation_items USING btree (run_id);

--
-- Name: ix_gst_registrations_org; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_registrations_org ON compliance_schema.gst_registrations USING btree (organization_id) WHERE (is_deleted = false);

--
-- Name: ix_gst_tds_challans_filing; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_gst_tds_challans_filing ON compliance_schema.gst_tds_challans USING btree (filing_id);

--
-- Name: ix_organization_filing_configurations_organization; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_organization_filing_configurations_organization ON compliance_schema.organization_filing_configurations USING btree (organization_id);

--
-- Name: ix_portal_credentials_organization; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_portal_credentials_organization ON compliance_schema.portal_credentials USING btree (organization_id);

--
-- Name: ix_reconciliation_runs_organization; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_reconciliation_runs_organization ON compliance_schema.reconciliation_runs USING btree (organization_id);

--
-- Name: ix_reconciliation_runs_source_document_a; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_reconciliation_runs_source_document_a ON compliance_schema.reconciliation_runs USING btree (source_document_id_a);

--
-- Name: ix_reconciliation_runs_source_document_b; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_reconciliation_runs_source_document_b ON compliance_schema.reconciliation_runs USING btree (source_document_id_b);

--
-- Name: ix_tds_challans_return; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_challans_return ON compliance_schema.tds_challans USING btree (tds_return_id);

--
-- Name: ix_tds_configurations_organization; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_configurations_organization ON compliance_schema.tds_configurations USING btree (organization_id);

--
-- Name: ix_tds_deductee_details_tds_challan; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_deductee_details_tds_challan ON compliance_schema.tds_deductee_details USING btree (tds_challan_id);

--
-- Name: ix_tds_deductees_return; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_deductees_return ON compliance_schema.tds_deductee_details USING btree (tds_return_id);

--
-- Name: ix_tds_recon_items_run; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_recon_items_run ON compliance_schema.tds_reconciliation_items USING btree (run_id);

--
-- Name: ix_tds_returns_lookup; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_returns_lookup ON compliance_schema.tds_returns USING btree (organization_id, financial_year, quarter, form_type);

--
-- Name: ix_tds_returns_tds_configuration; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_returns_tds_configuration ON compliance_schema.tds_returns USING btree (tds_configuration_id);

--
-- Name: ix_tds_transactions_organization; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_transactions_organization ON compliance_schema.tds_transactions USING btree (organization_id);

--
-- Name: ix_tds_transactions_tds_configuration; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_transactions_tds_configuration ON compliance_schema.tds_transactions USING btree (tds_configuration_id);

--
-- Name: ix_tds_transactions_vendor; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_tds_transactions_vendor ON compliance_schema.tds_transactions USING btree (vendor_id);

--
-- Name: ix_vendors_organization; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE INDEX ix_vendors_organization ON compliance_schema.vendors USING btree (organization_id);

--
-- Name: uq_gst_registrations_tenant_gstin; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE UNIQUE INDEX uq_gst_registrations_tenant_gstin ON compliance_schema.gst_registrations USING btree (tenant_id, gstin_number) WHERE (is_deleted = false);

--
-- Name: uq_tds_configurations_tenant_tan; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE UNIQUE INDEX uq_tds_configurations_tenant_tan ON compliance_schema.tds_configurations USING btree (tenant_id, tan_number) WHERE (is_deleted = false);

--
-- Name: uq_vendors_tenant_code; Type: INDEX; Schema: compliance_schema; Owner: -
--

CREATE UNIQUE INDEX uq_vendors_tenant_code ON compliance_schema.vendors USING btree (tenant_id, vendor_code) WHERE (is_deleted = false);

--
-- Name: ix_branches_organization; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_branches_organization ON core_schema.branches USING btree (organization_id);

--
-- Name: ix_client_notes_engagement; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_client_notes_engagement ON core_schema.client_notes USING btree (engagement_id);

--
-- Name: ix_client_notes_organization; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_client_notes_organization ON core_schema.client_notes USING btree (organization_id);

--
-- Name: ix_engagements_organization; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_engagements_organization ON core_schema.engagements USING btree (organization_id);

--
-- Name: ix_onboarding_status_organization; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_onboarding_status_organization ON core_schema.onboarding_status USING btree (organization_id);

--
-- Name: ix_organization_addresses_organization; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_organization_addresses_organization ON core_schema.organization_addresses USING btree (organization_id);

--
-- Name: ix_organization_bank_accounts_organization; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_organization_bank_accounts_organization ON core_schema.organization_bank_accounts USING btree (organization_id);

--
-- Name: ix_organization_contacts_organization; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_organization_contacts_organization ON core_schema.organization_contacts USING btree (organization_id);

--
-- Name: ix_organizations_tenant_active; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_organizations_tenant_active ON core_schema.organizations USING btree (tenant_id, is_active) WHERE (is_deleted = false);

--
-- Name: ix_user_sessions_user; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_user_sessions_user ON core_schema.user_sessions USING btree (user_id) WHERE is_active;

--
-- Name: ix_users_reports_to; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_users_reports_to ON core_schema.users USING btree (reports_to);

--
-- Name: ix_users_tenant_role; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE INDEX ix_users_tenant_role ON core_schema.users USING btree (tenant_id, role_id) WHERE (is_deleted = false);

--
-- Name: uq_branches_tenant_code; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_branches_tenant_code ON core_schema.branches USING btree (tenant_id, branch_code) WHERE (is_deleted = false);

--
-- Name: uq_branches_tenant_gstin; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_branches_tenant_gstin ON core_schema.branches USING btree (tenant_id, gstin) WHERE ((gstin IS NOT NULL) AND (is_deleted = false));

--
-- Name: uq_engagements_tenant_code; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_engagements_tenant_code ON core_schema.engagements USING btree (tenant_id, engagement_code) WHERE (is_deleted = false);

--
-- Name: uq_financial_years_current; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_financial_years_current ON core_schema.financial_years USING btree (tenant_id) WHERE is_current;

--
-- Name: uq_kmp_org_din; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_kmp_org_din ON core_schema.key_management_persons USING btree (organization_id, din_number) WHERE ((din_number IS NOT NULL) AND (is_deleted = false));

--
-- Name: uq_org_registrations_active; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_org_registrations_active ON core_schema.organization_registrations USING btree (organization_id, registration_type, COALESCE(registration_number, ''::character varying)) WHERE (is_deleted = false);

--
-- Name: uq_organizations_tenant_cin; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_organizations_tenant_cin ON core_schema.organizations USING btree (tenant_id, cin_number) WHERE ((cin_number IS NOT NULL) AND (is_deleted = false));

--
-- Name: uq_organizations_tenant_llpin; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_organizations_tenant_llpin ON core_schema.organizations USING btree (tenant_id, llpin) WHERE ((llpin IS NOT NULL) AND (is_deleted = false));

--
-- Name: uq_organizations_tenant_pan; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_organizations_tenant_pan ON core_schema.organizations USING btree (tenant_id, pan_number) WHERE ((pan_number IS NOT NULL) AND (is_deleted = false));

--
-- Name: uq_user_invitations_open; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_user_invitations_open ON core_schema.user_invitations USING btree (user_id, purpose) WHERE ((used_at IS NULL) AND (revoked_at IS NULL));

--
-- Name: uq_user_organizations_active; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_user_organizations_active ON core_schema.user_organizations USING btree (user_id, organization_id) WHERE (is_deleted = false);

--
-- Name: uq_user_organizations_one_primary; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_user_organizations_one_primary ON core_schema.user_organizations USING btree (user_id) WHERE (is_primary AND (is_deleted = false));

--
-- Name: uq_user_permissions_user_screen; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_user_permissions_user_screen ON core_schema.user_permissions USING btree (user_id, screen) WHERE (is_deleted = false);

--
-- Name: uq_user_sessions_refresh_hash; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_user_sessions_refresh_hash ON core_schema.user_sessions USING btree (refresh_token_hash) WHERE (refresh_token_hash IS NOT NULL);

--
-- Name: uq_users_email_active; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_users_email_active ON core_schema.users USING btree (lower((email)::text)) WHERE (is_deleted = false);

--
-- Name: uq_users_mobile_active; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_users_mobile_active ON core_schema.users USING btree (mobile) WHERE ((mobile IS NOT NULL) AND (is_deleted = false));

--
-- Name: uq_users_tenant_employee_code; Type: INDEX; Schema: core_schema; Owner: -
--

CREATE UNIQUE INDEX uq_users_tenant_employee_code ON core_schema.users USING btree (tenant_id, employee_code) WHERE ((employee_code IS NOT NULL) AND (is_deleted = false));

--
-- Name: ix_doc_request_items_req; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_doc_request_items_req ON document_schema.document_request_items USING btree (request_id);

--
-- Name: ix_document_folders_organization; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_folders_organization ON document_schema.document_folders USING btree (organization_id);

--
-- Name: ix_document_folders_parent_folder; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_folders_parent_folder ON document_schema.document_folders USING btree (parent_folder_id);

--
-- Name: ix_document_request_items_document; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_request_items_document ON document_schema.document_request_items USING btree (document_id);

--
-- Name: ix_document_requests_engagement; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_requests_engagement ON document_schema.document_requests USING btree (audit_engagement_id) WHERE (audit_engagement_id IS NOT NULL);

--
-- Name: ix_document_requests_organization; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_requests_organization ON document_schema.document_requests USING btree (organization_id);

--
-- Name: ix_document_requests_task; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_requests_task ON document_schema.document_requests USING btree (task_id);

--
-- Name: ix_documents_checksum; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_documents_checksum ON document_schema.documents USING btree (tenant_id, checksum_sha256) WHERE ((checksum_sha256 IS NOT NULL) AND (is_deleted = false));

--
-- Name: ix_documents_filters; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_documents_filters ON document_schema.documents USING btree (tenant_id, organization_id, document_category, financial_year) WHERE (is_deleted = false);

--
-- Name: ix_documents_owner_user; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_documents_owner_user ON document_schema.documents USING btree (tenant_id, owner_user_id) WHERE ((owner_user_id IS NOT NULL) AND (is_deleted = false));

--
-- Name: ix_documents_unfinished; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_documents_unfinished ON document_schema.documents USING btree (created_at) WHERE (upload_status IN ('pending', 'scanning'));

--
-- Name: ix_file_processing_jobs_document; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_file_processing_jobs_document ON document_schema.file_processing_jobs USING btree (document_id);

--
-- Name: ix_parquet_files_conv; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_parquet_files_conv ON document_schema.parquet_files USING btree (tenant_id, conversation_id, dataset_type) WHERE (is_deleted = false);

--
-- Name: ix_parquet_refs_document; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_parquet_refs_document ON document_schema.parquet_record_refs USING btree (document_id) WHERE (document_id IS NOT NULL);

--
-- Name: ix_parquet_refs_file; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_parquet_refs_file ON document_schema.parquet_record_refs USING btree (parquet_file_id);

--
-- Name: ix_parquet_refs_message; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_parquet_refs_message ON document_schema.parquet_record_refs USING btree (message_id) WHERE (message_id IS NOT NULL);

--
-- Name: uq_doc_versions; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_doc_versions ON document_schema.document_versions USING btree (document_id, version_number);

--
-- Name: uq_documents_bucket_key; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_documents_bucket_key ON document_schema.documents USING btree (storage_bucket, file_path) WHERE (storage_bucket IS NOT NULL);

--
-- Name: uq_documents_tenant_code; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_documents_tenant_code ON document_schema.documents USING btree (tenant_id, document_code) WHERE (is_deleted = false);

--
-- Name: uq_docversions_bucket_key; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_docversions_bucket_key ON document_schema.document_versions USING btree (storage_bucket, file_path) WHERE (storage_bucket IS NOT NULL);

--
-- Name: uq_parquet_files_bucket_key; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_parquet_files_bucket_key ON document_schema.parquet_files USING btree (storage_bucket, storage_key) WHERE (is_deleted = false);

--
-- Name: uq_parquet_ref; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_parquet_ref ON document_schema.parquet_record_refs USING btree (parquet_file_id, COALESCE(message_id, '00000000-0000-0000-0000-000000000000'::uuid), COALESCE(document_id, '00000000-0000-0000-0000-000000000000'::uuid));

--
-- Name: ix_notice_responses_document; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notice_responses_document ON notice_schema.notice_responses USING btree (document_id);

--
-- Name: ix_notice_responses_notice; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notice_responses_notice ON notice_schema.notice_responses USING btree (notice_id);

--
-- Name: ix_notice_workflow_history_notice; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notice_workflow_history_notice ON notice_schema.notice_workflow_history USING btree (notice_id);

--
-- Name: ix_notices_organization; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notices_organization ON notice_schema.notices USING btree (organization_id);

--
-- Name: ix_notices_status_due; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notices_status_due ON notice_schema.notices USING btree (tenant_id, status, response_due_date) WHERE (is_deleted = false);

--
-- Name: ix_infrastructure_checks_tenant; Type: INDEX; Schema: platform_schema; Owner: -
--

CREATE INDEX ix_infrastructure_checks_tenant ON platform_schema.infrastructure_checks USING btree (tenant_id, checked_at DESC);

--
-- Name: ix_activity_entity; Type: INDEX; Schema: security_schema; Owner: -
--

CREATE INDEX ix_activity_entity ON security_schema.activity_logs USING btree (entity_type, entity_id, created_at DESC);

--
-- Name: ix_report_instances_template; Type: INDEX; Schema: system_schema; Owner: -
--

CREATE INDEX ix_report_instances_template ON system_schema.report_instances USING btree (template_id);

--
-- Name: uq_system_settings; Type: INDEX; Schema: system_schema; Owner: -
--

CREATE UNIQUE INDEX uq_system_settings ON system_schema.system_settings USING btree (scope, COALESCE(tenant_id, '00000000-0000-0000-0000-000000000000'::uuid), key);

--
-- Name: ix_calendar_owner_date; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_calendar_owner_date ON workflow_schema.calendar_events USING btree (owner_user_id, event_date) WHERE (is_deleted = false);

--
-- Name: ix_calendar_shares_user; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_calendar_shares_user ON workflow_schema.calendar_event_shares USING btree (user_id);

--
-- Name: ix_checklist_items_sub_head; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_checklist_items_sub_head ON workflow_schema.checklist_items USING btree (sub_head_id);

--
-- Name: ix_checklist_sub_heads_checklist; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_checklist_sub_heads_checklist ON workflow_schema.checklist_sub_heads USING btree (checklist_id);

--
-- Name: ix_checklists_organization; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_checklists_organization ON workflow_schema.checklists USING btree (organization_id);

--
-- Name: ix_checklists_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_checklists_task ON workflow_schema.checklists USING btree (task_id);

--
-- Name: ix_comments_parent_comment; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_comments_parent_comment ON workflow_schema.comments USING btree (parent_comment_id);

--
-- Name: ix_notifications_organization; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_notifications_organization ON workflow_schema.notifications USING btree (organization_id);

--
-- Name: ix_notifications_user_read; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_notifications_user_read ON workflow_schema.notifications USING btree (user_id, is_read, created_at DESC) WHERE (is_deleted = false);

--
-- Name: ix_pending_actions_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_pending_actions_task ON workflow_schema.pending_actions USING btree (task_id);

--
-- Name: ix_queries_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_queries_task ON workflow_schema.queries USING btree (task_id);

--
-- Name: ix_task_assignees_user; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_task_assignees_user ON workflow_schema.task_assignees USING btree (user_id) WHERE (removed_at IS NULL);

--
-- Name: ix_task_extension_requests_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_task_extension_requests_task ON workflow_schema.task_extension_requests USING btree (task_id);

--
-- Name: ix_task_reminders_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_task_reminders_task ON workflow_schema.task_reminders USING btree (task_id);

--
-- Name: ix_task_status_history_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_task_status_history_task ON workflow_schema.task_status_history USING btree (task_id);

--
-- Name: ix_tasks_assigned_status; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_tasks_assigned_status ON workflow_schema.tasks USING btree (assigned_to, status) WHERE (is_deleted = false);

--
-- Name: ix_tasks_audit_engagement; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_tasks_audit_engagement ON workflow_schema.tasks USING btree (audit_engagement_id);

--
-- Name: ix_tasks_organization; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_tasks_organization ON workflow_schema.tasks USING btree (organization_id) WHERE (is_deleted = false);

--
-- Name: ix_tasks_tenant_status_due; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_tasks_tenant_status_due ON workflow_schema.tasks USING btree (tenant_id, status, due_date) WHERE (is_deleted = false);

--
-- Name: uq_notification_prefs; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE UNIQUE INDEX uq_notification_prefs ON workflow_schema.notification_preferences USING btree (user_id, event_type, channel);

--
-- Name: uq_task_assignees_active; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE UNIQUE INDEX uq_task_assignees_active ON workflow_schema.task_assignees USING btree (task_id, user_id) WHERE (removed_at IS NULL);

--
-- Name: uq_task_assignees_one_lead; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE UNIQUE INDEX uq_task_assignees_one_lead ON workflow_schema.task_assignees USING btree (task_id) WHERE (is_lead AND (removed_at IS NULL));

--
-- Name: uq_tasks_tenant_code; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE UNIQUE INDEX uq_tasks_tenant_code ON workflow_schema.tasks USING btree (tenant_id, task_code) WHERE (is_deleted = false);

--
-- Name: conversation_participants trg_participants_max_two; Type: TRIGGER; Schema: communication_schema; Owner: -
--

CREATE TRIGGER trg_participants_max_two BEFORE INSERT ON communication_schema.conversation_participants FOR EACH ROW EXECUTE FUNCTION communication_schema.fn_participants_max_two();

--
-- Name: users give_role_id; Type: TRIGGER; Schema: core_schema; Owner: -
--

CREATE TRIGGER give_role_id BEFORE INSERT OR UPDATE OF role_id, employee_code ON core_schema.users FOR EACH ROW EXECUTE FUNCTION core_schema.give_role_id();

--
-- Name: tenants trg_firm_infrastructure_default; Type: TRIGGER; Schema: core_schema; Owner: -
--

CREATE TRIGGER trg_firm_infrastructure_default AFTER INSERT ON core_schema.tenants FOR EACH ROW EXECUTE FUNCTION platform_schema.fn_firm_infrastructure_default();

--
-- Name: tenants trg_tenant_status_sync; Type: TRIGGER; Schema: core_schema; Owner: -
--

CREATE TRIGGER trg_tenant_status_sync BEFORE INSERT OR UPDATE OF is_active, status ON core_schema.tenants FOR EACH ROW EXECUTE FUNCTION core_schema.fn_tenant_status_sync();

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
-- Name: audit_clause_responses audit_clause_responses_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clause_responses audit_clause_responses_organization_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: audit_clause_responses audit_clause_responses_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clause_responses audit_clause_responses_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_clause_responses audit_clause_responses_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clauses audit_clauses_assigned_to_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clauses audit_clauses_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_clauses audit_clauses_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clauses audit_clauses_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_clauses audit_clauses_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_assigned_auditor_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_assigned_auditor_id_fkey FOREIGN KEY (assigned_auditor_id) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_assigned_manager_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_assigned_manager_id_fkey FOREIGN KEY (assigned_manager_id) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_assigned_partner_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_assigned_partner_id_fkey FOREIGN KEY (assigned_partner_id) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_branch_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: audit_engagements audit_engagements_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_engagement_id_fkey FOREIGN KEY (engagement_id) REFERENCES core_schema.engagements(engagement_id);

--
-- Name: audit_engagements audit_engagements_organization_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: audit_engagements audit_engagements_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_engagements audit_engagements_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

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
-- Name: audit_evidence audit_evidence_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_evidence audit_evidence_document_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: audit_evidence audit_evidence_observation_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_observation_id_fkey FOREIGN KEY (observation_id) REFERENCES audit_schema.audit_observations(observation_id);

--
-- Name: audit_evidence audit_evidence_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_evidence audit_evidence_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_evidence audit_evidence_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_evidence audit_evidence_verified_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_observations audit_observations_assigned_to_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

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
-- Name: audit_observations audit_observations_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_observations audit_observations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_observations audit_observations_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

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
-- Name: audit_questionnaire_responses audit_questionnaire_responses_responded_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaire_responses
    ADD CONSTRAINT audit_questionnaire_responses_responded_by_fkey FOREIGN KEY (responded_by) REFERENCES core_schema.users(user_id);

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
-- Name: audit_sign_offs audit_sign_offs_signed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_sign_offs
    ADD CONSTRAINT audit_sign_offs_signed_by_fkey FOREIGN KEY (signed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_stages audit_stages_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_stages
    ADD CONSTRAINT audit_stages_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_stages audit_stages_completed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_stages
    ADD CONSTRAINT audit_stages_completed_by_fkey FOREIGN KEY (completed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_templates audit_templates_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates
    ADD CONSTRAINT audit_templates_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_working_papers audit_working_papers_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: audit_working_papers audit_working_papers_document_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: audit_working_papers audit_working_papers_prepared_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_prepared_by_fkey FOREIGN KEY (prepared_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_working_papers audit_working_papers_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_working_papers audit_working_papers_stage_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_stage_id_fkey FOREIGN KEY (stage_id) REFERENCES audit_schema.audit_stages(stage_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_branch_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_organization_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clause_responses fk_audit_clause_responses_client_of_firm; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT fk_audit_clause_responses_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: audit_clause_responses fk_audit_clause_responses_same_clause; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT fk_audit_clause_responses_same_clause FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses(clause_id, audit_engagement_id);

--
-- Name: audit_engagements fk_audit_engagements_branch_of_client; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT fk_audit_engagements_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: audit_engagements fk_audit_engagements_org_tenant; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT fk_audit_engagements_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: audit_engagements fk_audit_engagements_same_engagement; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT fk_audit_engagements_same_engagement FOREIGN KEY (engagement_id, organization_id) REFERENCES core_schema.engagements(engagement_id, organization_id);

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
-- Name: audit_templates fk_audit_templates_created_by; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates
    ADD CONSTRAINT fk_audit_templates_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_templates fk_audit_templates_updated_by; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates
    ADD CONSTRAINT fk_audit_templates_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_working_papers fk_audit_working_papers_same_stage; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT fk_audit_working_papers_same_stage FOREIGN KEY (stage_id, audit_engagement_id) REFERENCES audit_schema.audit_stages(stage_id, audit_engagement_id);

--
-- Name: custom_audit_clauses fk_custom_audit_clauses_branch_of_client; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT fk_custom_audit_clauses_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: custom_audit_clauses fk_custom_audit_clauses_client_of_firm; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT fk_custom_audit_clauses_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: organization_clause_configurations fk_organization_clause_configurations_branch_of_client; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT fk_organization_clause_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: organization_clause_configurations fk_organization_clause_configurations_client_of_firm; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT fk_organization_clause_configurations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_branch_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_organization_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_template_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_template_id_fkey FOREIGN KEY (template_id) REFERENCES audit_schema.audit_templates(template_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: payments fk_payments_invoice; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.payments
    ADD CONSTRAINT fk_payments_invoice FOREIGN KEY (invoice_id, tenant_id) REFERENCES billing_schema.subscription_invoices(invoice_id, tenant_id);

--
-- Name: subscription_history fk_subscription_history_sub; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_history
    ADD CONSTRAINT fk_subscription_history_sub FOREIGN KEY (subscription_id, tenant_id) REFERENCES billing_schema.subscriptions(subscription_id, tenant_id);

--
-- Name: pan_ledger pan_ledger_reserved_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.pan_ledger
    ADD CONSTRAINT pan_ledger_reserved_by_fkey FOREIGN KEY (reserved_by) REFERENCES core_schema.users(user_id);

--
-- Name: pan_ledger pan_ledger_tenant_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.pan_ledger
    ADD CONSTRAINT pan_ledger_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: payments payments_recorded_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.payments
    ADD CONSTRAINT payments_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES core_schema.users(user_id);

--
-- Name: subscription_history subscription_history_changed_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_history
    ADD CONSTRAINT subscription_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id);

--
-- Name: subscription_invoices subscription_invoices_subscription_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices
    ADD CONSTRAINT subscription_invoices_subscription_id_fkey FOREIGN KEY (subscription_id) REFERENCES billing_schema.subscriptions(subscription_id);

--
-- Name: subscription_invoices subscription_invoices_tenant_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices
    ADD CONSTRAINT subscription_invoices_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: subscriptions subscriptions_created_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: subscriptions subscriptions_plan_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES billing_schema.subscription_plans(plan_id);

--
-- Name: subscriptions subscriptions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: subscriptions subscriptions_updated_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: access_log access_log_conversation_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.access_log
    ADD CONSTRAINT access_log_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id);

--
-- Name: channel_settings channel_settings_tenant_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings
    ADD CONSTRAINT channel_settings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: conversation_participants conversation_participants_conversation_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT conversation_participants_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id);

--
-- Name: conversation_participants conversation_participants_user_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT conversation_participants_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: conversations conversations_branch_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: conversations conversations_organization_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: conversations conversations_task_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: conversations conversations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: access_log fk_access_log_user; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.access_log
    ADD CONSTRAINT fk_access_log_user FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: message_attachments fk_attachments_doc_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT fk_attachments_doc_tenant FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: message_attachments fk_attachments_msg_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT fk_attachments_msg_tenant FOREIGN KEY (message_id, tenant_id) REFERENCES communication_schema.messages(message_id, tenant_id);

--
-- Name: channel_settings fk_channel_settings_updated_by; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings
    ADD CONSTRAINT fk_channel_settings_updated_by FOREIGN KEY (updated_by, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: conversations fk_conversations_assigned_to; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_assigned_to FOREIGN KEY (assigned_to, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: conversations fk_conversations_branch_of_client; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: conversations fk_conversations_client_of_firm; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: conversations fk_conversations_created_by; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_created_by FOREIGN KEY (created_by, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: conversations fk_conversations_engagement; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_engagement FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: messages fk_messages_conv_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT fk_messages_conv_tenant FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id);

--
-- Name: messages fk_messages_document_request; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT fk_messages_document_request FOREIGN KEY (document_request_id) REFERENCES document_schema.document_requests(request_id);

--
-- Name: conversation_participants fk_participants_conv_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT fk_participants_conv_tenant FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id);

--
-- Name: conversation_participants fk_participants_user_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT fk_participants_user_tenant FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: message_attachments message_attachments_document_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT message_attachments_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: message_attachments message_attachments_message_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT message_attachments_message_id_fkey FOREIGN KEY (message_id) REFERENCES communication_schema.messages(message_id);

--
-- Name: messages messages_conversation_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id);

--
-- Name: messages messages_sender_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES core_schema.users(user_id);

--
-- Name: reminder_log reminder_log_message_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.reminder_log
    ADD CONSTRAINT reminder_log_message_id_fkey FOREIGN KEY (message_id) REFERENCES communication_schema.messages(message_id);

--
-- Name: reminder_log reminder_log_request_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.reminder_log
    ADD CONSTRAINT reminder_log_request_id_fkey FOREIGN KEY (request_id) REFERENCES document_schema.document_requests(request_id);

--
-- Name: compliance_master fk_compliance_master_created_by; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.compliance_master
    ADD CONSTRAINT fk_compliance_master_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: compliance_master fk_compliance_master_updated_by; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.compliance_master
    ADD CONSTRAINT fk_compliance_master_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_filings fk_gst_filings_ack_doc; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT fk_gst_filings_ack_doc FOREIGN KEY (acknowledgement_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: gst_filings fk_gst_filings_import_doc; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT fk_gst_filings_import_doc FOREIGN KEY (import_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: gst_registrations fk_gst_registrations_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT fk_gst_registrations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: gst_registrations fk_gst_registrations_certificate; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT fk_gst_registrations_certificate FOREIGN KEY (certificate_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: gst_registrations fk_gst_registrations_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT fk_gst_registrations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: hsn_sac_master fk_hsn_sac_master_created_by; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.hsn_sac_master
    ADD CONSTRAINT fk_hsn_sac_master_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: hsn_sac_master fk_hsn_sac_master_updated_by; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.hsn_sac_master
    ADD CONSTRAINT fk_hsn_sac_master_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations fk_organization_filing_configurations_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT fk_organization_filing_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: organization_filing_configurations fk_organization_filing_configurations_client_of_firm; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT fk_organization_filing_configurations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: portal_credentials fk_portal_credentials_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT fk_portal_credentials_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: portal_credentials fk_portal_credentials_client_of_firm; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT fk_portal_credentials_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: reconciliation_runs fk_recon_runs_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT fk_recon_runs_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: reconciliation_runs fk_reconciliation_runs_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT fk_reconciliation_runs_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tds_configurations fk_tds_configurations_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT fk_tds_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tds_configurations fk_tds_configurations_certificate; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT fk_tds_configurations_certificate FOREIGN KEY (certificate_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: tds_configurations fk_tds_configurations_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT fk_tds_configurations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: tds_deductee_details fk_tds_deductee_details_same_challan; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_deductee_details
    ADD CONSTRAINT fk_tds_deductee_details_same_challan FOREIGN KEY (tds_challan_id, tds_return_id) REFERENCES compliance_schema.tds_challans(tds_challan_id, tds_return_id);

--
-- Name: tds_returns fk_tds_returns_ack_doc; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_ack_doc FOREIGN KEY (acknowledgement_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: tds_returns fk_tds_returns_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tds_returns fk_tds_returns_fvu_doc; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_fvu_doc FOREIGN KEY (fvu_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: tds_returns fk_tds_returns_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: tds_returns fk_tds_returns_same_config; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_same_config FOREIGN KEY (tds_configuration_id, organization_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id, organization_id);

--
-- Name: tds_transactions fk_tds_transactions_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT fk_tds_transactions_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tds_transactions fk_tds_transactions_client_of_firm; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT fk_tds_transactions_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: tds_transactions fk_tds_transactions_same_config; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT fk_tds_transactions_same_config FOREIGN KEY (tds_configuration_id, organization_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id, organization_id);

--
-- Name: tds_transactions fk_tds_transactions_same_vendor; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT fk_tds_transactions_same_vendor FOREIGN KEY (vendor_id, organization_id) REFERENCES compliance_schema.vendors(vendor_id, organization_id);

--
-- Name: vendors fk_vendors_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT fk_vendors_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: vendors fk_vendors_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT fk_vendors_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: gst_challans gst_challans_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_challans
    ADD CONSTRAINT gst_challans_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_filings gst_filings_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_filings gst_filings_gst_registration_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_gst_registration_id_fkey FOREIGN KEY (gst_registration_id) REFERENCES compliance_schema.gst_registrations(gst_registration_id);

--
-- Name: gst_filings gst_filings_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: gst_filings gst_filings_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_reconciliation_items gst_reconciliation_items_run_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_reconciliation_items
    ADD CONSTRAINT gst_reconciliation_items_run_id_fkey FOREIGN KEY (run_id) REFERENCES compliance_schema.reconciliation_runs(run_id);

--
-- Name: gst_registrations gst_registrations_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: gst_registrations gst_registrations_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_registrations gst_registrations_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: gst_registrations gst_registrations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: gst_registrations gst_registrations_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_return_3b_entries gst_return_3b_entries_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_3b_entries
    ADD CONSTRAINT gst_return_3b_entries_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_return_annual_entries gst_return_annual_entries_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_annual_entries
    ADD CONSTRAINT gst_return_annual_entries_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_return_b2b_invoices gst_return_b2b_invoices_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2b_invoices
    ADD CONSTRAINT gst_return_b2b_invoices_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_return_b2cl_invoices gst_return_b2cl_invoices_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2cl_invoices
    ADD CONSTRAINT gst_return_b2cl_invoices_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_return_b2cs_items gst_return_b2cs_items_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_b2cs_items
    ADD CONSTRAINT gst_return_b2cs_items_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_return_credit_debit_notes gst_return_credit_debit_notes_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_credit_debit_notes
    ADD CONSTRAINT gst_return_credit_debit_notes_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_return_documents_issued gst_return_documents_issued_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_documents_issued
    ADD CONSTRAINT gst_return_documents_issued_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_return_exempt_supplies gst_return_exempt_supplies_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_exempt_supplies
    ADD CONSTRAINT gst_return_exempt_supplies_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_return_hsn_summary gst_return_hsn_summary_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_return_hsn_summary
    ADD CONSTRAINT gst_return_hsn_summary_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_tds_challans gst_tds_challans_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_tds_challans
    ADD CONSTRAINT gst_tds_challans_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: organization_filing_configurations organization_filing_configuration_default_approver_user_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configuration_default_approver_user_id_fkey FOREIGN KEY (default_approver_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations organization_filing_configuration_default_reviewer_user_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configuration_default_reviewer_user_id_fkey FOREIGN KEY (default_reviewer_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: portal_credentials portal_credentials_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: portal_credentials portal_credentials_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: portal_credentials portal_credentials_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: portal_credentials portal_credentials_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: portal_credentials portal_credentials_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: reconciliation_runs reconciliation_runs_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: reconciliation_runs reconciliation_runs_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: reconciliation_runs reconciliation_runs_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: reconciliation_runs reconciliation_runs_source_document_id_a_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_source_document_id_a_fkey FOREIGN KEY (source_document_id_a) REFERENCES document_schema.documents(document_id);

--
-- Name: reconciliation_runs reconciliation_runs_source_document_id_b_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_source_document_id_b_fkey FOREIGN KEY (source_document_id_b) REFERENCES document_schema.documents(document_id);

--
-- Name: reconciliation_runs reconciliation_runs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: reconciliation_runs reconciliation_runs_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_challans tds_challans_tds_return_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_challans
    ADD CONSTRAINT tds_challans_tds_return_id_fkey FOREIGN KEY (tds_return_id) REFERENCES compliance_schema.tds_returns(tds_return_id);

--
-- Name: tds_configurations tds_configurations_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: tds_configurations tds_configurations_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_configurations tds_configurations_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: tds_configurations tds_configurations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: tds_configurations tds_configurations_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_deductee_details tds_deductee_details_tds_challan_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_deductee_details
    ADD CONSTRAINT tds_deductee_details_tds_challan_id_fkey FOREIGN KEY (tds_challan_id) REFERENCES compliance_schema.tds_challans(tds_challan_id);

--
-- Name: tds_deductee_details tds_deductee_details_tds_return_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_deductee_details
    ADD CONSTRAINT tds_deductee_details_tds_return_id_fkey FOREIGN KEY (tds_return_id) REFERENCES compliance_schema.tds_returns(tds_return_id);

--
-- Name: tds_reconciliation_items tds_reconciliation_items_run_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_reconciliation_items
    ADD CONSTRAINT tds_reconciliation_items_run_id_fkey FOREIGN KEY (run_id) REFERENCES compliance_schema.reconciliation_runs(run_id);

--
-- Name: tds_returns tds_returns_assigned_to_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: tds_returns tds_returns_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: tds_returns tds_returns_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: tds_returns tds_returns_tds_configuration_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_tds_configuration_id_fkey FOREIGN KEY (tds_configuration_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id);

--
-- Name: tds_returns tds_returns_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: tds_transactions tds_transactions_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: tds_transactions tds_transactions_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_transactions tds_transactions_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: tds_transactions tds_transactions_tds_configuration_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_tds_configuration_id_fkey FOREIGN KEY (tds_configuration_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id);

--
-- Name: tds_transactions tds_transactions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: tds_transactions tds_transactions_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_transactions tds_transactions_vendor_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_vendor_id_fkey FOREIGN KEY (vendor_id) REFERENCES compliance_schema.vendors(vendor_id);

--
-- Name: vendors vendors_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: vendors vendors_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: vendors vendors_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: vendors vendors_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: vendors vendors_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: branches branches_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.branches
    ADD CONSTRAINT branches_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: branches branches_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.branches
    ADD CONSTRAINT branches_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: branches branches_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.branches
    ADD CONSTRAINT branches_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: branches branches_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.branches
    ADD CONSTRAINT branches_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: client_notes client_notes_branch_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT client_notes_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: client_notes client_notes_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT client_notes_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: client_notes client_notes_engagement_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT client_notes_engagement_id_fkey FOREIGN KEY (engagement_id) REFERENCES core_schema.engagements(engagement_id);

--
-- Name: client_notes client_notes_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT client_notes_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: client_notes client_notes_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT client_notes_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: client_notes client_notes_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT client_notes_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: engagements engagements_assigned_partner_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT engagements_assigned_partner_id_fkey FOREIGN KEY (assigned_partner_id) REFERENCES core_schema.users(user_id);

--
-- Name: engagements engagements_branch_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT engagements_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: engagements engagements_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT engagements_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: engagements engagements_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT engagements_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: engagements engagements_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT engagements_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: engagements engagements_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT engagements_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: financial_years financial_years_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.financial_years
    ADD CONSTRAINT financial_years_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: branches fk_branches_org_tenant; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.branches
    ADD CONSTRAINT fk_branches_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: client_notes fk_client_notes_branch_of_client; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT fk_client_notes_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: client_notes fk_client_notes_client_of_firm; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT fk_client_notes_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: client_notes fk_client_notes_same_engagement; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.client_notes
    ADD CONSTRAINT fk_client_notes_same_engagement FOREIGN KEY (engagement_id, organization_id) REFERENCES core_schema.engagements(engagement_id, organization_id);

--
-- Name: engagements fk_engagements_branch_of_client; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT fk_engagements_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: engagements fk_engagements_org_tenant; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.engagements
    ADD CONSTRAINT fk_engagements_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: financial_years fk_financial_years_closed_by; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.financial_years
    ADD CONSTRAINT fk_financial_years_closed_by FOREIGN KEY (closed_by, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: key_management_persons fk_key_management_persons_branch_of_client; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.key_management_persons
    ADD CONSTRAINT fk_key_management_persons_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: onboarding_status fk_onboarding_status_branch_of_client; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status
    ADD CONSTRAINT fk_onboarding_status_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: onboarding_status fk_onboarding_status_owner; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status
    ADD CONSTRAINT fk_onboarding_status_owner FOREIGN KEY (onboarding_owner) REFERENCES core_schema.users(user_id);

--
-- Name: organization_registrations fk_org_registrations_document; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT fk_org_registrations_document FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: organization_registrations fk_org_registrations_org_tenant; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT fk_org_registrations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: organization_addresses fk_organization_addresses_branch_of_client; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_addresses
    ADD CONSTRAINT fk_organization_addresses_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: organization_bank_accounts fk_organization_bank_accounts_branch_of_client; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_bank_accounts
    ADD CONSTRAINT fk_organization_bank_accounts_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: organization_bank_accounts fk_organization_bank_accounts_client_of_firm; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_bank_accounts
    ADD CONSTRAINT fk_organization_bank_accounts_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: organization_contacts fk_organization_contacts_branch_of_client; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_contacts
    ADD CONSTRAINT fk_organization_contacts_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: organization_contacts fk_organization_contacts_client_of_firm; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_contacts
    ADD CONSTRAINT fk_organization_contacts_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: organization_registrations fk_organization_registrations_branch_of_client; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT fk_organization_registrations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: roles fk_roles_created_by; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.roles
    ADD CONSTRAINT fk_roles_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: roles fk_roles_updated_by; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.roles
    ADD CONSTRAINT fk_roles_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: tenants fk_tenants_created_by; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT fk_tenants_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: tenants fk_tenants_updated_by; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.tenants
    ADD CONSTRAINT fk_tenants_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: user_invitations fk_user_invitations_user; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_invitations
    ADD CONSTRAINT fk_user_invitations_user FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: user_mfa fk_user_mfa_user; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_mfa
    ADD CONSTRAINT fk_user_mfa_user FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: user_organizations fk_user_organizations_org_tenant; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_organizations
    ADD CONSTRAINT fk_user_organizations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: users fk_users_reports_to_same_firm; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.users
    ADD CONSTRAINT fk_users_reports_to_same_firm FOREIGN KEY (reports_to, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: key_management_persons key_management_persons_branch_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.key_management_persons
    ADD CONSTRAINT key_management_persons_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: key_management_persons key_management_persons_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.key_management_persons
    ADD CONSTRAINT key_management_persons_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: key_management_persons key_management_persons_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.key_management_persons
    ADD CONSTRAINT key_management_persons_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: key_management_persons key_management_persons_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.key_management_persons
    ADD CONSTRAINT key_management_persons_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: onboarding_status onboarding_status_branch_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status
    ADD CONSTRAINT onboarding_status_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: onboarding_status onboarding_status_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status
    ADD CONSTRAINT onboarding_status_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: onboarding_status onboarding_status_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status
    ADD CONSTRAINT onboarding_status_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: onboarding_status onboarding_status_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status
    ADD CONSTRAINT onboarding_status_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id);

--
-- Name: onboarding_status onboarding_status_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.onboarding_status
    ADD CONSTRAINT onboarding_status_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_addresses organization_addresses_branch_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_addresses
    ADD CONSTRAINT organization_addresses_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: organization_addresses organization_addresses_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_addresses
    ADD CONSTRAINT organization_addresses_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_addresses organization_addresses_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_addresses
    ADD CONSTRAINT organization_addresses_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: organization_addresses organization_addresses_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_addresses
    ADD CONSTRAINT organization_addresses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_bank_accounts organization_bank_accounts_branch_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_bank_accounts
    ADD CONSTRAINT organization_bank_accounts_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: organization_bank_accounts organization_bank_accounts_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_bank_accounts
    ADD CONSTRAINT organization_bank_accounts_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: organization_bank_accounts organization_bank_accounts_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_bank_accounts
    ADD CONSTRAINT organization_bank_accounts_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: organization_contacts organization_contacts_branch_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_contacts
    ADD CONSTRAINT organization_contacts_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: organization_contacts organization_contacts_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_contacts
    ADD CONSTRAINT organization_contacts_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: organization_contacts organization_contacts_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_contacts
    ADD CONSTRAINT organization_contacts_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: organization_registrations organization_registrations_branch_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT organization_registrations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: organization_registrations organization_registrations_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT organization_registrations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_registrations organization_registrations_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT organization_registrations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: organization_registrations organization_registrations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT organization_registrations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: organization_registrations organization_registrations_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT organization_registrations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: organizations organizations_assigned_article_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT organizations_assigned_article_id_fkey FOREIGN KEY (assigned_article_id) REFERENCES core_schema.users(user_id);

--
-- Name: organizations organizations_assigned_auditor_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT organizations_assigned_auditor_id_fkey FOREIGN KEY (assigned_auditor_id) REFERENCES core_schema.users(user_id);

--
-- Name: organizations organizations_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT organizations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: organizations organizations_escalation_manager_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT organizations_escalation_manager_id_fkey FOREIGN KEY (escalation_manager_id) REFERENCES core_schema.users(user_id);

--
-- Name: organizations organizations_relationship_manager_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT organizations_relationship_manager_id_fkey FOREIGN KEY (relationship_manager_id) REFERENCES core_schema.users(user_id);

--
-- Name: organizations organizations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT organizations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: organizations organizations_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organizations
    ADD CONSTRAINT organizations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: user_invitations user_invitations_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_invitations
    ADD CONSTRAINT user_invitations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: user_organizations user_organizations_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_organizations
    ADD CONSTRAINT user_organizations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: user_organizations user_organizations_organization_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_organizations
    ADD CONSTRAINT user_organizations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: user_organizations user_organizations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_organizations
    ADD CONSTRAINT user_organizations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: user_organizations user_organizations_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_organizations
    ADD CONSTRAINT user_organizations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: user_organizations user_organizations_user_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_organizations
    ADD CONSTRAINT user_organizations_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: user_permissions user_permissions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_permissions
    ADD CONSTRAINT user_permissions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: user_permissions user_permissions_user_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_permissions
    ADD CONSTRAINT user_permissions_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: user_sessions user_sessions_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_sessions
    ADD CONSTRAINT user_sessions_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: user_sessions user_sessions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_sessions
    ADD CONSTRAINT user_sessions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: user_sessions user_sessions_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_sessions
    ADD CONSTRAINT user_sessions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: user_sessions user_sessions_user_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.user_sessions
    ADD CONSTRAINT user_sessions_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: users users_created_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.users
    ADD CONSTRAINT users_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: users users_role_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.users
    ADD CONSTRAINT users_role_id_fkey FOREIGN KEY (role_id) REFERENCES core_schema.roles(role_id);

--
-- Name: users users_tenant_id_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.users
    ADD CONSTRAINT users_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: users users_updated_by_fkey; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.users
    ADD CONSTRAINT users_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_folders document_folders_branch_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: document_folders document_folders_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_folders document_folders_organization_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: document_folders document_folders_parent_folder_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_parent_folder_id_fkey FOREIGN KEY (parent_folder_id) REFERENCES document_schema.document_folders(folder_id);

--
-- Name: document_folders document_folders_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: document_request_items document_request_items_document_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_request_items
    ADD CONSTRAINT document_request_items_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: document_request_items document_request_items_request_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_request_items
    ADD CONSTRAINT document_request_items_request_id_fkey FOREIGN KEY (request_id) REFERENCES document_schema.document_requests(request_id);

--
-- Name: document_requests document_requests_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: document_requests document_requests_branch_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: document_requests document_requests_organization_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: document_requests document_requests_requested_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_requests document_requests_task_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: document_requests document_requests_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: document_versions document_versions_approved_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_versions document_versions_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_versions document_versions_document_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: document_versions document_versions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: document_versions document_versions_updated_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_versions document_versions_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id);

--
-- Name: documents documents_branch_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: documents documents_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: documents documents_organization_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: documents documents_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: documents documents_updated_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: documents documents_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id);

--
-- Name: file_processing_jobs file_processing_jobs_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: file_processing_jobs file_processing_jobs_document_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: file_processing_jobs file_processing_jobs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: file_processing_jobs file_processing_jobs_updated_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_folders fk_document_folders_branch_of_client; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT fk_document_folders_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: document_folders fk_document_folders_client_of_firm; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT fk_document_folders_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: document_requests fk_document_requests_branch_of_client; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT fk_document_requests_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: document_requests fk_document_requests_client_of_firm; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT fk_document_requests_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: documents fk_documents_branch_of_client; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT fk_documents_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: documents fk_documents_financial_year; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT fk_documents_financial_year FOREIGN KEY (tenant_id, financial_year) REFERENCES core_schema.financial_years(tenant_id, year_code);

--
-- Name: documents fk_documents_org_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT fk_documents_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: documents fk_documents_owner_user; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT fk_documents_owner_user FOREIGN KEY (owner_user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: parquet_files fk_parquet_client; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT fk_parquet_client FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: parquet_files fk_parquet_files_conv_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT fk_parquet_files_conv_tenant FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id);

--
-- Name: parquet_record_refs fk_parquet_ref_doc_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT fk_parquet_ref_doc_tenant FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: parquet_record_refs fk_parquet_ref_file_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT fk_parquet_ref_file_tenant FOREIGN KEY (parquet_file_id, tenant_id) REFERENCES document_schema.parquet_files(parquet_file_id, tenant_id);

--
-- Name: parquet_record_refs fk_parquet_ref_msg_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT fk_parquet_ref_msg_tenant FOREIGN KEY (message_id, tenant_id) REFERENCES communication_schema.messages(message_id, tenant_id);

--
-- Name: parquet_files fk_parquet_user; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT fk_parquet_user FOREIGN KEY (owner_user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: parquet_files fk_parquet_year; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT fk_parquet_year FOREIGN KEY (tenant_id, financial_year) REFERENCES core_schema.financial_years(tenant_id, year_code);

--
-- Name: parquet_files parquet_files_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT parquet_files_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: parquet_files parquet_files_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT parquet_files_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: parquet_record_refs parquet_record_refs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT parquet_record_refs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: notices fk_notices_branch_of_client; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT fk_notices_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: notices fk_notices_org_tenant; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT fk_notices_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: notice_responses notice_responses_document_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses
    ADD CONSTRAINT notice_responses_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: notice_responses notice_responses_filed_by_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses
    ADD CONSTRAINT notice_responses_filed_by_fkey FOREIGN KEY (filed_by) REFERENCES core_schema.users(user_id);

--
-- Name: notice_responses notice_responses_notice_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses
    ADD CONSTRAINT notice_responses_notice_id_fkey FOREIGN KEY (notice_id) REFERENCES notice_schema.notices(notice_id);

--
-- Name: notice_workflow_history notice_workflow_history_changed_by_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_workflow_history
    ADD CONSTRAINT notice_workflow_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id);

--
-- Name: notice_workflow_history notice_workflow_history_notice_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_workflow_history
    ADD CONSTRAINT notice_workflow_history_notice_id_fkey FOREIGN KEY (notice_id) REFERENCES notice_schema.notices(notice_id);

--
-- Name: notices notices_assigned_to_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: notices notices_branch_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: notices notices_organization_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: notices notices_tenant_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: firm_infrastructure firm_infrastructure_tenant_id_fkey; Type: FK CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure
    ADD CONSTRAINT firm_infrastructure_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: firm_infrastructure firm_infrastructure_updated_by_fkey; Type: FK CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure
    ADD CONSTRAINT firm_infrastructure_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: infrastructure_checks infrastructure_checks_checked_by_fkey; Type: FK CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.infrastructure_checks
    ADD CONSTRAINT infrastructure_checks_checked_by_fkey FOREIGN KEY (checked_by) REFERENCES core_schema.users(user_id);

--
-- Name: infrastructure_checks infrastructure_checks_tenant_id_fkey; Type: FK CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.infrastructure_checks
    ADD CONSTRAINT infrastructure_checks_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: activity_logs activity_logs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.activity_logs
    ADD CONSTRAINT activity_logs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: activity_logs activity_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.activity_logs
    ADD CONSTRAINT activity_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: audit_logs audit_logs_created_by_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_logs audit_logs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_logs audit_logs_updated_by_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_logs audit_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: email_templates email_templates_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.email_templates
    ADD CONSTRAINT email_templates_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: report_instances fk_report_instances_document; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT fk_report_instances_document FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: report_instances report_instances_generated_by_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT report_instances_generated_by_fkey FOREIGN KEY (generated_by) REFERENCES core_schema.users(user_id);

--
-- Name: report_instances report_instances_template_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT report_instances_template_id_fkey FOREIGN KEY (template_id) REFERENCES system_schema.report_templates(template_id);

--
-- Name: report_instances report_instances_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT report_instances_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: report_templates report_templates_created_by_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_templates
    ADD CONSTRAINT report_templates_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: report_templates report_templates_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_templates
    ADD CONSTRAINT report_templates_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: scheduled_jobs scheduled_jobs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.scheduled_jobs
    ADD CONSTRAINT scheduled_jobs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: system_settings system_settings_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.system_settings
    ADD CONSTRAINT system_settings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: system_settings system_settings_updated_by_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.system_settings
    ADD CONSTRAINT system_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: approval_requests approval_requests_requested_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id);

--
-- Name: approval_requests approval_requests_resolved_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id);

--
-- Name: approval_requests approval_requests_target_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: approval_requests approval_requests_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: calendar_event_shares calendar_event_shares_event_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares
    ADD CONSTRAINT calendar_event_shares_event_id_fkey FOREIGN KEY (event_id) REFERENCES workflow_schema.calendar_events(event_id);

--
-- Name: calendar_event_shares calendar_event_shares_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares
    ADD CONSTRAINT calendar_event_shares_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: calendar_events calendar_events_owner_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_events
    ADD CONSTRAINT calendar_events_owner_user_id_fkey FOREIGN KEY (owner_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: calendar_events calendar_events_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_events
    ADD CONSTRAINT calendar_events_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: checklist_assignees checklist_assignees_checklist_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_assignees
    ADD CONSTRAINT checklist_assignees_checklist_id_fkey FOREIGN KEY (checklist_id) REFERENCES workflow_schema.checklists(checklist_id);

--
-- Name: checklist_assignees checklist_assignees_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_assignees
    ADD CONSTRAINT checklist_assignees_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: checklist_items checklist_items_done_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_items
    ADD CONSTRAINT checklist_items_done_by_fkey FOREIGN KEY (done_by) REFERENCES core_schema.users(user_id);

--
-- Name: checklist_items checklist_items_sub_head_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_items
    ADD CONSTRAINT checklist_items_sub_head_id_fkey FOREIGN KEY (sub_head_id) REFERENCES workflow_schema.checklist_sub_heads(sub_head_id);

--
-- Name: checklist_sub_heads checklist_sub_heads_checklist_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_sub_heads
    ADD CONSTRAINT checklist_sub_heads_checklist_id_fkey FOREIGN KEY (checklist_id) REFERENCES workflow_schema.checklists(checklist_id);

--
-- Name: checklists checklists_created_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: checklists checklists_organization_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: checklists checklists_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: checklists checklists_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: comments comments_parent_comment_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments
    ADD CONSTRAINT comments_parent_comment_id_fkey FOREIGN KEY (parent_comment_id) REFERENCES workflow_schema.comments(comment_id);

--
-- Name: comments comments_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments
    ADD CONSTRAINT comments_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: comments comments_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments
    ADD CONSTRAINT comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: checklists fk_checklists_client_of_firm; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT fk_checklists_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: notifications fk_notifications_branch_of_client; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT fk_notifications_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: notifications fk_notifications_client_of_firm; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT fk_notifications_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: tasks fk_tasks_branch_of_client; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT fk_tasks_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tasks fk_tasks_org_tenant; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT fk_tasks_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: notification_preferences notification_preferences_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notification_preferences
    ADD CONSTRAINT notification_preferences_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: notification_preferences notification_preferences_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notification_preferences
    ADD CONSTRAINT notification_preferences_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: notifications notifications_branch_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: notifications notifications_created_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: notifications notifications_organization_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: notifications notifications_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: notifications notifications_updated_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: notifications notifications_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: pending_actions pending_actions_assigned_to_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: pending_actions pending_actions_requested_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id);

--
-- Name: pending_actions pending_actions_resolved_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id);

--
-- Name: pending_actions pending_actions_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: pending_actions pending_actions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: personal_items personal_items_owner_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.personal_items
    ADD CONSTRAINT personal_items_owner_user_id_fkey FOREIGN KEY (owner_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: personal_items personal_items_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.personal_items
    ADD CONSTRAINT personal_items_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: queries queries_assigned_to_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: queries queries_raised_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_raised_by_fkey FOREIGN KEY (raised_by) REFERENCES core_schema.users(user_id);

--
-- Name: queries queries_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: queries queries_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: task_assignees task_assignees_assigned_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees
    ADD CONSTRAINT task_assignees_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES core_schema.users(user_id);

--
-- Name: task_assignees task_assignees_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees
    ADD CONSTRAINT task_assignees_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: task_assignees task_assignees_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees
    ADD CONSTRAINT task_assignees_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: task_extension_requests task_extension_requests_requested_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests
    ADD CONSTRAINT task_extension_requests_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id);

--
-- Name: task_extension_requests task_extension_requests_resolved_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests
    ADD CONSTRAINT task_extension_requests_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id);

--
-- Name: task_extension_requests task_extension_requests_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests
    ADD CONSTRAINT task_extension_requests_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: task_reminders task_reminders_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_reminders
    ADD CONSTRAINT task_reminders_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: task_reminders task_reminders_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_reminders
    ADD CONSTRAINT task_reminders_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: task_status_history task_status_history_changed_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_status_history
    ADD CONSTRAINT task_status_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id);

--
-- Name: task_status_history task_status_history_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_status_history
    ADD CONSTRAINT task_status_history_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: tasks tasks_assigned_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_assigned_to_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: tasks tasks_branch_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: tasks tasks_created_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_escalated_to_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_escalated_to_fkey FOREIGN KEY (escalated_to) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_organization_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: tasks tasks_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: tasks tasks_updated_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

COMMIT;
