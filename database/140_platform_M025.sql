-- =====================================================================
-- M025  SaaS control plane (approval A1, plan of 12 Dec 2026): complete firm details and lifecycle, infrastructure
--       settings per firm (no secrets: only references), connection-check history, subscription history, payments,
--       the PAN ledger (unique client PANs per firm) and one-time invitation tokens.
--       It changes no application behaviour by itself: the code that uses these tables comes in later steps (A2-A7).
-- Run after 130. One transaction. Stop the application first, and take a backup.
-- Undo: database/rollback/M025_rollback.sql
-- =====================================================================
BEGIN;

CREATE SCHEMA IF NOT EXISTS platform_schema;
COMMENT ON SCHEMA platform_schema IS 'AuditLens control plane: how each firm is hosted (database, AWS) and the checks run on it';

-- ---- firms: full registration details and lifecycle -------------------------------------------------------------
ALTER TABLE core_schema.tenants
  ADD COLUMN public_id        uuid         NOT NULL DEFAULT gen_random_uuid(),  -- the firm's identity across databases and AWS (never a counter)
  ADD COLUMN status           varchar(30)  NOT NULL DEFAULT 'active',
  ADD COLUMN display_name     varchar(255) NULL,
  ADD COLUMN firm_type        varchar(20)  NULL,
  ADD COLUMN registration_no  varchar(50)  NULL,
  ADD COLUMN icai_frn         varchar(20)  NULL,
  ADD COLUMN tan              varchar(10)  NULL,
  ADD COLUMN website          varchar(255) NULL,
  ADD COLUMN address_line1    varchar(255) NULL,
  ADD COLUMN address_line2    varchar(255) NULL,
  ADD COLUMN city             varchar(100) NULL,
  ADD COLUMN district         varchar(100) NULL,
  ADD COLUMN state            varchar(100) NULL,
  ADD COLUMN country          varchar(100) NOT NULL DEFAULT 'India',
  ADD COLUMN pin_code         varchar(10)  NULL,
  ADD COLUMN timezone         varchar(50)  NOT NULL DEFAULT 'Asia/Kolkata',
  ADD COLUMN fy_start_month   smallint     NOT NULL DEFAULT 4,
  ADD COLUMN logo_path        varchar(1024) NULL,     -- S3 key of the logo (stored like every other file)
  ADD COLUMN billing_contact_name  varchar(255) NULL,
  ADD COLUMN billing_email         varchar(255) NULL,
  ADD COLUMN billing_mobile        varchar(20)  NULL,
  ADD COLUMN billing_address       text         NULL;

UPDATE core_schema.tenants SET status = CASE WHEN is_active THEN 'active' ELSE 'suspended' END, display_name = company_name;

ALTER TABLE core_schema.tenants
  ADD CONSTRAINT uq_tenants_public_id UNIQUE (public_id),
  ADD CONSTRAINT uq_tenants_tan UNIQUE (tan),
  ADD CONSTRAINT ck_tenants_status CHECK (status IN ('pending_configuration', 'pending_validation', 'validation_failed', 'provisioning',
                                                     'active', 'connection_unavailable', 'suspended', 'archived')),
  ADD CONSTRAINT ck_tenants_active_status CHECK (is_active = (status IN ('active', 'connection_unavailable'))),
  ADD CONSTRAINT ck_tenants_firm_type CHECK (firm_type IN ('proprietorship', 'partnership', 'llp', 'company', 'other')),
  ADD CONSTRAINT ck_tenants_tan CHECK (tan ~ '^[A-Z]{4}[0-9]{5}[A-Z]$'),
  ADD CONSTRAINT ck_tenants_pin CHECK (pin_code ~ '^[0-9]{6}$' OR country <> 'India'),
  ADD CONSTRAINT ck_tenants_fy_month CHECK (fy_start_month BETWEEN 1 AND 12);

-- Until the application uses "status" (step A2), the existing switch is_active keeps working: each follows the other.
CREATE FUNCTION core_schema.fn_tenant_status_sync() RETURNS trigger LANGUAGE plpgsql AS $$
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
CREATE TRIGGER trg_tenant_status_sync BEFORE INSERT OR UPDATE OF is_active, status ON core_schema.tenants
  FOR EACH ROW EXECUTE FUNCTION core_schema.fn_tenant_status_sync();

