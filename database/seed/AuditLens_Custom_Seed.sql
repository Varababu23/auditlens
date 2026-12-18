-- =====================================================================
-- AuditLens: Custom Mock Data Seed (All-in-One)
--   - Platform Owner: Thrinethra (PLATFORM)
--   - 2 Tenants: Acer Private Ltd (ACER) & HP Private Ltd (HP)
--   - Per Tenant:
--       * 1 Super Admin
--       * 3 Admins (created by Super Admin)
--       * 6 Articles (2 per Admin, created by Super Admin)
--       * 18 Clients (3 per Article) + 18 Client Logins
--     Total across both firms: 2 CA firms, 57 users, 36 onboarded clients.
--   - Safe sequence alignment: empty tables reset to 1; any pre-existing
--     rows in roles/subscription_plans keep their sequence above max(id).
--
-- Default passwords (dev/demo only):
--   platform_owner / super_admin : super@123
--   admin                        : admin@123
--   article                      : article@123
--   client                       : client@123
-- =====================================================================
BEGIN;
SET LOCAL timezone = 'Asia/Kolkata';

DO $guard$
BEGIN
  IF to_regclass('core_schema.tenants') IS NULL THEN
    RAISE EXCEPTION 'AuditLens tables not found. Run database/by_schema/00..12 or database/full/AuditLens_Create_All.sql first.';
  END IF;
  IF EXISTS (SELECT 1 FROM core_schema.tenants) OR EXISTS (SELECT 1 FROM core_schema.users) THEN
    RAISE EXCEPTION 'Database already has tenants or users. Wipe tenants/users first so IDs start cleanly at 1.';
  END IF;
END
$guard$;

-- Align all *_number sequences safely (empty tables -> 1; populated tables -> max existing id)
DO $reset_seq$
DECLARE
  t     record;
  max_n bigint;
  cnt   bigint;
BEGIN
  FOR t IN
    SELECT n.nspname AS sch, r.relname AS tbl, a.attname AS pk,
           pg_get_serial_sequence(format('%I.%I', n.nspname, r.relname), a.attname) AS owned_seq
      FROM pg_class r
      JOIN pg_namespace n ON n.oid = r.relnamespace
      JOIN pg_constraint p ON p.conrelid = r.oid AND p.contype = 'p' AND cardinality(p.conkey) = 1
      JOIN pg_attribute a ON a.attrelid = r.oid AND a.attnum = p.conkey[1]
     WHERE r.relkind = 'r'
       AND n.nspname IN (
         'core_schema','compliance_schema','audit_schema','document_schema',
         'workflow_schema','security_schema','billing_schema','notice_schema',
         'communication_schema','system_schema','platform_schema'
       )
  LOOP
    IF t.owned_seq IS NOT NULL THEN
      EXECUTE format(
        'SELECT count(*), COALESCE(MAX((substring(%I::text FROM 25))::bigint) FILTER (WHERE %I::text ~ ''^00000000-0000-0000-0000-[0-9]{12}$''), 0) FROM %I.%I',
        t.pk, t.pk, t.sch, t.tbl
      ) INTO cnt, max_n;
      IF cnt = 0 THEN
        PERFORM setval(t.owned_seq::regclass, 1, false);
      ELSE
        PERFORM setval(t.owned_seq::regclass, GREATEST(max_n, cnt), true);
      END IF;
    END IF;
  END LOOP;
END
$reset_seq$;

-- Ensure all 5 system roles exist and reset employee_code counters (safe because users table is empty)
INSERT INTO core_schema.roles (role_name, role_code, permissions, description)
SELECT v.rn, v.rc, '{}'::jsonb, v.descr
  FROM (VALUES
    ('Platform Owner', 'platform_owner', 'Adds firms, resets passwords, billing and logs of every firm'),
    ('Super Admin',    'super_admin',    'Full access to the firm'),
    ('Admin',          'admin',          'Manages clients, staff and filings'),
    ('Article',        'article',        'Prepares filings and working papers'),
    ('Client',         'client',         'Sees only their own company')
  ) v(rn, rc, descr)
 WHERE NOT EXISTS (SELECT 1 FROM core_schema.roles r WHERE r.role_code = v.rc);

