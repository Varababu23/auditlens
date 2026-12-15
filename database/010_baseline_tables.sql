-- Audit Lens — Create All Tables (schemas + tables in one file)
-- Generated from FINAL_DB_SCHEMA.md
-- No BEGIN/COMMIT: each statement auto-commits (avoids 25P02 aborted transaction errors).
-- If you see 25P02, run: ROLLBACK;

-- Bootstrap (safe to re-run)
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

-- core_schema.tenants [V001]
CREATE TABLE core_schema.tenants (
    tenant_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_code VARCHAR(50) NOT NULL,
    company_name VARCHAR(255) NOT NULL,
    company_email VARCHAR(255) NOT NULL,
    company_mobile VARCHAR(20) NOT NULL,
    gstin VARCHAR(15) NULL,
    pan_number VARCHAR(10) NULL,
    subscription_plan VARCHAR(50) NOT NULL,
    max_users INTEGER NOT NULL,
    storage_limit_gb INTEGER NOT NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL,
    updated_by UUID NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_tenants_tenant_code UNIQUE (tenant_code),
    CONSTRAINT uq_tenants_company_email UNIQUE (company_email),
    CONSTRAINT uq_tenants_gstin UNIQUE (gstin),
    CONSTRAINT uq_tenants_pan_number UNIQUE (pan_number)
);

-- core_schema.roles [V001]
CREATE TABLE core_schema.roles (
    role_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    role_name VARCHAR(100) NOT NULL,
    role_code VARCHAR(50) NOT NULL,
    permissions JSONB NOT NULL,
    description TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL,
    updated_by UUID NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_roles_role_name UNIQUE (role_name),
    CONSTRAINT uq_roles_role_code UNIQUE (role_code)
);