-- ---- how each firm is hosted ------------------------------------------------------------------------------------
-- Only references to secrets are kept (e.g. an AWS Secrets Manager ARN); passwords and keys are never stored here.
CREATE SEQUENCE platform_schema.firm_infrastructure_number;
CREATE TABLE platform_schema.firm_infrastructure (
  infrastructure_id uuid PRIMARY KEY DEFAULT core_schema.next_id('platform_schema.firm_infrastructure_number'::regclass),
  tenant_id         uuid          NOT NULL REFERENCES core_schema.tenants (tenant_id),
  db_mode           varchar(10)   NOT NULL DEFAULT 'managed',
  db_engine         varchar(20)   NULL,
  db_engine_version varchar(20)   NULL,
  db_host           varchar(255)  NULL,
  db_port           integer       NULL,
  db_name           varchar(63)   NULL,
  db_user           varchar(63)   NULL,             -- the runtime user; never a superuser
  db_secret_ref     varchar(512)  NULL,
  db_tls_mode       varchar(15)   NULL,
  db_ca_cert_ref    varchar(512)  NULL,
  db_status         varchar(15)   NOT NULL DEFAULT 'not_checked',
  db_checked_at     timestamptz   NULL,
  aws_mode          varchar(10)   NOT NULL DEFAULT 'managed',
  aws_account_id    varchar(12)   NULL,
  aws_region        varchar(30)   NULL,
  s3_bucket         varchar(63)   NULL,
  s3_prefix         varchar(255)  NULL,
  iam_role_arn      varchar(2048) NULL,
  external_id       uuid          NOT NULL DEFAULT gen_random_uuid(),  -- made by AuditLens; the firm puts it in its role's trust policy
  kms_key_arn       varchar(2048) NULL,
  aws_status        varchar(15)   NOT NULL DEFAULT 'not_checked',
  aws_checked_at    timestamptz   NULL,
  created_at        timestamptz   NOT NULL DEFAULT now(),
  updated_at        timestamptz   NOT NULL DEFAULT now(),
  updated_by        uuid          NULL REFERENCES core_schema.users (user_id),
  CONSTRAINT uq_firm_infrastructure_tenant UNIQUE (tenant_id),
  CONSTRAINT uq_firm_infrastructure_external_id UNIQUE (external_id),
  CONSTRAINT ck_infra_db_mode  CHECK (db_mode IN ('managed', 'firm')),
  CONSTRAINT ck_infra_aws_mode CHECK (aws_mode IN ('managed', 'firm')),
  CONSTRAINT ck_infra_db_engine CHECK (db_engine = 'postgresql'),   -- the only engine the application supports
  CONSTRAINT ck_infra_db_port CHECK (db_port BETWEEN 1 AND 65535),
  CONSTRAINT ck_infra_db_tls CHECK (db_tls_mode IN ('require', 'verify-ca', 'verify-full')),
  CONSTRAINT ck_infra_db_status  CHECK (db_status  IN ('not_checked', 'ok', 'failed', 'unavailable')),
  CONSTRAINT ck_infra_aws_status CHECK (aws_status IN ('not_checked', 'ok', 'failed', 'unavailable')),
  CONSTRAINT ck_infra_aws_account CHECK (aws_account_id ~ '^[0-9]{12}$'),
  CONSTRAINT ck_infra_role_arn CHECK (iam_role_arn ~ '^arn:aws:iam::[0-9]{12}:role/.+'),
  CONSTRAINT ck_infra_kms_arn CHECK (kms_key_arn ~ '^arn:aws:kms:'),
  CONSTRAINT ck_infra_prefix CHECK (s3_prefix !~ '(^/|\.\.)'),
  -- AuditLens-hosted firms carry no connection details at all
  CONSTRAINT ck_infra_db_managed  CHECK (db_mode = 'firm' OR (db_host IS NULL AND db_port IS NULL AND db_name IS NULL AND db_user IS NULL AND db_secret_ref IS NULL)),
  CONSTRAINT ck_infra_aws_managed CHECK (aws_mode = 'firm' OR (aws_account_id IS NULL AND s3_bucket IS NULL AND iam_role_arn IS NULL AND kms_key_arn IS NULL)));