UPDATE core_schema.roles SET last_user_number = 0;

-- Ensure subscription plans exist (enterprise supports 100 users & 100 PANs)
INSERT INTO billing_schema.subscription_plans
  (plan_code, name, billing_cycle, max_clients, max_users, features, price, currency_code, description, is_active)
SELECT v.code, v.name, v.cycle, v.mc, v.mu, jsonb_build_object('storage_gb', v.sgb), v.price, 'INR', v.descr, true
  FROM (VALUES
    ('starter',      'Starter',      'monthly', 10,  5,   10,  1999.00,  'Small CA practice plan'),
    ('professional', 'Professional', 'annual',  50,  50,  100, 49999.00, 'Growing CA firm plan'),
    ('enterprise',   'Enterprise',   'annual',  100, 100, 250, 99999.00, 'Multi-CA firm plan (100 users, 100 PANs)')
  ) v(code, name, cycle, mc, mu, sgb, price, descr)
 WHERE NOT EXISTS (SELECT 1 FROM billing_schema.subscription_plans p WHERE p.plan_code = v.code);

DO $seed$
DECLARE
  _r_plat   uuid := (SELECT role_id FROM core_schema.roles WHERE role_code = 'platform_owner');
  _r_sa     uuid := (SELECT role_id FROM core_schema.roles WHERE role_code = 'super_admin');
  _r_adm    uuid := (SELECT role_id FROM core_schema.roles WHERE role_code = 'admin');
  _r_art    uuid := (SELECT role_id FROM core_schema.roles WHERE role_code = 'article');
  _r_cli    uuid := (SELECT role_id FROM core_schema.roles WHERE role_code = 'client');
  _plan_id  uuid := (SELECT plan_id FROM billing_schema.subscription_plans WHERE plan_code = 'enterprise');

  _h_super   text := '$2b$12$otZRxKqTkmhjpBzOeeudwuphrEOIN3MKxKg0H3PGzqNpwE/FSFw2G'; -- super@123
  _h_admin   text := '$2b$12$mCdLn.UHPsbJXVqnc45MMOsKEE0i/akNjne7MqWSYOuM/Nquug3BG'; -- admin@123
  _h_article text := '$2b$12$CILeO7MsDqdlR4cCxIycqeuVi7ozAbd35L67yItqjoRfl9M/1MBM.'; -- article@123
  _h_client  text := '$2b$12$fhxtu6fwC0HRZmxC9j6fUuRDF0rvVB16iHYU5mF3dkRlsTIFVg.Ee'; -- client@123

  _t_plat   uuid;
  _t_acer   uuid;
  _t_hp     uuid;

  _u_thrinethra uuid;
  _u_sa_acer    uuid;
  _u_sa_hp      uuid;

  _acer_admins   uuid[];
  _acer_articles uuid[];
  _hp_admins     uuid[];
  _hp_articles   uuid[];

  _sub_id   uuid;
  _uid      uuid;
  _oid      uuid;
  _bid      uuid;
  _cu_id    uuid;

  _mob_seq  bigint := 9800000000;

  _firms    record;
  _t_id     uuid;
  _adm_idx  int;
  _art_idx  int;
  _c_total  int;
  _pan      text;
  _gstin    text;
  _tan      text;
  _cname    text;
  _ctrade   text;
  _cemail   text;
  _cmob     text;
  _cperson  text;

  -- 3 Admins & 6 Articles (2 per Admin) for ACER
  _acer_adm_names text[] := ARRAY['Sridhar Rao', 'Karthik Menon', 'Deepak Joshi'];
  _acer_art_names text[] := ARRAY['Sagar Kumar', 'Nikhil Verma', 'Divya Iyer', 'Kiran Hegde', 'Sneha Patel', 'Arun Das'];

  -- 3 Admins & 6 Articles (2 per Admin) for HP
  _hp_adm_names   text[] := ARRAY['Raghavendra Kulkarni', 'Mahesh Deshmukh', 'Kavitha Sundaram'];
  _hp_art_names   text[] := ARRAY['Rohan Malhotra', 'Aishwarya Kapoor', 'Siddharth Jain', 'Bhavana Shetty', 'Gaurav Tiwari', 'Nandini Chatterjee'];

  _first text;
  _last  text;
  _full  text;
  _i     int;
  _j     int;
  _idx   int;
