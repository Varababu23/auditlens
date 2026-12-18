-- =====================================================================
-- 01_core_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for core_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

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
-- Name: branches_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.branches_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: engagements_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.engagements_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: key_management_persons_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.key_management_persons_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: organization_addresses_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.organization_addresses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: organization_contacts_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.organization_contacts_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: organizations_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.organizations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: tenants_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.tenants_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: user_mfa_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.user_mfa_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: user_permissions_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.user_permissions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: users_number; Type: SEQUENCE; Schema: core_schema; Owner: -
--

CREATE SEQUENCE core_schema.users_number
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
-- Name: client_notes_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.client_notes_number OWNED BY core_schema.client_notes.note_id;

--
-- Name: engagements_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.engagements_number OWNED BY core_schema.engagements.engagement_id;

--
-- Name: financial_years_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.financial_years_number OWNED BY core_schema.financial_years.financial_year_id;

--
-- Name: key_management_persons_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.key_management_persons_number OWNED BY core_schema.key_management_persons.kmp_id;

--
-- Name: onboarding_status_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.onboarding_status_number OWNED BY core_schema.onboarding_status.onboarding_status_id;

--
-- Name: organization_addresses_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organization_addresses_number OWNED BY core_schema.organization_addresses.address_id;

--
-- Name: organization_bank_accounts_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organization_bank_accounts_number OWNED BY core_schema.organization_bank_accounts.bank_account_id;

--
-- Name: organization_contacts_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organization_contacts_number OWNED BY core_schema.organization_contacts.contact_id;

--
-- Name: organization_registrations_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organization_registrations_number OWNED BY core_schema.organization_registrations.registration_id;

--
-- Name: organizations_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.organizations_number OWNED BY core_schema.organizations.organization_id;

--
-- Name: roles_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.roles_number OWNED BY core_schema.roles.role_id;

--
-- Name: tenants_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.tenants_number OWNED BY core_schema.tenants.tenant_id;

--
-- Name: user_invitations_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_invitations_number OWNED BY core_schema.user_invitations.invitation_id;

--
-- Name: user_mfa_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_mfa_number OWNED BY core_schema.user_mfa.mfa_id;

--
-- Name: user_organizations_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_organizations_number OWNED BY core_schema.user_organizations.user_organization_id;

--
-- Name: user_permissions_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_permissions_number OWNED BY core_schema.user_permissions.permission_id;

--
-- Name: user_sessions_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.user_sessions_number OWNED BY core_schema.user_sessions.session_id;

--
-- Name: users_number; Type: SEQUENCE OWNED BY; Schema: core_schema; Owner: -
--

ALTER SEQUENCE core_schema.users_number OWNED BY core_schema.users.user_id;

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
-- Name: FUNCTION next_id(counter regclass); Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON FUNCTION core_schema.next_id(counter regclass) IS 'Next simple id of a table: 1, 2, 3 ... written as a uuid';

--
-- Name: TABLE financial_years; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON TABLE core_schema.financial_years IS 'The financial years of a firm. Nothing can be added, replaced or deleted in a closed year; reading always works. Managed with backend/scripts/financial_year.py';

--
-- Name: COLUMN financial_years.is_current; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.financial_years.is_current IS 'The year for uploads where nobody chooses one: chat files, templates, requested documents';

--
-- Name: COLUMN organizations.storage_folder; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.organizations.storage_folder IS 'Name of the S3 folder. Set at the first upload and never changed, also when the name changes';

--
-- Name: COLUMN roles.last_user_number; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.roles.last_user_number IS 'Last number given to a user of this role (12 = adm_012)';

--
-- Name: COLUMN tenants.storage_folder; Type: COMMENT; Schema: core_schema; Owner: -
--

COMMENT ON COLUMN core_schema.tenants.storage_folder IS 'Name of the S3 folder. Set at the first upload and never changed, also when the name changes';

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
-- Name: users give_role_id; Type: TRIGGER; Schema: core_schema; Owner: -
--

CREATE TRIGGER give_role_id BEFORE INSERT OR UPDATE OF role_id, employee_code ON core_schema.users FOR EACH ROW EXECUTE FUNCTION core_schema.give_role_id();

--
-- Name: tenants trg_tenant_status_sync; Type: TRIGGER; Schema: core_schema; Owner: -
--

CREATE TRIGGER trg_tenant_status_sync BEFORE INSERT OR UPDATE OF is_active, status ON core_schema.tenants FOR EACH ROW EXECUTE FUNCTION core_schema.fn_tenant_status_sync();

COMMIT;