ALTER SEQUENCE platform_schema.firm_infrastructure_number OWNED BY platform_schema.firm_infrastructure.infrastructure_id;

-- every firm (not the platform itself) is hosted by AuditLens until configured otherwise; a new firm gets its row automatically
CREATE FUNCTION platform_schema.fn_firm_infrastructure_default() RETURNS trigger LANGUAGE plpgsql AS $$
BEGIN
  IF NEW.tenant_code <> 'PLATFORM' THEN
    INSERT INTO platform_schema.firm_infrastructure (tenant_id) VALUES (NEW.tenant_id) ON CONFLICT (tenant_id) DO NOTHING;
  END IF;
  RETURN NEW;
END $$;
CREATE TRIGGER trg_firm_infrastructure_default AFTER INSERT ON core_schema.tenants
  FOR EACH ROW EXECUTE FUNCTION platform_schema.fn_firm_infrastructure_default();

INSERT INTO platform_schema.firm_infrastructure (tenant_id)
SELECT tenant_id FROM core_schema.tenants WHERE tenant_code <> 'PLATFORM' ORDER BY tenant_id ON CONFLICT DO NOTHING;

-- every connection test, kept as history; the detail never contains a secret
CREATE SEQUENCE platform_schema.infrastructure_checks_number;
CREATE TABLE platform_schema.infrastructure_checks (
  check_id   uuid PRIMARY KEY DEFAULT core_schema.next_id('platform_schema.infrastructure_checks_number'::regclass),
  tenant_id  uuid         NOT NULL REFERENCES core_schema.tenants (tenant_id),
  target     varchar(10)  NOT NULL,
  check_name varchar(50)  NOT NULL,     -- e.g. connect, tls, login, permissions, schema, bucket, assume_role, kms, upload
  result     varchar(10)  NOT NULL,
  detail     text         NULL,
  checked_by uuid         NULL REFERENCES core_schema.users (user_id),
  checked_at timestamptz  NOT NULL DEFAULT now(),
  CONSTRAINT ck_infra_checks_target CHECK (target IN ('database', 'aws')),
  CONSTRAINT ck_infra_checks_result CHECK (result IN ('passed', 'failed', 'skipped')));
ALTER SEQUENCE platform_schema.infrastructure_checks_number OWNED BY platform_schema.infrastructure_checks.check_id;
CREATE INDEX ix_infrastructure_checks_tenant ON platform_schema.infrastructure_checks (tenant_id, checked_at DESC);

-- ---- plans and subscriptions --------------------------------------------------------------------------------------
-- plans.max_clients is the number of unique client PANs; subscriptions.max_organizations is the firm's PAN capacity.
ALTER TABLE billing_schema.subscription_plans
  ADD COLUMN plan_code     varchar(30)  NULL,
  ADD COLUMN currency_code varchar(10)  NOT NULL DEFAULT 'INR',
  ADD COLUMN tax_percent   numeric(5,2) NULL,   -- set by the platform owner (not decided yet)
  ADD COLUMN trial_days    integer      NULL,
  ADD COLUMN grace_days    integer      NULL,
  ADD COLUMN description   text         NULL,
  ADD CONSTRAINT ck_plans_tax   CHECK (tax_percent BETWEEN 0 AND 100),
  ADD CONSTRAINT ck_plans_trial CHECK (trial_days >= 0),
  ADD CONSTRAINT ck_plans_grace CHECK (grace_days >= 0),
  ADD CONSTRAINT ck_plans_capacity CHECK (max_clients >= 0 AND max_users >= 0 AND price >= 0);
UPDATE billing_schema.subscription_plans SET plan_code = lower(regexp_replace(btrim(name), '[^A-Za-z0-9]+', '_', 'g'));
ALTER TABLE billing_schema.subscription_plans ALTER COLUMN plan_code SET NOT NULL,
  ADD CONSTRAINT uq_subscription_plans_code UNIQUE (plan_code);

