-- =====================================================================
-- 04_compliance_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for compliance_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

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
-- Name: compliance_master_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.compliance_master_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: gst_filings_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_filings_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: gst_registrations_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_registrations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: gst_return_annual_entries_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_annual_entries_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: gst_return_b2cl_invoices_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_b2cl_invoices_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: gst_return_credit_debit_notes_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_credit_debit_notes_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: gst_return_exempt_supplies_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_return_exempt_supplies_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: gst_tds_challans_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.gst_tds_challans_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: organization_filing_configurations_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.organization_filing_configurations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: reconciliation_runs_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.reconciliation_runs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: tds_configurations_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_configurations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: tds_reconciliation_items_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_reconciliation_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: tds_section_master_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.tds_section_master_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: vendors_number; Type: SEQUENCE; Schema: compliance_schema; Owner: -
--

CREATE SEQUENCE compliance_schema.vendors_number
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
-- Name: gst_challans_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_challans_number OWNED BY compliance_schema.gst_challans.challan_id;

--
-- Name: gst_filings_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_filings_number OWNED BY compliance_schema.gst_filings.filing_id;

--
-- Name: gst_reconciliation_items_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_reconciliation_items_number OWNED BY compliance_schema.gst_reconciliation_items.item_id;

--
-- Name: gst_registrations_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_registrations_number OWNED BY compliance_schema.gst_registrations.gst_registration_id;

--
-- Name: gst_return_3b_entries_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_3b_entries_number OWNED BY compliance_schema.gst_return_3b_entries.entry_id;

--
-- Name: gst_return_annual_entries_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_annual_entries_number OWNED BY compliance_schema.gst_return_annual_entries.annual_entry_id;

--
-- Name: gst_return_b2b_invoices_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_b2b_invoices_number OWNED BY compliance_schema.gst_return_b2b_invoices.invoice_line_id;

--
-- Name: gst_return_b2cl_invoices_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_b2cl_invoices_number OWNED BY compliance_schema.gst_return_b2cl_invoices.b2cl_id;

--
-- Name: gst_return_b2cs_items_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_b2cs_items_number OWNED BY compliance_schema.gst_return_b2cs_items.b2cs_item_id;

--
-- Name: gst_return_credit_debit_notes_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_credit_debit_notes_number OWNED BY compliance_schema.gst_return_credit_debit_notes.note_line_id;

--
-- Name: gst_return_documents_issued_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_documents_issued_number OWNED BY compliance_schema.gst_return_documents_issued.doc_issued_id;

--
-- Name: gst_return_exempt_supplies_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_exempt_supplies_number OWNED BY compliance_schema.gst_return_exempt_supplies.exempt_id;

--
-- Name: gst_return_hsn_summary_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_return_hsn_summary_number OWNED BY compliance_schema.gst_return_hsn_summary.hsn_summary_id;

--
-- Name: gst_tds_challans_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.gst_tds_challans_number OWNED BY compliance_schema.gst_tds_challans.gst_tds_challan_id;

--
-- Name: hsn_sac_master_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.hsn_sac_master_number OWNED BY compliance_schema.hsn_sac_master.hsn_sac_id;

--
-- Name: organization_filing_configurations_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.organization_filing_configurations_number OWNED BY compliance_schema.organization_filing_configurations.filing_configuration_id;

--
-- Name: portal_credentials_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.portal_credentials_number OWNED BY compliance_schema.portal_credentials.credential_id;

--
-- Name: reconciliation_runs_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.reconciliation_runs_number OWNED BY compliance_schema.reconciliation_runs.run_id;

--
-- Name: tds_challans_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_challans_number OWNED BY compliance_schema.tds_challans.tds_challan_id;

--
-- Name: tds_configurations_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_configurations_number OWNED BY compliance_schema.tds_configurations.tds_configuration_id;

--
-- Name: tds_deductee_details_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_deductee_details_number OWNED BY compliance_schema.tds_deductee_details.deductee_id;

--
-- Name: tds_reconciliation_items_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_reconciliation_items_number OWNED BY compliance_schema.tds_reconciliation_items.item_id;

--
-- Name: tds_returns_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_returns_number OWNED BY compliance_schema.tds_returns.tds_return_id;

--
-- Name: tds_section_master_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_section_master_number OWNED BY compliance_schema.tds_section_master.section_id;

--
-- Name: tds_transactions_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.tds_transactions_number OWNED BY compliance_schema.tds_transactions.tds_transaction_id;

--
-- Name: vendors_number; Type: SEQUENCE OWNED BY; Schema: compliance_schema; Owner: -
--

ALTER SEQUENCE compliance_schema.vendors_number OWNED BY compliance_schema.vendors.vendor_id;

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
-- Name: tds_deductee_details fk_tds_deductee_details_same_challan; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_deductee_details
    ADD CONSTRAINT fk_tds_deductee_details_same_challan FOREIGN KEY (tds_challan_id, tds_return_id) REFERENCES compliance_schema.tds_challans(tds_challan_id, tds_return_id);

--
-- Name: tds_returns fk_tds_returns_same_config; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_same_config FOREIGN KEY (tds_configuration_id, organization_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id, organization_id);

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
-- Name: gst_challans gst_challans_filing_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_challans
    ADD CONSTRAINT gst_challans_filing_id_fkey FOREIGN KEY (filing_id) REFERENCES compliance_schema.gst_filings(filing_id);

--
-- Name: gst_filings gst_filings_gst_registration_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_gst_registration_id_fkey FOREIGN KEY (gst_registration_id) REFERENCES compliance_schema.gst_registrations(gst_registration_id);

--
-- Name: gst_reconciliation_items gst_reconciliation_items_run_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_reconciliation_items
    ADD CONSTRAINT gst_reconciliation_items_run_id_fkey FOREIGN KEY (run_id) REFERENCES compliance_schema.reconciliation_runs(run_id);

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
-- Name: tds_challans tds_challans_tds_return_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_challans
    ADD CONSTRAINT tds_challans_tds_return_id_fkey FOREIGN KEY (tds_return_id) REFERENCES compliance_schema.tds_returns(tds_return_id);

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
-- Name: tds_returns tds_returns_tds_configuration_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_tds_configuration_id_fkey FOREIGN KEY (tds_configuration_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id);

--
-- Name: tds_transactions tds_transactions_tds_configuration_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_tds_configuration_id_fkey FOREIGN KEY (tds_configuration_id) REFERENCES compliance_schema.tds_configurations(tds_configuration_id);

--
-- Name: tds_transactions tds_transactions_vendor_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_vendor_id_fkey FOREIGN KEY (vendor_id) REFERENCES compliance_schema.vendors(vendor_id);

COMMIT;
