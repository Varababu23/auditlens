-- =====================================================================
-- Undo M025. One transaction. Stop the application first, and take a backup.
-- Removes: platform_schema (hosting settings and checks), the PAN ledger, payments, subscription history, invitations,
-- the new firm and plan columns, and the subscriptions that M025 added for firms that had none
-- (recognised by their "backfilled" history row). Everything that existed before M025 is kept as it was.
-- =====================================================================
BEGIN;

-- subscriptions added by M025 (only those; a subscription changed later by someone else is kept)
CREATE TEMP TABLE m025_subs ON COMMIT DROP AS
  SELECT h.subscription_id FROM billing_schema.subscription_history h
   WHERE h.change_type = 'backfilled'
     AND NOT EXISTS (SELECT 1 FROM billing_schema.subscription_history o WHERE o.subscription_id = h.subscription_id AND o.change_type <> 'backfilled')
     AND NOT EXISTS (SELECT 1 FROM billing_schema.subscription_invoices i WHERE i.subscription_id = h.subscription_id);

DROP TABLE billing_schema.payments;
DROP TABLE billing_schema.subscription_history;
DELETE FROM billing_schema.subscriptions WHERE subscription_id IN (SELECT subscription_id FROM m025_subs);
DROP TABLE billing_schema.pan_ledger;
DROP TABLE core_schema.user_invitations;

DROP TRIGGER trg_firm_infrastructure_default ON core_schema.tenants;
DROP FUNCTION platform_schema.fn_firm_infrastructure_default();
DROP TABLE platform_schema.infrastructure_checks;
DROP TABLE platform_schema.firm_infrastructure;
DROP SCHEMA platform_schema;

DROP TRIGGER trg_tenant_status_sync ON core_schema.tenants;
DROP FUNCTION core_schema.fn_tenant_status_sync();

ALTER TABLE billing_schema.subscription_invoices DROP CONSTRAINT uq_subscription_invoices_id_tenant, DROP CONSTRAINT uq_subscription_invoices_no;
DROP INDEX billing_schema.uq_subscriptions_current;
ALTER TABLE billing_schema.subscriptions
  DROP CONSTRAINT uq_subscriptions_id_tenant, DROP CONSTRAINT ck_subscriptions_status, DROP CONSTRAINT ck_subscriptions_capacity,
  DROP CONSTRAINT ck_subscriptions_dates,
  DROP COLUMN extra_pan_capacity, DROP COLUMN trial_ends_on, DROP COLUMN grace_ends_on;
ALTER TABLE billing_schema.subscription_plans
  DROP CONSTRAINT uq_subscription_plans_code, DROP CONSTRAINT ck_plans_tax, DROP CONSTRAINT ck_plans_trial, DROP CONSTRAINT ck_plans_grace,
  DROP CONSTRAINT ck_plans_capacity,
  DROP COLUMN plan_code, DROP COLUMN currency_code, DROP COLUMN tax_percent, DROP COLUMN trial_days, DROP COLUMN grace_days, DROP COLUMN description;

ALTER TABLE core_schema.tenants
  DROP CONSTRAINT uq_tenants_public_id, DROP CONSTRAINT uq_tenants_tan, DROP CONSTRAINT ck_tenants_status, DROP CONSTRAINT ck_tenants_active_status,
  DROP CONSTRAINT ck_tenants_firm_type, DROP CONSTRAINT ck_tenants_tan, DROP CONSTRAINT ck_tenants_pin, DROP CONSTRAINT ck_tenants_fy_month,
  DROP COLUMN public_id, DROP COLUMN status, DROP COLUMN display_name, DROP COLUMN firm_type, DROP COLUMN registration_no, DROP COLUMN icai_frn,
  DROP COLUMN tan, DROP COLUMN website, DROP COLUMN address_line1, DROP COLUMN address_line2, DROP COLUMN city, DROP COLUMN district,
  DROP COLUMN state, DROP COLUMN country, DROP COLUMN pin_code, DROP COLUMN timezone, DROP COLUMN fy_start_month, DROP COLUMN logo_path,
  DROP COLUMN billing_contact_name, DROP COLUMN billing_email, DROP COLUMN billing_mobile, DROP COLUMN billing_address;

COMMIT;