ALTER TABLE billing_schema.subscriptions
  ADD COLUMN extra_pan_capacity integer NOT NULL DEFAULT 0,
  ADD COLUMN trial_ends_on      date    NULL,
  ADD COLUMN grace_ends_on      date    NULL,
  ADD CONSTRAINT uq_subscriptions_id_tenant UNIQUE (subscription_id, tenant_id),
  ADD CONSTRAINT ck_subscriptions_status CHECK (subscription_status IN ('trial', 'active', 'grace', 'expired', 'suspended', 'cancelled')),
  ADD CONSTRAINT ck_subscriptions_capacity CHECK (max_organizations >= 0 AND extra_pan_capacity >= 0 AND max_users >= 0),
  ADD CONSTRAINT ck_subscriptions_dates CHECK (expiry_date >= start_date);
-- one current subscription per firm (older ones stay as history: is_active = false)
CREATE UNIQUE INDEX uq_subscriptions_current ON billing_schema.subscriptions (tenant_id) WHERE is_active AND NOT is_deleted;

ALTER TABLE billing_schema.subscription_invoices
  ADD CONSTRAINT uq_subscription_invoices_id_tenant UNIQUE (invoice_id, tenant_id),
  ADD CONSTRAINT uq_subscription_invoices_no UNIQUE (invoice_no);

CREATE SEQUENCE billing_schema.subscription_history_number;
CREATE TABLE billing_schema.subscription_history (
  history_id      uuid PRIMARY KEY DEFAULT core_schema.next_id('billing_schema.subscription_history_number'::regclass),
  tenant_id       uuid        NOT NULL,
  subscription_id uuid        NOT NULL,
  change_type     varchar(20) NOT NULL,
  before_value    jsonb       NULL,
  after_value     jsonb       NULL,
  note            text        NULL,
  changed_by      uuid        NULL REFERENCES core_schema.users (user_id),  -- the platform owner works from its own firm
  changed_at      timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_subscription_history_sub FOREIGN KEY (subscription_id, tenant_id) REFERENCES billing_schema.subscriptions (subscription_id, tenant_id),
  CONSTRAINT ck_subscription_history_type CHECK (change_type IN ('created', 'backfilled', 'plan_changed', 'capacity_changed', 'renewed', 'status_changed', 'dates_changed')));
ALTER SEQUENCE billing_schema.subscription_history_number OWNED BY billing_schema.subscription_history.history_id;
CREATE INDEX ix_subscription_history_sub ON billing_schema.subscription_history (subscription_id, changed_at DESC);

CREATE SEQUENCE billing_schema.payments_number;
CREATE TABLE billing_schema.payments (
  payment_id    uuid PRIMARY KEY DEFAULT core_schema.next_id('billing_schema.payments_number'::regclass),
  tenant_id     uuid          NOT NULL,
  invoice_id    uuid          NOT NULL,
  amount        numeric(18,2) NOT NULL,
  currency_code varchar(10)   NOT NULL DEFAULT 'INR',
  paid_on       date          NOT NULL,
  mode          varchar(20)   NOT NULL,
  reference     varchar(100)  NULL,       -- bank / UPI reference; the same one is never recorded twice
  status        varchar(10)   NOT NULL DEFAULT 'received',
  note          text          NULL,
  recorded_by   uuid          NULL REFERENCES core_schema.users (user_id),
  created_at    timestamptz   NOT NULL DEFAULT now(),
  CONSTRAINT fk_payments_invoice FOREIGN KEY (invoice_id, tenant_id) REFERENCES billing_schema.subscription_invoices (invoice_id, tenant_id),
  CONSTRAINT ck_payments_amount CHECK (amount > 0),
  CONSTRAINT ck_payments_mode CHECK (mode IN ('bank_transfer', 'upi', 'cheque', 'card', 'cash', 'other')),
  CONSTRAINT ck_payments_status CHECK (status IN ('received', 'failed', 'refunded')));