BEGIN
  -- 1. Tenants: PLATFORM, ACER, HP (created_by backfilled once Thrinethra is created)
  INSERT INTO core_schema.tenants
    (tenant_code, company_name, display_name, company_email, company_mobile, subscription_plan, max_users, storage_limit_gb, status, is_active)
  VALUES ('PLATFORM', 'AuditLens Platform', 'AuditLens Platform', 'platform@auditlens.local', '9000000000', 'platform', 5, 1, 'active', true)
  RETURNING tenant_id INTO _t_plat;

  INSERT INTO core_schema.tenants
    (tenant_code, company_name, display_name, company_email, company_mobile, firm_type, gstin, pan_number, tan,
     address_line1, city, state, country, pin_code, subscription_plan, max_users, storage_limit_gb, status, is_active)
  VALUES (
    'ACER', 'Acer Private Ltd', 'Acer Private Ltd', 'office@acer.demo', '9000000001', 'company',
    '29AAACA1000A1Z5', 'AAACA1000A', 'ACRA12345B',
    '100 MG Road, Indiranagar', 'Bengaluru', 'Karnataka', 'India', '560001',
    'enterprise', 100, 250, 'active', true
  ) RETURNING tenant_id INTO _t_acer;

  INSERT INTO core_schema.tenants
    (tenant_code, company_name, display_name, company_email, company_mobile, firm_type, gstin, pan_number, tan,
     address_line1, city, state, country, pin_code, subscription_plan, max_users, storage_limit_gb, status, is_active)
  VALUES (
    'HP', 'HP Private Ltd', 'HP Private Ltd', 'office@hp.demo', '9000000002', 'company',
    '27AAACH2000B1Z7', 'AAACH2000B', 'HPCA23456C',
    '42 Bandra Kurla Complex', 'Mumbai', 'Maharashtra', 'India', '400001',
    'enterprise', 100, 250, 'active', true
  ) RETURNING tenant_id INTO _t_hp;

  -- Financial years, subscriptions (used_units = 18 clients each), channel settings for ACER & HP
  FOR _t_id IN SELECT unnest(ARRAY[_t_acer, _t_hp]) LOOP
    INSERT INTO core_schema.financial_years (tenant_id, year_code, starts_on, ends_on, status, is_current)
    VALUES
      (_t_id, '2025-26', '2025-04-01', '2026-03-31', 'open', false),
      (_t_id, '2026-27', '2026-04-01', '2027-03-31', 'open', true);

    INSERT INTO billing_schema.subscriptions
      (tenant_id, subscription_code, plan_id, plan_name, plan_type, purchased_units, used_units,
       max_organizations, max_users, storage_limit_gb, billing_frequency, start_date, expiry_date, renewal_date,
       subscription_status, amount_paid, currency_code, auto_renewal)
    VALUES (
      _t_id,
      CASE WHEN _t_id = _t_acer THEN 'SUB-ACER-2026' ELSE 'SUB-HP-2026' END,
      _plan_id, 'Enterprise', 'enterprise', 100, 18,
      100, 100, 250, 'annual', '2026-04-01', '2027-03-31', '2027-04-01',
      'active', 99999.00, 'INR', false
    ) RETURNING subscription_id INTO _sub_id;

    INSERT INTO billing_schema.subscription_history (tenant_id, subscription_id, change_type, after_value, note)
    VALUES (_t_id, _sub_id, 'created', '{"plan":"enterprise","pan_capacity":100,"max_users":100}', 'Enterprise annual plan');

    INSERT INTO communication_schema.channel_settings (tenant_id, channel, provider, is_enabled, sender_address)
    VALUES
      (_t_id, 'whatsapp', 'test', true, CASE WHEN _t_id = _t_acer THEN '+91 90000 00001' ELSE '+91 90000 00002' END),
      (_t_id, 'email',    'test', true, CASE WHEN _t_id = _t_acer THEN 'office@acer.demo' ELSE 'office@hp.demo' END);
  END LOOP;

  -- 2. Staff Users
  -- ACER: 1 = Srivaraprasad (Super Admin), 2 = Sridhar Rao (Admin 1), 3 = Sagar Kumar (Article 1)
  _mob_seq := _mob_seq + 1;
  INSERT INTO core_schema.users
    (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
     designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active)
  VALUES (_t_acer, _r_sa, 'Srivaraprasad', NULL, 'Srivaraprasad', 'srivaraprasad@acer.demo', _mob_seq::text, _h_super, now(),
          'Firm Owner', 'Management', '2026-01-01', 0, true, true, false, true)
  RETURNING user_id INTO _u_sa_acer;

  _mob_seq := _mob_seq + 1;
  INSERT INTO core_schema.users
    (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
     designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, created_by)
  VALUES (_t_acer, _r_adm, 'Sridhar', 'Rao', 'Sridhar Rao', 'sridhar@acer.demo', _mob_seq::text, _h_admin, now(),
          'Chartered Accountant', 'Audit & Tax', '2026-01-05', 0, true, true, false, true, _u_sa_acer)
  RETURNING user_id INTO _uid;
  _acer_admins := array_append(_acer_admins, _uid);

  _mob_seq := _mob_seq + 1;
  INSERT INTO core_schema.users
    (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
     designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, reports_to, created_by)
  VALUES (_t_acer, _r_art, 'Sagar', 'Kumar', 'Sagar Kumar', 'sagar@acer.demo', _mob_seq::text, _h_article, now(),
          'Article Assistant', 'GST & Audit', '2026-02-01', 0, true, true, false, true, _acer_admins[1], _u_sa_acer)
  RETURNING user_id INTO _uid;
  _acer_articles := array_append(_acer_articles, _uid);

  -- Remaining 2 Admins of ACER (Admins 2..3, created by Srivaraprasad)
  FOR _i IN 2..3 LOOP
    _full := _acer_adm_names[_i];
    _first := split_part(_full, ' ', 1);
    _last  := NULLIF(split_part(_full, ' ', 2), '');
    _mob_seq := _mob_seq + 1;
    INSERT INTO core_schema.users
      (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
       designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, created_by)
    VALUES (_t_acer, _r_adm, _first, _last, _full, 'admin' || _i || '@acer.demo', _mob_seq::text, _h_admin, now(),
            'Chartered Accountant', 'Audit & Tax', '2026-01-05', 0, true, true, false, true, _u_sa_acer)
    RETURNING user_id INTO _uid;
    _acer_admins := array_append(_acer_admins, _uid);
  END LOOP;

  -- Remaining 5 Articles of ACER (Articles 2..6, 2 per Admin, created by Srivaraprasad)
  FOR _idx IN 2..6 LOOP
    _full := _acer_art_names[_idx];
    _first := split_part(_full, ' ', 1);
    _last  := NULLIF(split_part(_full, ' ', 2), '');
    _adm_idx := ((_idx - 1) / 2) + 1;  -- 1-2 -> Admin 1, 3-4 -> Admin 2, 5-6 -> Admin 3
    _mob_seq := _mob_seq + 1;
    INSERT INTO core_schema.users
      (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
       designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, reports_to, created_by)
    VALUES (_t_acer, _r_art, _first, _last, _full, 'article' || _idx || '@acer.demo', _mob_seq::text, _h_article, now(),
            'Article Assistant', 'GST & Audit', '2026-02-01', 0, true, true, false, true, _acer_admins[_adm_idx], _u_sa_acer)
    RETURNING user_id INTO _uid;
    _acer_articles := array_append(_acer_articles, _uid);
  END LOOP;

  -- HP: 1 Super Admin + 3 Admins + 6 Articles (2 per Admin)
  _mob_seq := _mob_seq + 1;
  INSERT INTO core_schema.users
    (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
     designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active)
  VALUES (_t_hp, _r_sa, 'Harishankar', 'Nair', 'Harishankar Nair', 'superadmin@hp.demo', _mob_seq::text, _h_super, now(),
          'Firm Owner', 'Management', '2026-01-01', 0, true, true, false, true)
  RETURNING user_id INTO _u_sa_hp;

  FOR _i IN 1..3 LOOP
    _full := _hp_adm_names[_i];
    _first := split_part(_full, ' ', 1);
    _last  := NULLIF(split_part(_full, ' ', 2), '');
    _mob_seq := _mob_seq + 1;
    INSERT INTO core_schema.users
      (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
       designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, created_by)
    VALUES (_t_hp, _r_adm, _first, _last, _full, 'admin' || _i || '@hp.demo', _mob_seq::text, _h_admin, now(),
            'Chartered Accountant', 'Audit & Tax', '2026-01-05', 0, true, true, false, true, _u_sa_hp)
    RETURNING user_id INTO _uid;
    _hp_admins := array_append(_hp_admins, _uid);
  END LOOP;

  FOR _idx IN 1..6 LOOP
    _full := _hp_art_names[_idx];
    _first := split_part(_full, ' ', 1);
    _last  := NULLIF(split_part(_full, ' ', 2), '');
    _adm_idx := ((_idx - 1) / 2) + 1;  -- 1-2 -> Admin 1, 3-4 -> Admin 2, 5-6 -> Admin 3
    _mob_seq := _mob_seq + 1;
    INSERT INTO core_schema.users
      (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
       designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, reports_to, created_by)
    VALUES (_t_hp, _r_art, _first, _last, _full, 'article' || _idx || '@hp.demo', _mob_seq::text, _h_article, now(),
            'Article Assistant', 'GST & Audit', '2026-02-01', 0, true, true, false, true, _hp_admins[_adm_idx], _u_sa_hp)
    RETURNING user_id INTO _uid;
    _hp_articles := array_append(_hp_articles, _uid);
  END LOOP;

  -- Platform Owner: Thrinethra, backfill created_by on ACER, HP & their Super Admins
  _mob_seq := _mob_seq + 1;
  INSERT INTO core_schema.users
    (tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
     designation, department, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active)
  VALUES (_t_plat, _r_plat, 'Thrinethra', NULL, 'Thrinethra', 'thrinethra@platform.auditlens.local', _mob_seq::text, _h_super, now(),
          'Platform Owner', 'Platform', '2026-01-01', 0, true, true, false, true)
  RETURNING user_id INTO _u_thrinethra;

  UPDATE core_schema.tenants SET created_by = _u_thrinethra WHERE tenant_id IN (_t_acer, _t_hp);
  UPDATE core_schema.users   SET created_by = _u_thrinethra WHERE user_id IN (_u_sa_acer, _u_sa_hp);

  -- 3. Onboard 18 Clients per Tenant (3 per Article across 6 Articles) + 18 Client Logins
  FOR _firms IN
    SELECT * FROM (VALUES
      ('ACER', _t_acer, _u_sa_acer, _acer_admins, _acer_articles, '29', 'Karnataka',   'Bengaluru', '560001', 'A', 'BLRA', 'acer'),
      ('HP',   _t_hp,   _u_sa_hp,   _hp_admins,   _hp_articles,   '27', 'Maharashtra', 'Mumbai',    '400001', 'B', 'MUMH', 'hp')
    ) AS f(code, tid, sa_id, admins, articles, st_code, st_name, city, pin, pan_suffix, tan_pref, domain)
  LOOP
    _c_total := 0;
    FOR _art_idx IN 1..6 LOOP
      _adm_idx := ((_art_idx - 1) / 2) + 1;
      FOR _j IN 1..3 LOOP
        _c_total := _c_total + 1;
        _pan     := 'AABC' || CASE WHEN _firms.code = 'ACER' THEN 'A' ELSE 'H' END || lpad(_c_total::text, 4, '0') || _firms.pan_suffix;
        _gstin   := _firms.st_code || _pan || '1Z' || chr(65 + ((_c_total - 1) % 26));
        _tan     := _firms.tan_pref || lpad(_c_total::text, 5, '0') || _firms.pan_suffix;
        _cname   := _firms.code || ' Client ' || lpad(_c_total::text, 2, '0') || ' Pvt Ltd';
        _ctrade  := _firms.code || ' Client ' || lpad(_c_total::text, 2, '0');
        _cperson := _firms.code || ' Contact ' || lpad(_c_total::text, 2, '0');
        _cemail  := 'client' || lpad(_c_total::text, 2, '0') || '@' || _firms.domain || '.demo';
        _mob_seq := _mob_seq + 1;
        _cmob    := _mob_seq::text;

        INSERT INTO core_schema.organizations (
          tenant_id, display_name, legal_name, trade_name, organization_type, pan_number, pan_holder_name,
          incorporation_date, nature_of_business, industry_type, annual_turnover, employee_count,
          primary_contact_name, primary_contact_email, primary_contact_mobile, lead_source,
          client_category, risk_category, priority_level,
          relationship_manager_id, assigned_auditor_id, assigned_article_id, escalation_manager_id,
          gst_enabled, tds_enabled, audit_enabled, storage_limit_gb, storage_used_gb,
          onboarding_status, activation_ready, is_active, created_by
        ) VALUES (
          _firms.tid, _ctrade, _cname, _ctrade, 'private_limited', _pan, _cname,
          '2018-04-01', 'Trading & Professional Services', 'Services', 50000000.00, 25,
          _cperson, _cemail, _cmob, 'Referral',
          'A', 'low', 'medium',
          _firms.admins[_adm_idx], _firms.admins[_adm_idx], _firms.articles[_art_idx], _firms.sa_id,
          true, true, true, 10, 0,
          'active', true, true, _firms.sa_id
        ) RETURNING organization_id INTO _oid;

        INSERT INTO core_schema.branches (
          tenant_id, organization_id, branch_name, branch_code, gstin, branch_manager, state_code,
          branch_email, branch_mobile, branch_address, is_gst_applicable, is_tds_applicable, is_audit_applicable,
          is_active, pan_number, created_by
        ) VALUES (
          _firms.tid, _oid, 'Head Office', _firms.code || '-C' || lpad(_c_total::text, 2, '0') || '-HO',
          _gstin, _cperson, _firms.st_code, _cemail, _cmob, 'Plot ' || _c_total || ', ' || _firms.city,
          true, true, true, true, _pan, _firms.sa_id
        ) RETURNING branch_id INTO _bid;

        INSERT INTO core_schema.organization_addresses (
          organization_id, branch_id, address_type, address_line_1, city, district, state, state_code, country, pincode, is_active, created_by
        ) VALUES (
          _oid, _bid, 'registered', 'Plot ' || _c_total || ', Business Park', _firms.city, _firms.city, _firms.st_name, _firms.st_code, 'India', _firms.pin, true, _firms.sa_id
        );

        INSERT INTO core_schema.organization_contacts (
          tenant_id, organization_id, branch_id, contact_type, name, email, phone, is_primary, designation
        ) VALUES (
          _firms.tid, _oid, _bid, 'primary', _cperson, _cemail, _cmob, true, 'Director'
        );

        INSERT INTO core_schema.organization_registrations (
          tenant_id, organization_id, branch_id, registration_type, registration_number, details, valid_from, created_by
        ) VALUES
          (_firms.tid, _oid, NULL, 'PAN', _pan, '{}'::jsonb, '2018-04-01', _firms.sa_id),
          (_firms.tid, _oid, _bid, 'GST', _gstin, '{"type":"regular"}'::jsonb, '2018-04-01', _firms.sa_id),
          (_firms.tid, _oid, _bid, 'TAN', _tan, '{}'::jsonb, '2018-04-01', _firms.sa_id);

        INSERT INTO core_schema.onboarding_status (
          organization_id, branch_id, profile_completion_percentage, gst_setup_completed, tds_setup_completed,
          audit_setup_completed, document_setup_completed, user_setup_completed, branch_setup_completed,
          engagement_setup_completed, activation_ready, onboarding_stage, onboarding_owner, last_reviewed_at, reviewed_by, created_by
        ) VALUES (
          _oid, _bid, 100, true, true, true, true, true, true, true, true, 'completed',
          _firms.articles[_art_idx], now(), _firms.admins[_adm_idx], _firms.sa_id
        );

        INSERT INTO billing_schema.pan_ledger (tenant_id, pan, status, organization_id, confirmed_at, reserved_by)
        VALUES (_firms.tid, _pan, 'active', _oid, now(), _firms.sa_id);

        INSERT INTO compliance_schema.gst_registrations (
          tenant_id, organization_id, branch_id, gstin_number, gst_registration_type, legal_name, trade_name,
          registration_date, gst_filing_frequency, return_types, e_invoicing_applicable, lut_applicable,
          export_applicable, reverse_charge_applicable, hsn_summary_required, is_sez_taxpayer, status, created_by
        ) VALUES (
          _firms.tid, _oid, _bid, _gstin, 'regular', _cname, _ctrade,
          '2018-04-01', 'monthly', '["GSTR-1","GSTR-3B","GSTR-9"]'::jsonb, false, false,
          false, false, true, false, 'active', _firms.sa_id
        );

        INSERT INTO compliance_schema.tds_configurations (
          tenant_id, organization_id, branch_id, tan_number, tan_registration_date,
          salary_tds_applicable, vendor_tds_applicable, contractor_tds_applicable,
          tds_filing_frequency, payroll_integration, rule_configuration, status, created_by
        ) VALUES (
          _firms.tid, _oid, _bid, _tan, '2018-04-01',
          true, true, true, 'quarterly', false, '{}'::jsonb, 'active', _firms.sa_id
        );

        -- Client portal login (1 per client)
        INSERT INTO core_schema.users (
          tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, password_changed_at,
          designation, joining_date, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, created_by
        ) VALUES (
          _firms.tid, _r_cli, _firms.code || 'Client' || lpad(_c_total::text, 2, '0'), 'Director', _cperson, _cemail, _cmob, _h_client, now(),
          'Director', '2026-03-01', 0, true, true, false, true, _firms.sa_id
        ) RETURNING user_id INTO _cu_id;

        INSERT INTO core_schema.user_organizations (tenant_id, user_id, organization_id, is_primary, created_by)
        VALUES (_firms.tid, _cu_id, _oid, true, _firms.sa_id);
      END LOOP;
    END LOOP;
  END LOOP;

  RAISE NOTICE 'Custom seed complete: PLATFORM (1 owner) + ACER (28 users, 18 clients) + HP (28 users, 18 clients).';
END
$seed$;

COMMIT;

-- ---------------------------------------------------------------------
-- Verification output in pgAdmin Data Output
-- ---------------------------------------------------------------------
SELECT
  t.tenant_code,
  r.role_code,
  count(*) AS user_count,
  min((substring(u.user_id::text FROM 25))::int) AS min_user_id,
  max((substring(u.user_id::text FROM 25))::int) AS max_user_id,
  (SELECT count(*) FROM core_schema.organizations o WHERE o.tenant_id = t.tenant_id) AS tenant_clients
FROM core_schema.users u
JOIN core_schema.tenants t USING (tenant_id)
JOIN core_schema.roles r USING (role_id)
GROUP BY t.tenant_id, t.tenant_code, r.role_code
ORDER BY t.tenant_code, min_user_id;