-- compliance_schema.compliance_master [V001]
CREATE TABLE compliance_schema.compliance_master (
    master_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    master_type VARCHAR(100) NOT NULL,
    master_category VARCHAR(100) NULL,
    master_code VARCHAR(100) NOT NULL,
    master_name VARCHAR(255) NOT NULL,
    description TEXT NULL,
    parent_master_code VARCHAR(100) NULL,
    gst_rate NUMERIC(5,2) NULL,
    display_order INTEGER NULL,
    effective_from DATE NULL,
    effective_to DATE NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL,
    updated_by UUID NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- compliance_schema.hsn_sac_master [V001]
CREATE TABLE compliance_schema.hsn_sac_master (
    hsn_sac_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    code_type VARCHAR(20) NOT NULL,
    code VARCHAR(20) NOT NULL,
    description TEXT NOT NULL,
    short_description VARCHAR(255) NULL,
    chapter_code VARCHAR(10) NULL,
    chapter_name VARCHAR(255) NULL,
    section_code VARCHAR(10) NULL,
    section_name VARCHAR(255) NULL,
    gst_rate NUMERIC(5,2) NULL,
    cgst_rate NUMERIC(5,2) NULL,
    sgst_rate NUMERIC(5,2) NULL,
    igst_rate NUMERIC(5,2) NULL,
    cess_rate NUMERIC(5,2) NULL,
    reverse_charge_applicable BOOLEAN NOT NULL,
    rcm_category VARCHAR(100) NULL,
    itc_eligible BOOLEAN NOT NULL,
    goods_or_services VARCHAR(20) NOT NULL,
    effective_from DATE NULL,
    effective_to DATE NULL,
    notification_reference VARCHAR(255) NULL,
    risk_category VARCHAR(50) NULL,
    keywords JSONB NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL,
    updated_by UUID NULL,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_hsn_sac_master_code UNIQUE (code)
);

-- billing_schema.subscription_plans [V002]
CREATE TABLE billing_schema.subscription_plans (
    plan_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    name VARCHAR(100) NOT NULL,
    billing_cycle VARCHAR(10) NOT NULL CHECK (billing_cycle IN ('monthly', 'annual')),
    max_clients INTEGER NULL,
    max_users INTEGER NULL,
    features JSONB NOT NULL DEFAULT '{}',
    price NUMERIC(10,2) NOT NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CONSTRAINT uq_subscription_plans_name UNIQUE (name)
);

-- core_schema.users [V001]
CREATE TABLE core_schema.users (
    user_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    role_id UUID NOT NULL REFERENCES core_schema.roles(role_id),
    employee_code VARCHAR(50) NULL,
    first_name VARCHAR(100) NOT NULL,
    last_name VARCHAR(100) NULL,
    full_name VARCHAR(255) NOT NULL,
    email VARCHAR(255) NOT NULL,
    mobile VARCHAR(20) NOT NULL,
    password_hash TEXT NOT NULL,
    designation VARCHAR(100) NULL,
    department VARCHAR(100) NULL,
    joining_date DATE NULL,
    last_login_at TIMESTAMPTZ NULL,
    password_changed_at TIMESTAMPTZ NULL,
    failed_login_attempts INTEGER NOT NULL,
    account_locked_until TIMESTAMPTZ NULL,
    email_verified BOOLEAN NOT NULL,
    mobile_verified BOOLEAN NOT NULL,
    mfa_enabled BOOLEAN NOT NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_users_employee_code UNIQUE (employee_code),
    CONSTRAINT uq_users_email UNIQUE (email),
    CONSTRAINT uq_users_mobile UNIQUE (mobile)
);

-- core_schema.organizations [V001]
CREATE TABLE core_schema.organizations (
    organization_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    display_name VARCHAR(255) NOT NULL,
    legal_name VARCHAR(255) NOT NULL,
    trade_name VARCHAR(255) NULL,
    organization_type VARCHAR(50) NOT NULL,
    pan_number VARCHAR(10) NULL,
    aadhaar_number VARCHAR(12) NULL,
    cin_number VARCHAR(21) NULL,
    llpin VARCHAR(20) NULL,
    incorporation_date DATE NULL,
    nature_of_business TEXT NULL,
    industry_type VARCHAR(100) NULL,
    annual_turnover NUMERIC(18,2) NULL,
    employee_count INTEGER NULL,
    website_url VARCHAR(500) NULL,
    primary_contact_name VARCHAR(255) NOT NULL,
    primary_contact_email VARCHAR(255) NOT NULL,
    primary_contact_mobile VARCHAR(20) NOT NULL,
    lead_source VARCHAR(100) NULL,
    client_category VARCHAR(50) NULL,
    risk_category VARCHAR(50) NULL,
    priority_level VARCHAR(20) NULL,
    sla_classification VARCHAR(50) NULL,
    relationship_manager_id UUID NULL REFERENCES core_schema.users(user_id),
    assigned_auditor_id UUID NULL REFERENCES core_schema.users(user_id),
    escalation_manager_id UUID NULL REFERENCES core_schema.users(user_id),
    compliance_configuration JSONB NULL,
    communication_preferences JSONB NULL,
    storage_limit_gb INTEGER NULL,
    storage_used_gb INTEGER NULL,
    onboarding_status VARCHAR(30) NOT NULL,
    activation_ready BOOLEAN NOT NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_organizations_pan_number UNIQUE (pan_number),
    CONSTRAINT uq_organizations_cin_number UNIQUE (cin_number),
    CONSTRAINT uq_organizations_llpin UNIQUE (llpin)
);

-- billing_schema.subscriptions [V001]
CREATE TABLE billing_schema.subscriptions (
    subscription_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    subscription_code VARCHAR(50) NOT NULL,
    plan_name VARCHAR(100) NOT NULL,
    plan_type VARCHAR(50) NOT NULL,
    purchased_units INTEGER NOT NULL,
    used_units INTEGER NOT NULL,
    max_organizations INTEGER NOT NULL,
    max_users INTEGER NOT NULL,
    storage_limit_gb INTEGER NOT NULL,
    billing_frequency VARCHAR(30) NOT NULL,
    start_date DATE NOT NULL,
    expiry_date DATE NOT NULL,
    renewal_date DATE NULL,
    subscription_status VARCHAR(30) NOT NULL,
    amount_paid NUMERIC(18,2) NULL,
    currency_code VARCHAR(10) NULL,
    auto_renewal BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_subscriptions_subscription_code UNIQUE (subscription_code)
);

-- core_schema.user_sessions [V001]
CREATE TABLE core_schema.user_sessions (
    session_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    refresh_token TEXT NOT NULL,
    ip_address INET NULL,
    device_info TEXT NULL,
    login_at TIMESTAMPTZ NOT NULL,
    expires_at TIMESTAMPTZ NOT NULL,
    revoked_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_user_sessions_refresh_token UNIQUE (refresh_token)
);

-- core_schema.user_permissions [V002]
CREATE TABLE core_schema.user_permissions (
    permission_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    screen VARCHAR(100) NOT NULL,
    can_view BOOLEAN NOT NULL DEFAULT FALSE,
    can_edit BOOLEAN NOT NULL DEFAULT FALSE,
    can_delete BOOLEAN NOT NULL DEFAULT FALSE,
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- core_schema.branches [V001]
CREATE TABLE core_schema.branches (
    branch_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_name VARCHAR(255) NOT NULL,
    branch_code VARCHAR(50) NOT NULL,
    gstin VARCHAR(15) NULL,
    branch_manager VARCHAR(255) NULL,
    state_code VARCHAR(10) NOT NULL,
    branch_email VARCHAR(255) NULL,
    branch_mobile VARCHAR(20) NULL,
    branch_address TEXT NULL,
    is_gst_applicable BOOLEAN NOT NULL,
    is_tds_applicable BOOLEAN NOT NULL,
    is_audit_applicable BOOLEAN NOT NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_branches_branch_code UNIQUE (branch_code),
    CONSTRAINT uq_branches_gstin UNIQUE (gstin)
);

-- core_schema.engagements [V001]
CREATE TABLE core_schema.engagements (
    engagement_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NOT NULL REFERENCES core_schema.branches(branch_id),
    engagement_code VARCHAR(50) NOT NULL,
    engagement_name VARCHAR(255) NOT NULL,
    engagement_type VARCHAR(100) NOT NULL,
    engagement_category VARCHAR(100) NULL,
    service_line VARCHAR(100) NULL,
    financial_year VARCHAR(20) NOT NULL,
    start_date DATE NOT NULL,
    end_date DATE NULL,
    billing_frequency VARCHAR(50) NULL,
    engagement_value NUMERIC(18,2) NULL,
    assigned_partner_id UUID NULL REFERENCES core_schema.users(user_id),
    engagement_status VARCHAR(30) NOT NULL,
    priority_level VARCHAR(20) NULL,
    remarks TEXT NULL,
    is_renewable BOOLEAN NOT NULL,
    renewal_date DATE NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_engagements_engagement_code UNIQUE (engagement_code)
);

-- core_schema.client_notes [V001]
CREATE TABLE core_schema.client_notes (
    note_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    engagement_id UUID NULL REFERENCES core_schema.engagements(engagement_id),
    created_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    communication_type VARCHAR(50) NOT NULL,
    communication_channel VARCHAR(50) NOT NULL,
    subject VARCHAR(255) NULL,
    summary TEXT NULL,
    ai_summary TEXT NULL,
    storage_provider VARCHAR(50) NOT NULL,
    storage_container VARCHAR(255) NULL,
    storage_file_path TEXT NOT NULL,
    file_name VARCHAR(255) NULL,
    file_size_bytes BIGINT NULL,
    message_count INTEGER NULL,
    attachment_count INTEGER NULL,
    conversation_start_at TIMESTAMPTZ NULL,
    conversation_end_at TIMESTAMPTZ NULL,
    last_message_at TIMESTAMPTZ NULL,
    follow_up_required BOOLEAN NOT NULL,
    follow_up_date DATE NULL,
    follow_up_status VARCHAR(30) NULL,
    tags JSONB NULL,
    communication_metadata JSONB NULL,
    is_internal BOOLEAN NOT NULL,
    is_important BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL,
    row_version INTEGER NOT NULL DEFAULT 1,
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- core_schema.key_management_persons [V001]
CREATE TABLE core_schema.key_management_persons (
    kmp_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    full_name VARCHAR(255) NOT NULL,
    designation VARCHAR(100) NOT NULL,
    din_number VARCHAR(30) NULL,
    pan_number VARCHAR(10) NULL,
    mobile VARCHAR(20) NULL,
    email VARCHAR(255) NULL,
    date_of_birth DATE NULL,
    joining_date DATE NULL,
    status VARCHAR(30) NOT NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_key_management_persons_din_number UNIQUE (din_number)
);

-- core_schema.onboarding_status [V001]
CREATE TABLE core_schema.onboarding_status (
    onboarding_status_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    profile_completion_percentage NUMERIC(5,2) NOT NULL,
    gst_setup_completed BOOLEAN NOT NULL,
    tds_setup_completed BOOLEAN NOT NULL,
    audit_setup_completed BOOLEAN NOT NULL,
    document_setup_completed BOOLEAN NOT NULL,
    user_setup_completed BOOLEAN NOT NULL,
    branch_setup_completed BOOLEAN NOT NULL,
    engagement_setup_completed BOOLEAN NOT NULL,
    activation_ready BOOLEAN NOT NULL,
    onboarding_stage VARCHAR(50) NOT NULL,
    onboarding_owner UUID NULL,
    last_reviewed_at TIMESTAMPTZ NULL,
    reviewed_by UUID NULL REFERENCES core_schema.users(user_id),
    onboarding_notes TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- core_schema.organization_addresses [V001]
CREATE TABLE core_schema.organization_addresses (
    address_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    address_type VARCHAR(50) NOT NULL,
    address_line_1 TEXT NOT NULL,
    address_line_2 TEXT NULL,
    city VARCHAR(100) NOT NULL,
    district VARCHAR(100) NULL,
    state VARCHAR(100) NOT NULL,
    state_code VARCHAR(10) NOT NULL,
    country VARCHAR(100) NOT NULL,
    pincode VARCHAR(10) NOT NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- core_schema.organization_bank_accounts [V002]
CREATE TABLE core_schema.organization_bank_accounts (
    bank_account_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    bank_name VARCHAR(100) NOT NULL,
    account_no VARCHAR(30) NOT NULL,
    ifsc VARCHAR(11) NOT NULL,
    branch VARCHAR(100) NULL,
    account_type VARCHAR(20) NULL CHECK (account_type IN ('current', 'savings', 'cc', 'od')),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- core_schema.organization_contacts [V002]
CREATE TABLE core_schema.organization_contacts (
    contact_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    contact_type VARCHAR(50) NULL,
    name VARCHAR(255) NOT NULL,
    email VARCHAR(255) NULL,
    phone VARCHAR(20) NULL,
    is_primary BOOLEAN NOT NULL DEFAULT FALSE,
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- compliance_schema.gst_registrations [V001]
CREATE TABLE compliance_schema.gst_registrations (
    gst_registration_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NOT NULL REFERENCES core_schema.branches(branch_id),
    gstin_number VARCHAR(15) NOT NULL,
    gst_registration_type VARCHAR(50) NOT NULL,
    legal_name VARCHAR(255) NOT NULL,
    trade_name VARCHAR(255) NULL,
    registration_date DATE NULL,
    gst_filing_frequency VARCHAR(30) NOT NULL,
    return_types JSONB NULL,
    e_invoicing_applicable BOOLEAN NOT NULL,
    lut_applicable BOOLEAN NOT NULL,
    export_applicable BOOLEAN NOT NULL,
    reverse_charge_applicable BOOLEAN NOT NULL,
    hsn_summary_required BOOLEAN NOT NULL,
    is_sez_taxpayer BOOLEAN NOT NULL,
    gst_username VARCHAR(255) NULL,
    encrypted_gst_password TEXT NULL,
    last_sync_at TIMESTAMPTZ NULL,
    status VARCHAR(30) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_gst_registrations_gstin_number UNIQUE (gstin_number)
);

-- compliance_schema.organization_filing_configurations [V001]
CREATE TABLE compliance_schema.organization_filing_configurations (
    filing_configuration_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    compliance_type VARCHAR(100) NOT NULL,
    return_type VARCHAR(100) NULL,
    registration_type VARCHAR(100) NULL,
    filing_frequency VARCHAR(50) NOT NULL,
    default_reviewer_user_id UUID NULL REFERENCES core_schema.users(user_id),
    default_approver_user_id UUID NULL REFERENCES core_schema.users(user_id),
    applicable_from DATE NOT NULL,
    applicable_to DATE NULL,
    is_active BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- compliance_schema.portal_credentials [V001]
CREATE TABLE compliance_schema.portal_credentials (
    credential_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    portal_type VARCHAR(100) NOT NULL,
    portal_username VARCHAR(255) NOT NULL,
    encrypted_password TEXT NOT NULL,
    encryption_key_reference VARCHAR(255) NULL,
    registered_mobile VARCHAR(20) NULL,
    registered_email VARCHAR(255) NULL,
    otp_required BOOLEAN NOT NULL,
    last_verified_at TIMESTAMPTZ NULL,
    credential_status VARCHAR(30) NOT NULL,
    remarks TEXT NULL,
    is_active BOOLEAN NOT NULL,
    created_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- compliance_schema.tds_configurations [V001]
CREATE TABLE compliance_schema.tds_configurations (
    tds_configuration_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NOT NULL REFERENCES core_schema.branches(branch_id),
    tan_number VARCHAR(20) NOT NULL,
    tan_registration_date DATE NULL,
    salary_tds_applicable BOOLEAN NOT NULL,
    vendor_tds_applicable BOOLEAN NOT NULL,
    contractor_tds_applicable BOOLEAN NOT NULL,
    tds_filing_frequency VARCHAR(30) NOT NULL,
    payroll_integration BOOLEAN NOT NULL,
    rule_configuration JSONB NULL,
    last_filing_date DATE NULL,
    next_due_date DATE NULL,
    status VARCHAR(30) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_tds_configurations_tan_number UNIQUE (tan_number)
);

-- compliance_schema.vendors [V001]
CREATE TABLE compliance_schema.vendors (
    vendor_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NOT NULL REFERENCES core_schema.branches(branch_id),
    vendor_code VARCHAR(50) NOT NULL,
    vendor_name VARCHAR(255) NOT NULL,
    vendor_type VARCHAR(50) NULL,
    pan_number VARCHAR(10) NULL,
    gstin_number VARCHAR(15) NULL,
    contact_person VARCHAR(255) NULL,
    mobile_number VARCHAR(20) NULL,
    email VARCHAR(255) NULL,
    address TEXT NULL,
    city VARCHAR(100) NULL,
    state VARCHAR(100) NULL,
    pincode VARCHAR(10) NULL,
    payment_terms VARCHAR(100) NULL,
    risk_category VARCHAR(30) NULL,
    status VARCHAR(30) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_vendors_vendor_code UNIQUE (vendor_code)
);

-- compliance_schema.gst_filings [V001]
CREATE TABLE compliance_schema.gst_filings (
    filing_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    gst_registration_id UUID NOT NULL REFERENCES compliance_schema.gst_registrations(gst_registration_id),
    return_type VARCHAR(20) NOT NULL,
    financial_year VARCHAR(20) NOT NULL,
    tax_period VARCHAR(20) NOT NULL,
    due_date DATE NOT NULL,
    filed_date DATE NULL,
    filing_status VARCHAR(30) NOT NULL,
    acknowledgement_number VARCHAR(100) NULL,
    taxable_turnover NUMERIC(18,2) NULL,
    output_tax NUMERIC(18,2) NULL,
    input_tax_credit NUMERIC(18,2) NULL,
    net_tax_liability NUMERIC(18,2) NULL,
    late_fee NUMERIC(18,2) NULL,
    interest_amount NUMERIC(18,2) NULL,
    remarks TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_gst_filings_acknowledgement_number UNIQUE (acknowledgement_number)
);

-- compliance_schema.gst_challans [V002]
CREATE TABLE compliance_schema.gst_challans (
    challan_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    challan_no VARCHAR(50) NULL,
    bsr_code VARCHAR(7) NULL,
    deposit_date DATE NOT NULL,
    amount NUMERIC(18,2) NOT NULL,
    mode VARCHAR(10) NULL CHECK (mode IN ('online', 'offline')),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- compliance_schema.gst_return_b2b_invoices [V002]
CREATE TABLE compliance_schema.gst_return_b2b_invoices (
    invoice_line_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    invoice_no VARCHAR(50) NOT NULL,
    invoice_date DATE NOT NULL,
    buyer_gstin VARCHAR(15) NOT NULL,
    taxable_value NUMERIC(18,2) NOT NULL,
    igst NUMERIC(18,2) NULL DEFAULT 0,
    cgst NUMERIC(18,2) NULL DEFAULT 0,
    sgst NUMERIC(18,2) NULL DEFAULT 0,
    cess NUMERIC(18,2) NULL DEFAULT 0,
    invoice_type VARCHAR(20) NULL CHECK (invoice_type IN ('regular', 'debit_note', 'credit_note', 'advance', 'revised'))
);

-- compliance_schema.gst_return_b2cs_items [V002]
CREATE TABLE compliance_schema.gst_return_b2cs_items (
    b2cs_item_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    state_code VARCHAR(2) NOT NULL,
    rate NUMERIC(5,2) NOT NULL,
    taxable_value NUMERIC(18,2) NOT NULL,
    igst NUMERIC(18,2) NULL DEFAULT 0,
    cgst NUMERIC(18,2) NULL DEFAULT 0,
    sgst NUMERIC(18,2) NULL DEFAULT 0
);

-- compliance_schema.gst_return_hsn_summary [V002]
CREATE TABLE compliance_schema.gst_return_hsn_summary (
    hsn_summary_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    hsn_code VARCHAR(8) NOT NULL,
    description VARCHAR(255) NULL,
    uom VARCHAR(10) NULL,
    total_qty NUMERIC(18,3) NULL,
    taxable_value NUMERIC(18,2) NOT NULL,
    igst NUMERIC(18,2) NULL DEFAULT 0,
    cgst NUMERIC(18,2) NULL DEFAULT 0,
    sgst NUMERIC(18,2) NULL DEFAULT 0,
    cess NUMERIC(18,2) NULL DEFAULT 0
);

-- compliance_schema.gst_tds_challans [V002]
CREATE TABLE compliance_schema.gst_tds_challans (
    gst_tds_challan_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    filing_id UUID NOT NULL REFERENCES compliance_schema.gst_filings(filing_id),
    deductor_gstin VARCHAR(15) NOT NULL,
    deductee_gstin VARCHAR(15) NOT NULL,
    gross_value NUMERIC(18,2) NOT NULL,
    tds_amount NUMERIC(18,2) NOT NULL,
    challan_date DATE NOT NULL
);

-- compliance_schema.tds_returns [V002]
CREATE TABLE compliance_schema.tds_returns (
    tds_return_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NOT NULL REFERENCES core_schema.branches(branch_id),
    tan VARCHAR(10) NOT NULL,
    form_type VARCHAR(5) NOT NULL CHECK (form_type IN ('24Q', '26Q', '27Q', '27EQ')),
    quarter VARCHAR(6) NOT NULL,
    financial_year VARCHAR(7) NOT NULL,
    status VARCHAR(20) NOT NULL DEFAULT 'draft' CHECK (status IN ('draft', 'submitted', 'filed')),
    filing_date DATE NULL,
    ack_no VARCHAR(50) NULL,
    assigned_to UUID NULL REFERENCES core_schema.users(user_id),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- compliance_schema.tds_challans [V002]
CREATE TABLE compliance_schema.tds_challans (
    tds_challan_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tds_return_id UUID NOT NULL REFERENCES compliance_schema.tds_returns(tds_return_id),
    bsr_code VARCHAR(7) NOT NULL,
    challan_date DATE NOT NULL,
    challan_no VARCHAR(5) NULL,
    deposit_amount NUMERIC(18,2) NOT NULL,
    tds_amount NUMERIC(18,2) NOT NULL,
    interest NUMERIC(18,2) NULL DEFAULT 0,
    late_fee NUMERIC(18,2) NULL DEFAULT 0,
    payment_mode VARCHAR(10) NULL CHECK (payment_mode IN ('online', 'offline'))
);

-- compliance_schema.tds_deductee_details [V002]
CREATE TABLE compliance_schema.tds_deductee_details (
    deductee_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tds_return_id UUID NOT NULL REFERENCES compliance_schema.tds_returns(tds_return_id),
    tds_challan_id UUID NULL REFERENCES compliance_schema.tds_challans(tds_challan_id),
    deductee_name VARCHAR(255) NOT NULL,
    pan VARCHAR(10) NULL,
    amount_paid NUMERIC(18,2) NOT NULL,
    tds_deducted NUMERIC(18,2) NOT NULL,
    tds_rate NUMERIC(5,2) NULL,
    section_code VARCHAR(10) NULL,
    remarks VARCHAR(300) NULL
);

-- compliance_schema.tds_transactions [V001]
CREATE TABLE compliance_schema.tds_transactions (
    tds_transaction_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NOT NULL REFERENCES core_schema.branches(branch_id),
    vendor_id UUID NOT NULL REFERENCES compliance_schema.vendors(vendor_id),
    tds_configuration_id UUID NOT NULL REFERENCES compliance_schema.tds_configurations(tds_configuration_id),
    transaction_date DATE NOT NULL,
    voucher_number VARCHAR(100) NULL,
    invoice_number VARCHAR(100) NULL,
    section_code VARCHAR(20) NOT NULL,
    transaction_amount NUMERIC(18,2) NOT NULL,
    threshold_amount NUMERIC(18,2) NULL,
    taxable_amount NUMERIC(18,2) NOT NULL,
    tds_rate NUMERIC(5,2) NOT NULL,
    tds_amount NUMERIC(18,2) NOT NULL,
    payment_date DATE NULL,
    challan_number VARCHAR(100) NULL,
    filing_status VARCHAR(30) NOT NULL,
    remarks TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- audit_schema.audit_templates (referenced FK; not in markdown table list)
CREATE TABLE audit_schema.audit_templates (
    template_id       UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id         UUID NULL REFERENCES core_schema.tenants(tenant_id),
    template_code     VARCHAR(50) NOT NULL,
    template_name     VARCHAR(255) NOT NULL,
    audit_type        VARCHAR(50) NOT NULL,
    description       TEXT NULL,
    clause_structure  JSONB NOT NULL DEFAULT '{}',
    is_system         BOOLEAN NOT NULL DEFAULT FALSE,
    is_active         BOOLEAN NOT NULL DEFAULT TRUE,
    row_version       INTEGER NOT NULL DEFAULT 1,
    created_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at        TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by        UUID NULL,
    updated_by        UUID NULL,
    is_deleted        BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at        TIMESTAMPTZ NULL,
    CONSTRAINT uq_audit_templates_code UNIQUE (template_code)
);

-- audit_schema.audit_engagements [V001]
CREATE TABLE audit_schema.audit_engagements (
    audit_engagement_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NOT NULL REFERENCES core_schema.branches(branch_id),
    engagement_id UUID NOT NULL REFERENCES core_schema.engagements(engagement_id),
    audit_code VARCHAR(50) NOT NULL,
    audit_name VARCHAR(255) NOT NULL,
    audit_type VARCHAR(50) NOT NULL,
    financial_year VARCHAR(20) NOT NULL,
    audit_period_from DATE NOT NULL,
    audit_period_to DATE NOT NULL,
    internal_audit_required BOOLEAN NOT NULL,
    statutory_audit_required BOOLEAN NOT NULL,
    tax_audit_required BOOLEAN NOT NULL,
    concurrent_audit_required BOOLEAN NOT NULL,
    previous_auditor_name VARCHAR(255) NULL,
    last_audit_date DATE NULL,
    assigned_partner_id UUID NULL REFERENCES core_schema.users(user_id),
    assigned_manager_id UUID NULL REFERENCES core_schema.users(user_id),
    assigned_auditor_id UUID NULL REFERENCES core_schema.users(user_id),
    risk_level VARCHAR(20) NOT NULL,
    risk_score NUMERIC(5,2) NULL,
    audit_status VARCHAR(30) NOT NULL,
    completion_percentage NUMERIC(5,2) NOT NULL,
    review_status VARCHAR(30) NOT NULL,
    reviewed_by UUID NULL REFERENCES core_schema.users(user_id),
    reviewed_at TIMESTAMPTZ NULL,
    start_date DATE NOT NULL,
    target_completion_date DATE NULL,
    actual_completion_date DATE NULL,
    remarks TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_audit_engagements_audit_code UNIQUE (audit_code)
);

-- audit_schema.custom_audit_clauses [V001]
CREATE TABLE audit_schema.custom_audit_clauses (
    custom_clause_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    audit_type VARCHAR(50) NOT NULL,
    financial_year VARCHAR(20) NOT NULL,
    clause_code VARCHAR(50) NOT NULL,
    clause_title VARCHAR(255) NOT NULL,
    clause_description TEXT NULL,
    audit_area VARCHAR(100) NULL,
    risk_category VARCHAR(50) NULL,
    mandatory_flag BOOLEAN NOT NULL,
    expected_evidence TEXT NULL,
    clause_order INTEGER NULL,
    status VARCHAR(30) NOT NULL,
    created_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_custom_audit_clauses_clause_code UNIQUE (clause_code)
);

-- audit_schema.organization_clause_configurations [V001]
CREATE TABLE audit_schema.organization_clause_configurations (
    config_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    template_id UUID NOT NULL REFERENCES audit_schema.audit_templates(template_id),
    audit_type VARCHAR(50) NOT NULL,
    financial_year VARCHAR(20) NOT NULL,
    enabled_clauses JSONB NOT NULL,
    disabled_clauses JSONB NULL,
    custom_clauses JSONB NULL,
    configuration_version INTEGER NOT NULL,
    is_active BOOLEAN NOT NULL,
    created_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- audit_schema.audit_clauses [V001]
CREATE TABLE audit_schema.audit_clauses (
    clause_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    clause_number VARCHAR(50) NOT NULL,
    clause_title VARCHAR(255) NOT NULL,
    clause_description TEXT NULL,
    audit_area VARCHAR(100) NOT NULL,
    risk_category VARCHAR(50) NULL,
    mandatory_flag BOOLEAN NOT NULL,
    expected_evidence TEXT NULL,
    assigned_to UUID NULL REFERENCES core_schema.users(user_id),
    due_date DATE NULL,
    clause_status VARCHAR(30) NOT NULL,
    completion_percentage NUMERIC(5,2) NOT NULL,
    remarks TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- audit_schema.audit_stages [V002]
CREATE TABLE audit_schema.audit_stages (
    stage_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    stage_name VARCHAR(100) NOT NULL,
    stage_order SMALLINT NOT NULL,
    status VARCHAR(15) NOT NULL DEFAULT 'not_started' CHECK (status IN ('not_started', 'in_progress', 'completed', 'na')),
    completed_by UUID NULL REFERENCES core_schema.users(user_id),
    completed_at TIMESTAMPTZ NULL,
    notes TEXT NULL,
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- audit_schema.audit_questionnaires [V002]
CREATE TABLE audit_schema.audit_questionnaires (
    questionnaire_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    section VARCHAR(100) NULL,
    question_text TEXT NOT NULL,
    question_type VARCHAR(15) NOT NULL CHECK (question_type IN ('yes_no', 'text', 'multiple')),
    options JSONB NULL
);

-- audit_schema.audit_risk_assessments [V002]
CREATE TABLE audit_schema.audit_risk_assessments (
    assessment_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    area VARCHAR(100) NOT NULL,
    inherent_risk VARCHAR(10) NULL CHECK (inherent_risk IN ('low', 'medium', 'high')),
    control_risk VARCHAR(10) NULL CHECK (control_risk IN ('low', 'medium', 'high')),
    detection_risk VARCHAR(10) NULL CHECK (detection_risk IN ('low', 'medium', 'high')),
    overall_risk VARCHAR(10) NULL CHECK (overall_risk IN ('low', 'medium', 'high', 'critical')),
    remarks TEXT NULL
);

-- document_schema.documents [V001]
CREATE TABLE document_schema.documents (
    document_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    document_code VARCHAR(50) NOT NULL,
    document_name VARCHAR(255) NOT NULL,
    document_type VARCHAR(100) NOT NULL,
    document_category VARCHAR(100) NOT NULL,
    financial_year VARCHAR(20) NULL,
    document_source VARCHAR(50) NULL,
    file_name VARCHAR(255) NOT NULL,
    original_file_name VARCHAR(255) NOT NULL,
    file_path TEXT NOT NULL,
    file_extension VARCHAR(20) NOT NULL,
    mime_type VARCHAR(100) NOT NULL,
    file_size_bytes BIGINT NOT NULL,
    uploaded_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    uploaded_at TIMESTAMPTZ NOT NULL,
    expiry_date DATE NULL,
    retention_until DATE NULL,
    document_status VARCHAR(30) NOT NULL,
    ocr_status VARCHAR(30) NULL,
    ocr_processed_at TIMESTAMPTZ NULL,
    ai_classification VARCHAR(100) NULL,
    ai_confidence_score NUMERIC(5,2) NULL,
    extracted_data JSONB NULL,
    tags JSONB NULL,
    remarks TEXT NULL,
    is_locked BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_documents_document_code UNIQUE (document_code)
);

-- document_schema.document_versions [V001]
CREATE TABLE document_schema.document_versions (
    version_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    document_id UUID NOT NULL REFERENCES document_schema.documents(document_id),
    version_number INTEGER NOT NULL,
    version_label VARCHAR(50) NULL,
    file_name VARCHAR(255) NOT NULL,
    file_path TEXT NOT NULL,
    file_size_bytes BIGINT NOT NULL,
    change_summary TEXT NULL,
    uploaded_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    uploaded_at TIMESTAMPTZ NOT NULL,
    approval_status VARCHAR(30) NOT NULL,
    approved_by UUID NULL REFERENCES core_schema.users(user_id),
    approved_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- document_schema.file_processing_jobs [V001]
CREATE TABLE document_schema.file_processing_jobs (
    job_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    document_id UUID NOT NULL REFERENCES document_schema.documents(document_id),
    job_type VARCHAR(50) NOT NULL,
    processing_engine VARCHAR(100) NULL,
    job_status VARCHAR(30) NOT NULL,
    queue_time TIMESTAMPTZ NULL,
    started_at TIMESTAMPTZ NULL,
    completed_at TIMESTAMPTZ NULL,
    processing_duration_seconds INTEGER NULL,
    records_extracted INTEGER NULL,
    confidence_score NUMERIC(5,2) NULL,
    output_data JSONB NULL,
    error_message TEXT NULL,
    retry_count INTEGER NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- document_schema.document_folders [V002]
CREATE TABLE document_schema.document_folders (
    folder_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    parent_folder_id UUID NULL REFERENCES document_schema.document_folders(folder_id),
    name VARCHAR(255) NOT NULL,
    path TEXT NOT NULL,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- audit_schema.audit_clause_responses [V001]
CREATE TABLE audit_schema.audit_clause_responses (
    response_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    clause_id UUID NOT NULL REFERENCES audit_schema.audit_clauses(clause_id),
    response_data JSONB NOT NULL,
    response_status VARCHAR(30) NOT NULL,
    review_comments TEXT NULL,
    reviewed_by UUID NULL REFERENCES core_schema.users(user_id),
    reviewed_at TIMESTAMPTZ NULL,
    evidence_count INTEGER NULL,
    risk_level VARCHAR(20) NULL,
    is_exception BOOLEAN NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- audit_schema.audit_observations [V001]
CREATE TABLE audit_schema.audit_observations (
    observation_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    clause_id UUID NOT NULL REFERENCES audit_schema.audit_clauses(clause_id),
    observation_number VARCHAR(50) NOT NULL,
    observation_title VARCHAR(255) NOT NULL,
    observation_description TEXT NOT NULL,
    observation_type VARCHAR(50) NOT NULL,
    severity VARCHAR(20) NOT NULL,
    risk_rating VARCHAR(20) NOT NULL,
    root_cause TEXT NULL,
    recommendation TEXT NULL,
    management_response TEXT NULL,
    target_resolution_date DATE NULL,
    actual_resolution_date DATE NULL,
    status VARCHAR(30) NOT NULL,
    assigned_to UUID NULL REFERENCES core_schema.users(user_id),
    created_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    CONSTRAINT uq_audit_observations_observation_number UNIQUE (observation_number)
);

-- audit_schema.audit_evidence [V001]
CREATE TABLE audit_schema.audit_evidence (
    evidence_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    clause_id UUID NULL REFERENCES audit_schema.audit_clauses(clause_id),
    observation_id UUID NULL REFERENCES audit_schema.audit_observations(observation_id),
    document_id UUID NULL REFERENCES document_schema.documents(document_id),
    evidence_type VARCHAR(50) NOT NULL,
    evidence_title VARCHAR(255) NOT NULL,
    evidence_description TEXT NULL,
    file_name VARCHAR(255) NOT NULL,
    file_path TEXT NOT NULL,
    file_size BIGINT NULL,
    uploaded_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    uploaded_at TIMESTAMPTZ NOT NULL,
    verified_by UUID NULL REFERENCES core_schema.users(user_id),
    verified_at TIMESTAMPTZ NULL,
    verification_status VARCHAR(30) NOT NULL,
    remarks TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- audit_schema.audit_questionnaire_responses [V002]
CREATE TABLE audit_schema.audit_questionnaire_responses (
    response_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    questionnaire_id UUID NOT NULL REFERENCES audit_schema.audit_questionnaires(questionnaire_id),
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    response_value TEXT NOT NULL,
    responded_by UUID NULL REFERENCES core_schema.users(user_id),
    responded_at TIMESTAMPTZ NULL DEFAULT now()
);

-- audit_schema.audit_sign_offs [V002]
CREATE TABLE audit_schema.audit_sign_offs (
    sign_off_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    signed_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    sign_off_level VARCHAR(30) NULL,
    signed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    comments TEXT NULL
);

-- audit_schema.audit_working_papers [V002]
CREATE TABLE audit_schema.audit_working_papers (
    paper_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    audit_engagement_id UUID NOT NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    stage_id UUID NULL REFERENCES audit_schema.audit_stages(stage_id),
    paper_ref VARCHAR(50) NULL,
    title VARCHAR(255) NOT NULL,
    description TEXT NULL,
    prepared_by UUID NULL REFERENCES core_schema.users(user_id),
    reviewed_by UUID NULL REFERENCES core_schema.users(user_id),
    status VARCHAR(20) NULL DEFAULT 'draft',
    document_id UUID NULL REFERENCES document_schema.documents(document_id),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- workflow_schema.tasks [V001]
CREATE TABLE workflow_schema.tasks (
    task_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    audit_engagement_id UUID NULL REFERENCES audit_schema.audit_engagements(audit_engagement_id),
    task_code VARCHAR(50) NOT NULL,
    task_title VARCHAR(255) NOT NULL,
    task_description TEXT NULL,
    task_type VARCHAR(50) NOT NULL,
    task_category VARCHAR(50) NULL,
    task_source VARCHAR(50) NULL,
    assignee_type VARCHAR(30) NULL,
    priority VARCHAR(20) NOT NULL,
    assigned_to UUID NULL REFERENCES core_schema.users(user_id),
    assigned_by UUID NULL REFERENCES core_schema.users(user_id),
    assigned_at TIMESTAMPTZ NULL,
    start_date DATE NULL,
    due_date DATE NULL,
    due_time TIMESTAMPTZ NULL,
    reminder_date TIMESTAMPTZ NULL,
    completed_date DATE NULL,
    completed_at TIMESTAMPTZ NULL,
    escalation_required BOOLEAN NOT NULL,
    escalation_level INTEGER NULL,
    escalated_to UUID NULL REFERENCES core_schema.users(user_id),
    escalated_at TIMESTAMPTZ NULL,
    workflow_data JSONB NULL,
    status VARCHAR(30) NOT NULL,
    completion_percentage NUMERIC(5,2) NOT NULL,
    remarks TEXT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_active BOOLEAN NOT NULL,
    row_version INTEGER NOT NULL DEFAULT 1,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_tasks_task_code UNIQUE (task_code)
);

-- document_schema.document_requests [V002]
CREATE TABLE document_schema.document_requests (
    request_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    task_id UUID NULL REFERENCES workflow_schema.tasks(task_id),
    requested_by UUID NULL REFERENCES core_schema.users(user_id),
    title VARCHAR(255) NOT NULL,
    description TEXT NULL,
    due_date DATE NULL,
    status VARCHAR(10) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'partial', 'complete')),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- document_schema.document_request_items [V002]
CREATE TABLE document_schema.document_request_items (
    item_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    request_id UUID NOT NULL REFERENCES document_schema.document_requests(request_id),
    document_name VARCHAR(255) NOT NULL,
    is_required BOOLEAN NOT NULL DEFAULT TRUE,
    is_received BOOLEAN NOT NULL DEFAULT FALSE,
    document_id UUID NULL REFERENCES document_schema.documents(document_id),
    received_at TIMESTAMPTZ NULL,
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- workflow_schema.notifications [V001]
CREATE TABLE workflow_schema.notifications (
    notification_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    user_id UUID NULL REFERENCES core_schema.users(user_id),
    notification_type VARCHAR(50) NOT NULL,
    channel VARCHAR(20) NOT NULL,
    subject VARCHAR(255) NULL,
    message_body TEXT NOT NULL,
    reference_entity VARCHAR(100) NULL,
    reference_id UUID NULL,
    scheduled_at TIMESTAMPTZ NULL,
    sent_at TIMESTAMPTZ NULL,
    delivery_status VARCHAR(30) NOT NULL,
    delivery_response TEXT NULL,
    retry_count INTEGER NOT NULL,
    is_read BOOLEAN NOT NULL,
    read_at TIMESTAMPTZ NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- workflow_schema.notification_preferences [V002]
CREATE TABLE workflow_schema.notification_preferences (
    preference_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    event_type VARCHAR(50) NOT NULL,
    channel VARCHAR(15) NOT NULL CHECK (channel IN ('in_app', 'email', 'sms', 'whatsapp')),
    is_enabled BOOLEAN NOT NULL DEFAULT TRUE
);

-- workflow_schema.comments [V002]
CREATE TABLE workflow_schema.comments (
    comment_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    entity_type VARCHAR(50) NOT NULL,
    entity_id UUID NOT NULL,
    user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    content TEXT NOT NULL,
    is_resolved BOOLEAN NOT NULL DEFAULT FALSE,
    parent_comment_id UUID NULL REFERENCES workflow_schema.comments(comment_id),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- workflow_schema.pending_actions [V002]
CREATE TABLE workflow_schema.pending_actions (
    action_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    action_type VARCHAR(30) NOT NULL CHECK (action_type IN ('in_review', 'extension_request', 'doc_request', 'query')),
    task_id UUID NULL REFERENCES workflow_schema.tasks(task_id),
    requested_by UUID NULL REFERENCES core_schema.users(user_id),
    assigned_to UUID NULL REFERENCES core_schema.users(user_id),
    note TEXT NULL,
    new_date DATE NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    resolved_at TIMESTAMPTZ NULL,
    resolved_by UUID NULL REFERENCES core_schema.users(user_id),
    row_version INTEGER NOT NULL DEFAULT 1,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- workflow_schema.queries [V002]
CREATE TABLE workflow_schema.queries (
    query_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    task_id UUID NOT NULL REFERENCES workflow_schema.tasks(task_id),
    raised_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    assigned_to UUID NULL REFERENCES core_schema.users(user_id),
    question TEXT NOT NULL,
    response TEXT NULL,
    status VARCHAR(10) NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'resolved')),
    raised_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    resolved_at TIMESTAMPTZ NULL,
    row_version INTEGER NOT NULL DEFAULT 1
);

-- workflow_schema.task_extension_requests [V002]
CREATE TABLE workflow_schema.task_extension_requests (
    request_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    task_id UUID NOT NULL REFERENCES workflow_schema.tasks(task_id),
    requested_by UUID NOT NULL REFERENCES core_schema.users(user_id),
    original_due_date DATE NOT NULL,
    proposed_due_date DATE NOT NULL,
    reason TEXT NOT NULL,
    status VARCHAR(10) NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'approved', 'rejected')),
    resolved_by UUID NULL REFERENCES core_schema.users(user_id),
    resolved_at TIMESTAMPTZ NULL,
    resolution_note TEXT NULL
);

-- workflow_schema.task_reminders [V002]
CREATE TABLE workflow_schema.task_reminders (
    reminder_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    task_id UUID NOT NULL REFERENCES workflow_schema.tasks(task_id),
    user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    remind_at TIMESTAMPTZ NOT NULL,
    note TEXT NULL,
    is_sent BOOLEAN NOT NULL DEFAULT FALSE
);

-- workflow_schema.task_status_history [V002]
CREATE TABLE workflow_schema.task_status_history (
    history_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    task_id UUID NOT NULL REFERENCES workflow_schema.tasks(task_id),
    from_status VARCHAR(50) NULL,
    to_status VARCHAR(50) NOT NULL,
    changed_by UUID NULL REFERENCES core_schema.users(user_id),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    note TEXT NULL
);

-- notice_schema.notices [V002]
CREATE TABLE notice_schema.notices (
    notice_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NOT NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    notice_no VARCHAR(100) NULL,
    notice_type VARCHAR(100) NOT NULL,
    issuing_authority VARCHAR(255) NOT NULL,
    notice_date DATE NOT NULL,
    response_due_date DATE NULL,
    severity VARCHAR(10) NOT NULL DEFAULT 'medium' CHECK (severity IN ('low', 'medium', 'high', 'critical')),
    status VARCHAR(20) NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'in_progress', 'responded', 'closed')),
    assigned_to UUID NULL REFERENCES core_schema.users(user_id),
    workflow_stage VARCHAR(50) NULL,
    description TEXT NULL,
    row_version INTEGER NOT NULL DEFAULT 1,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_active BOOLEAN NOT NULL DEFAULT TRUE,
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL
);

-- notice_schema.notice_responses [V002]
CREATE TABLE notice_schema.notice_responses (
    response_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    notice_id UUID NOT NULL REFERENCES notice_schema.notices(notice_id),
    response_date DATE NOT NULL,
    response_text TEXT NULL,
    filed_by UUID NULL REFERENCES core_schema.users(user_id),
    ack_no VARCHAR(100) NULL,
    document_id UUID NULL REFERENCES document_schema.documents(document_id),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- notice_schema.notice_workflow_history [V002]
CREATE TABLE notice_schema.notice_workflow_history (
    history_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    notice_id UUID NOT NULL REFERENCES notice_schema.notices(notice_id),
    from_stage VARCHAR(50) NULL,
    to_stage VARCHAR(50) NOT NULL,
    changed_by UUID NULL REFERENCES core_schema.users(user_id),
    changed_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    note TEXT NULL
);

-- communication_schema.conversations [V002]
CREATE TABLE communication_schema.conversations (
    conversation_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    organization_id UUID NULL REFERENCES core_schema.organizations(organization_id),
    branch_id UUID NULL REFERENCES core_schema.branches(branch_id),
    task_id UUID NULL REFERENCES workflow_schema.tasks(task_id),
    channel VARCHAR(15) NOT NULL CHECK (channel IN ('internal', 'whatsapp', 'email', 'sms')),
    title VARCHAR(255) NULL,
    is_resolved BOOLEAN NOT NULL DEFAULT FALSE,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- communication_schema.messages [V002]
CREATE TABLE communication_schema.messages (
    message_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    conversation_id UUID NOT NULL REFERENCES communication_schema.conversations(conversation_id),
    sender_id UUID NULL REFERENCES core_schema.users(user_id),
    content TEXT NOT NULL,
    message_type VARCHAR(15) NOT NULL DEFAULT 'text' CHECK (message_type IN ('text', 'document', 'system')),
    source VARCHAR(15) NOT NULL DEFAULT 'internal' CHECK (source IN ('internal', 'whatsapp', 'email')),
    sent_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    is_read BOOLEAN NOT NULL DEFAULT FALSE
);

-- communication_schema.conversation_participants [V002]
CREATE TABLE communication_schema.conversation_participants (
    participant_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    conversation_id UUID NOT NULL REFERENCES communication_schema.conversations(conversation_id),
    user_id UUID NOT NULL REFERENCES core_schema.users(user_id),
    role VARCHAR(10) NOT NULL DEFAULT 'member' CHECK (role IN ('owner', 'member')),
    joined_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- communication_schema.message_attachments [V002]
CREATE TABLE communication_schema.message_attachments (
    attachment_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    message_id UUID NOT NULL REFERENCES communication_schema.messages(message_id),
    document_id UUID NULL REFERENCES document_schema.documents(document_id),
    file_name VARCHAR(500) NULL,
    file_url TEXT NULL
);

-- security_schema.audit_logs [V001]
CREATE TABLE security_schema.audit_logs (
    audit_log_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    user_id UUID NULL REFERENCES core_schema.users(user_id),
    entity_name VARCHAR(100) NOT NULL,
    entity_id UUID NULL,
    action_type VARCHAR(50) NOT NULL,
    old_value JSONB NULL,
    new_value JSONB NULL,
    ip_address INET NULL,
    device_info TEXT NULL,
    browser_info TEXT NULL,
    request_id VARCHAR(100) NULL,
    action_timestamp TIMESTAMPTZ NOT NULL,
    status VARCHAR(30) NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    row_version INTEGER NOT NULL DEFAULT 1,
    created_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    is_deleted BOOLEAN NOT NULL DEFAULT FALSE,
    deleted_at TIMESTAMPTZ NULL,
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- security_schema.activity_logs [V002]
CREATE TABLE security_schema.activity_logs (
    activity_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    user_id UUID NULL REFERENCES core_schema.users(user_id),
    entity_type VARCHAR(50) NOT NULL,
    entity_id UUID NOT NULL,
    action VARCHAR(20) NOT NULL CHECK (action IN ('create', 'update', 'delete', 'view', 'status_change')),
    old_values JSONB NULL,
    new_values JSONB NULL,
    ip_address INET NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- billing_schema.subscription_invoices [V002]
CREATE TABLE billing_schema.subscription_invoices (
    invoice_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    subscription_id UUID NOT NULL REFERENCES billing_schema.subscriptions(subscription_id),
    invoice_no VARCHAR(50) NOT NULL,
    amount NUMERIC(10,2) NOT NULL,
    status VARCHAR(10) NOT NULL DEFAULT 'unpaid' CHECK (status IN ('paid', 'unpaid', 'overdue')),
    due_date DATE NOT NULL,
    paid_at TIMESTAMPTZ NULL,
    CONSTRAINT uq_subscription_invoices_invoice_no UNIQUE (invoice_no)
);

-- system_schema.email_templates [V002]
CREATE TABLE system_schema.email_templates (
    template_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NULL REFERENCES core_schema.tenants(tenant_id),
    event_type VARCHAR(100) NOT NULL,
    subject VARCHAR(500) NOT NULL,
    body_html TEXT NOT NULL,
    variables JSONB NULL,
    is_active BOOLEAN NOT NULL DEFAULT TRUE
);

-- system_schema.report_templates [V002]
CREATE TABLE system_schema.report_templates (
    template_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NULL REFERENCES core_schema.tenants(tenant_id),
    name VARCHAR(255) NOT NULL,
    report_type VARCHAR(50) NOT NULL,
    config JSONB NOT NULL DEFAULT '{}',
    is_system BOOLEAN NOT NULL DEFAULT FALSE,
    created_by UUID NULL REFERENCES core_schema.users(user_id)
);

-- system_schema.report_instances [V002]
CREATE TABLE system_schema.report_instances (
    instance_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    template_id UUID NOT NULL REFERENCES system_schema.report_templates(template_id),
    tenant_id UUID NOT NULL REFERENCES core_schema.tenants(tenant_id),
    generated_by UUID NULL REFERENCES core_schema.users(user_id),
    parameters JSONB NULL,
    output_path TEXT NULL,
    status VARCHAR(15) NOT NULL DEFAULT 'queued' CHECK (status IN ('queued', 'generating', 'completed', 'failed')),
    generated_at TIMESTAMPTZ NULL
);

-- system_schema.scheduled_jobs [V002]
CREATE TABLE system_schema.scheduled_jobs (
    job_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    tenant_id UUID NULL REFERENCES core_schema.tenants(tenant_id),
    job_type VARCHAR(100) NOT NULL,
    cron_expression VARCHAR(50) NOT NULL,
    last_run_at TIMESTAMPTZ NULL,
    next_run_at TIMESTAMPTZ NULL,
    status VARCHAR(15) NULL DEFAULT 'active' CHECK (status IN ('active', 'paused', 'failed')),
    config JSONB NULL DEFAULT '{}'
);

-- system_schema.system_settings [V002]
CREATE TABLE system_schema.system_settings (
    setting_id UUID NOT NULL DEFAULT gen_random_uuid() PRIMARY KEY,
    scope VARCHAR(10) NOT NULL CHECK (scope IN ('global', 'firm')),
    tenant_id UUID NULL REFERENCES core_schema.tenants(tenant_id),
    key VARCHAR(200) NOT NULL,
    value JSONB NOT NULL,
    updated_by UUID NULL REFERENCES core_schema.users(user_id),
    updated_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

-- Deferred user FKs (tables created before core_schema.users)
DO $$ BEGIN
    ALTER TABLE core_schema.tenants
        ADD CONSTRAINT fk_tenants_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    ALTER TABLE core_schema.tenants
        ADD CONSTRAINT fk_tenants_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    ALTER TABLE core_schema.roles
        ADD CONSTRAINT fk_roles_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    ALTER TABLE core_schema.roles
        ADD CONSTRAINT fk_roles_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    ALTER TABLE compliance_schema.compliance_master
        ADD CONSTRAINT fk_compliance_master_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    ALTER TABLE compliance_schema.compliance_master
        ADD CONSTRAINT fk_compliance_master_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    ALTER TABLE compliance_schema.hsn_sac_master
        ADD CONSTRAINT fk_hsn_sac_master_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;

DO $$ BEGIN
    ALTER TABLE compliance_schema.hsn_sac_master
        ADD CONSTRAINT fk_hsn_sac_master_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