ALTER SEQUENCE billing_schema.payments_number OWNED BY billing_schema.payments.payment_id;
CREATE UNIQUE INDEX uq_payments_reference ON billing_schema.payments (tenant_id, mode, reference) WHERE reference IS NOT NULL;
CREATE INDEX ix_payments_invoice ON billing_schema.payments (invoice_id);

-- ---- PAN ledger: each client PAN counts once per firm -----------------------------------------------------------
-- reserved (while a client is being added, expires) -> active (client saved) -> released (client removed, or the reservation failed).
-- organization_id is the client's id in the database that holds the firm's clients; it has no foreign key on purpose,
-- because a firm may keep its clients in its own database (checked by a reconciliation instead).
CREATE SEQUENCE billing_schema.pan_ledger_number;
CREATE TABLE billing_schema.pan_ledger (
  ledger_id       uuid PRIMARY KEY DEFAULT core_schema.next_id('billing_schema.pan_ledger_number'::regclass),
  tenant_id       uuid        NOT NULL REFERENCES core_schema.tenants (tenant_id),
  pan             char(10)    NOT NULL,
  status          varchar(10) NOT NULL,
  organization_id uuid        NULL,
  reserved_at     timestamptz NOT NULL DEFAULT now(),
  expires_at      timestamptz NULL,
  confirmed_at    timestamptz NULL,
  released_at     timestamptz NULL,
  release_reason  varchar(255) NULL,
  reserved_by     uuid        NULL REFERENCES core_schema.users (user_id),
  CONSTRAINT ck_pan_ledger_pan CHECK (pan ~ '^[A-Z]{5}[0-9]{4}[A-Z]$'),
  CONSTRAINT ck_pan_ledger_status CHECK (status IN ('reserved', 'active', 'released')),
  CONSTRAINT ck_pan_ledger_reserved CHECK (status <> 'reserved' OR expires_at IS NOT NULL),
  CONSTRAINT ck_pan_ledger_active   CHECK (status <> 'active'   OR (organization_id IS NOT NULL AND confirmed_at IS NOT NULL)),
  CONSTRAINT ck_pan_ledger_released CHECK (status <> 'released' OR released_at IS NOT NULL));
ALTER SEQUENCE billing_schema.pan_ledger_number OWNED BY billing_schema.pan_ledger.ledger_id;
CREATE UNIQUE INDEX uq_pan_ledger_open ON billing_schema.pan_ledger (tenant_id, pan) WHERE status <> 'released';
CREATE INDEX ix_pan_ledger_org ON billing_schema.pan_ledger (tenant_id, organization_id);

-- today's clients: one active row per firm and PAN (the firm's own PAN never counts; deleted clients are left out)
INSERT INTO billing_schema.pan_ledger (tenant_id, pan, status, organization_id, confirmed_at)
SELECT o.tenant_id, upper(btrim(o.pan_number)), 'active', (array_agg(o.organization_id ORDER BY o.organization_id))[1], now()
  FROM core_schema.organizations o JOIN core_schema.tenants t ON t.tenant_id = o.tenant_id
 WHERE NOT o.is_deleted AND o.pan_number IS NOT NULL AND upper(btrim(o.pan_number)) ~ '^[A-Z]{5}[0-9]{4}[A-Z]$'
   AND upper(btrim(o.pan_number)) IS DISTINCT FROM upper(btrim(t.pan_number))
 GROUP BY o.tenant_id, upper(btrim(o.pan_number))
 ORDER BY o.tenant_id, upper(btrim(o.pan_number));

