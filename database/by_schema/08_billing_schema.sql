-- =====================================================================
-- 08_billing_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for billing_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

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
-- Name: pan_ledger_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.pan_ledger_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: subscription_history_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.subscription_history_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: subscription_plans_number; Type: SEQUENCE; Schema: billing_schema; Owner: -
--

CREATE SEQUENCE billing_schema.subscription_plans_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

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
-- Name: pan_ledger_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.pan_ledger_number OWNED BY billing_schema.pan_ledger.ledger_id;

--
-- Name: payments_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.payments_number OWNED BY billing_schema.payments.payment_id;

--
-- Name: subscription_history_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.subscription_history_number OWNED BY billing_schema.subscription_history.history_id;

--
-- Name: subscription_invoices_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.subscription_invoices_number OWNED BY billing_schema.subscription_invoices.invoice_id;

--
-- Name: subscription_plans_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.subscription_plans_number OWNED BY billing_schema.subscription_plans.plan_id;

--
-- Name: subscriptions_number; Type: SEQUENCE OWNED BY; Schema: billing_schema; Owner: -
--

ALTER SEQUENCE billing_schema.subscriptions_number OWNED BY billing_schema.subscriptions.subscription_id;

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
-- Name: subscription_invoices subscription_invoices_subscription_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices
    ADD CONSTRAINT subscription_invoices_subscription_id_fkey FOREIGN KEY (subscription_id) REFERENCES billing_schema.subscriptions(subscription_id);

--
-- Name: subscriptions subscriptions_plan_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_plan_id_fkey FOREIGN KEY (plan_id) REFERENCES billing_schema.subscription_plans(plan_id);

COMMIT;