-- ---- one-time links (account activation, password reset); only a SHA-256 of the token is stored ----------------
CREATE SEQUENCE core_schema.user_invitations_number;
CREATE TABLE core_schema.user_invitations (
  invitation_id uuid PRIMARY KEY DEFAULT core_schema.next_id('core_schema.user_invitations_number'::regclass),
  tenant_id     uuid        NOT NULL,
  user_id       uuid        NOT NULL,
  purpose       varchar(20) NOT NULL,
  token_hash    char(64)    NOT NULL,
  expires_at    timestamptz NOT NULL,
  used_at       timestamptz NULL,
  revoked_at    timestamptz NULL,
  created_by    uuid        NULL REFERENCES core_schema.users (user_id),
  created_at    timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_user_invitations_user FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users (user_id, tenant_id),
  CONSTRAINT uq_user_invitations_token UNIQUE (token_hash),
  CONSTRAINT ck_user_invitations_purpose CHECK (purpose IN ('activation', 'password_reset')),
  CONSTRAINT ck_user_invitations_hash CHECK (token_hash ~ '^[0-9a-f]{64}$'),
  CONSTRAINT ck_user_invitations_expiry CHECK (expires_at > created_at));
ALTER SEQUENCE core_schema.user_invitations_number OWNED BY core_schema.user_invitations.invitation_id;
CREATE UNIQUE INDEX uq_user_invitations_open ON core_schema.user_invitations (user_id, purpose) WHERE used_at IS NULL AND revoked_at IS NULL;

-- ---- firms that have no subscription yet (created before this step) --------------------------------------------
-- Same rule the application uses for a new firm: from today to the end of the running financial year, active, no amount.
-- The PAN capacity is the firm's current user limit. These terms are marked in the history as "to be confirmed".
WITH missing AS (
  SELECT t.tenant_id, t.tenant_code, t.subscription_plan, t.max_users, t.storage_limit_gb,
         make_date(extract(year FROM current_date)::int - (extract(month FROM current_date) < 4)::int + 1, 3, 31) AS year_end
    FROM core_schema.tenants t
   WHERE t.tenant_code <> 'PLATFORM'
     AND NOT EXISTS (SELECT 1 FROM billing_schema.subscriptions s WHERE s.tenant_id = t.tenant_id AND NOT s.is_deleted)
), made AS (
  INSERT INTO billing_schema.subscriptions (tenant_id, subscription_code, plan_name, plan_type, purchased_units, used_units, max_organizations,
                                            max_users, storage_limit_gb, billing_frequency, start_date, expiry_date, renewal_date,
                                            subscription_status, amount_paid, currency_code, auto_renewal, plan_id)
  SELECT m.tenant_id, 'SUB-' || m.tenant_code || '-' || extract(year FROM current_date), initcap(m.subscription_plan), m.subscription_plan,
         m.max_users, (SELECT count(*) FROM billing_schema.pan_ledger l WHERE l.tenant_id = m.tenant_id AND l.status = 'active'), m.max_users,
         m.max_users, m.storage_limit_gb, 'annual', current_date, m.year_end, m.year_end + 1, 'active', 0, 'INR', false,
         (SELECT p.plan_id FROM billing_schema.subscription_plans p WHERE p.plan_code = m.subscription_plan)
    FROM missing m ORDER BY m.tenant_id
  RETURNING subscription_id, tenant_id, plan_type, max_organizations, expiry_date
)
INSERT INTO billing_schema.subscription_history (tenant_id, subscription_id, change_type, after_value, note)
SELECT tenant_id, subscription_id, 'backfilled', jsonb_build_object('plan', plan_type, 'pan_capacity', max_organizations, 'expiry_date', expiry_date),
       'Added by migration M025 for a firm created without a subscription. Plan, PAN capacity, price and dates are to be confirmed by the platform owner.'
  FROM made ORDER BY tenant_id;

-- an invoice already marked paid gets its payment record (mode and reference were not recorded at the time)
INSERT INTO billing_schema.payments (tenant_id, invoice_id, amount, currency_code, paid_on, mode, status, note)
SELECT i.tenant_id, i.invoice_id, i.amount, 'INR', i.paid_at::date, 'other', 'received', 'Added by migration M025 from the invoice marked paid; mode and reference unknown.'
  FROM billing_schema.subscription_invoices i
 WHERE i.status = 'paid' AND i.paid_at IS NOT NULL AND i.amount > 0
   AND NOT EXISTS (SELECT 1 FROM billing_schema.payments p WHERE p.invoice_id = i.invoice_id)
 ORDER BY i.invoice_id;

COMMIT;
