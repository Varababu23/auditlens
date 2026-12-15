-- =====================================================================
-- AuditLens: SAMPLE DATA for all 111 tables (development / demo only)
--
-- * Run ONCE, after database/full/AuditLens_Create_All.sql, on a database with no data.
-- * Everything is one transaction: any error leaves the database unchanged.
-- * It stops if the database already holds a firm or users, and checks itself at the end.
-- * All people, companies, tax numbers and amounts are made up. "As of" date: 10 December 2026.
-- * Demo logins have well-known passwords (shown on the login page). NEVER load this into a live system.
-- * Sample documents are records only until you run backend/scripts/store_sample_files.py, which puts a real file in S3 for each.
-- =====================================================================
BEGIN;
SET LOCAL timezone = 'Asia/Kolkata';

DO $guard$
BEGIN
  IF to_regclass('core_schema.tenants') IS NULL THEN
    RAISE EXCEPTION 'AuditLens tables not found. Run AuditLens_Create_All.sql first.';
  END IF;
  IF EXISTS (SELECT 1 FROM core_schema.tenants) OR EXISTS (SELECT 1 FROM core_schema.users) OR EXISTS (SELECT 1 FROM core_schema.roles) THEN
    RAISE EXCEPTION 'This database already contains data. Nothing was changed.';
  END IF;
END
$guard$;

-- While loading, rows get long ids; the last step turns them into 1, 2, 3 ... in every table (see migration M020).
DO $long$
DECLARE d record;
BEGIN
  FOR d IN SELECT a.attrelid::regclass AS t, a.attname AS id FROM pg_attrdef x JOIN pg_attribute a ON a.attrelid = x.adrelid AND a.attnum = x.adnum
            WHERE pg_get_expr(x.adbin, x.adrelid) LIKE '%next_id(%' LOOP
    EXECUTE format('ALTER TABLE %s ALTER COLUMN %I SET DEFAULT gen_random_uuid()', d.t, d.id);
  END LOOP;
END
$long$;

-- Turns a readable key such as 'client:sunrise' into a fixed UUID, so every link below can be read and checked.
CREATE FUNCTION pg_temp.k(t text) RETURNS uuid LANGUAGE sql IMMUTABLE AS
$$ SELECT overlay(overlay(md5('auditlens-sample:' || t) placing '4' from 13) placing '8' from 17)::uuid $$;

-- Who looks after each client. Everything below follows this one table:
--   CA Priya Sharma: Rohan Verma -> Sunrise Textiles,       Sneha Iyer  -> BlueSky Software
--   CA Karthik Rao:  Aditya Nair -> Redwood Constructions,  Pooja Gupta -> Green Pharma
CREATE FUNCTION pg_temp.ca(client text) RETURNS uuid LANGUAGE sql IMMUTABLE AS
$$ SELECT pg_temp.k(CASE client WHEN 'sunrise' THEN 'user:priya' WHEN 'bluesky' THEN 'user:priya' WHEN 'redwood' THEN 'user:karthik' WHEN 'green' THEN 'user:karthik' END) $$;
CREATE FUNCTION pg_temp.article(client text) RETURNS uuid LANGUAGE sql IMMUTABLE AS
$$ SELECT pg_temp.k(CASE client WHEN 'sunrise' THEN 'user:rohan' WHEN 'bluesky' THEN 'user:sneha' WHEN 'redwood' THEN 'user:aditya' WHEN 'green' THEN 'user:pooja' END) $$;

-- ---------------------------------------------------------------- firm, roles, users
INSERT INTO core_schema.tenants (tenant_id, tenant_code, company_name, company_email, company_mobile, subscription_plan, max_users, storage_limit_gb, is_active, created_at)
VALUES (pg_temp.k('firm'), 'DEMO', 'AuditLens Demo CA Firm', 'demo@auditlens.demo', '9000000000', 'professional', 50, 100, true, '2026-01-01');

INSERT INTO core_schema.roles (role_id, role_name, role_code, permissions, description) VALUES
 (pg_temp.k('role:super_admin'), 'Super Admin', 'super_admin', '{}', 'Full access to the firm'),
 (pg_temp.k('role:admin'), 'Admin', 'admin', '{}', 'Manages clients, staff and filings'),
 (pg_temp.k('role:article'), 'Article', 'article', '{}', 'Prepares filings and working papers'),
 (pg_temp.k('role:client'), 'Client', 'client', '{}', 'Sees only their own company');

INSERT INTO core_schema.users (user_id, tenant_id, role_id, first_name, last_name, full_name, email, mobile, password_hash, designation, department,
       joining_date, last_login_at, failed_login_attempts, email_verified, mobile_verified, mfa_enabled, is_active, created_at, emergency_contact_name, emergency_contact_mobile, reports_to)
SELECT pg_temp.k('user:' || split_part(lower(v.name), ' ', 1)), pg_temp.k('firm'), pg_temp.k('role:' || v.role), split_part(v.name, ' ', 1), split_part(v.name, ' ', 2), v.name,
       v.email, v.mobile, v.hash, v.designation, v.department, v.joined::date, v.login::timestamptz, 0, true, true, false, true, v.joined::timestamptz, v.ename, v.emobile, CASE WHEN v.ca IS NOT NULL THEN pg_temp.k('user:' || v.ca) END
  FROM (VALUES
   ('Arjun Mehta', 'super_admin', 'superadmin@auditlens.demo', '9876500001', '$2b$12$otZRxKqTkmhjpBzOeeudwuphrEOIN3MKxKg0H3PGzqNpwE/FSFw2G', 'Firm Owner', 'Management', '2026-01-01', '2026-12-10 09:05', 'Kavita Mehta', '9876510001', NULL),
   ('Priya Sharma', 'admin', 'admin@auditlens.demo', '9876500002', '$2b$12$mCdLn.UHPsbJXVqnc45MMOsKEE0i/akNjne7MqWSYOuM/Nquug3BG', 'Chartered Accountant', 'Audit & Tax', '2026-01-05', '2026-12-10 09:20', 'Nitin Sharma', '9876510002', NULL),
   ('Karthik Rao', 'admin', 'admin2@auditlens.demo', '9876500005', '$2b$12$mCdLn.UHPsbJXVqnc45MMOsKEE0i/akNjne7MqWSYOuM/Nquug3BG', 'Chartered Accountant', 'Audit & Tax', '2026-01-08', '2026-12-10 09:25', 'Lakshmi Rao', '9876510005', NULL),
   ('Rohan Verma', 'article', 'article@auditlens.demo', '9876500003', '$2b$12$CILeO7MsDqdlR4cCxIycqeuVi7ozAbd35L67yItqjoRfl9M/1MBM.', 'Article Assistant', 'GST & Audit', '2026-02-10', '2026-12-10 09:30', 'Sunita Verma', '9876510003', 'priya'),
   ('Sneha Iyer', 'article', 'article2@auditlens.demo', '9876500004', '$2b$12$CILeO7MsDqdlR4cCxIycqeuVi7ozAbd35L67yItqjoRfl9M/1MBM.', 'Article Assistant', 'TDS & Audit', '2026-03-01', '2026-12-09 18:10', 'Ramesh Iyer', '9876510004', 'priya'),
   ('Aditya Nair', 'article', 'article3@auditlens.demo', '9876500006', '$2b$12$CILeO7MsDqdlR4cCxIycqeuVi7ozAbd35L67yItqjoRfl9M/1MBM.', 'Article Assistant', 'GST & Audit', '2026-03-02', '2026-12-10 09:35', 'Geeta Nair', '9876510006', 'karthik'),
   ('Pooja Gupta', 'article', 'article4@auditlens.demo', '9876500007', '$2b$12$CILeO7MsDqdlR4cCxIycqeuVi7ozAbd35L67yItqjoRfl9M/1MBM.', 'Article Assistant', 'TDS & Audit', '2026-03-05', '2026-12-09 17:50', 'Anil Gupta', '9876510007', 'karthik'),
   ('Rahul Desai', 'client', 'client@auditlens.demo', '9870011111', '$2b$12$fhxtu6fwC0HRZmxC9j6fUuRDF0rvVB16iHYU5mF3dkRlsTIFVg.Ee', 'Director', NULL, '2026-01-15', '2026-12-09 19:00', NULL, NULL, NULL),
   ('Ananya Krishnan', 'client', 'client2@auditlens.demo', '9870022222', '$2b$12$fhxtu6fwC0HRZmxC9j6fUuRDF0rvVB16iHYU5mF3dkRlsTIFVg.Ee', 'Finance Head', NULL, '2026-02-01', '2026-12-09 11:30', NULL, NULL, NULL),
   ('Vikram Singh', 'client', 'client3@auditlens.demo', '9870033333', '$2b$12$fhxtu6fwC0HRZmxC9j6fUuRDF0rvVB16iHYU5mF3dkRlsTIFVg.Ee', 'Designated Partner', NULL, '2026-03-10', '2026-12-08 08:15', NULL, NULL, NULL),
   ('Meena Kapoor', 'client', 'client4@auditlens.demo', '9870044444', '$2b$12$fhxtu6fwC0HRZmxC9j6fUuRDF0rvVB16iHYU5mF3dkRlsTIFVg.Ee', 'Partner', NULL, '2026-03-15', '2026-12-07 10:45', NULL, NULL, NULL)
  ) v(name, role, email, mobile, hash, designation, department, joined, login, ename, emobile, ca);

INSERT INTO core_schema.user_permissions (tenant_id, user_id, screen, can_view, can_create, can_edit, can_delete)
SELECT pg_temp.k('firm'), pg_temp.k('user:' || u), s, true, c, e, false
  FROM (VALUES ('rohan', 'clients', false, false), ('rohan', 'documents', true, true), ('rohan', 'gst', true, true), ('rohan', 'audit', true, true),
               ('sneha', 'clients', false, false), ('sneha', 'documents', true, true), ('sneha', 'tds', true, true), ('sneha', 'audit', true, true),
               ('aditya', 'clients', false, false), ('aditya', 'documents', true, true), ('aditya', 'gst', true, true), ('aditya', 'audit', true, true),
               ('pooja', 'clients', false, false), ('pooja', 'documents', true, true), ('pooja', 'tds', true, true), ('pooja', 'audit', true, true)) v(u, s, c, e);

-- Old, closed sessions: they can never be used to sign in.
INSERT INTO core_schema.user_sessions (tenant_id, user_id, refresh_token, refresh_token_hash, ip_address, device_info, login_at, expires_at, revoked_at, is_active)
SELECT pg_temp.k('firm'), pg_temp.k('user:' || u), h, h, '192.0.2.10', 'Sample browser', t::timestamptz, t::timestamptz + interval '7 days', t::timestamptz + interval '8 hours', false
  FROM (VALUES ('arjun', '2026-11-20 09:00'), ('priya', '2026-11-20 09:10'), ('rohan', '2026-11-20 09:15')) v(u, t), LATERAL (SELECT md5('a' || u) || md5('b' || u) AS h) x;

-- ---------------------------------------------------------------- clients
INSERT INTO core_schema.organizations (organization_id, tenant_id, display_name, legal_name, trade_name, organization_type, pan_number, pan_holder_name, cin_number, llpin,
       incorporation_date, nature_of_business, industry_type, annual_turnover, employee_count, primary_contact_name, primary_contact_email, primary_contact_mobile, lead_source,
       client_category, risk_category, priority_level, relationship_manager_id, assigned_auditor_id, assigned_article_id, escalation_manager_id, gst_enabled, tds_enabled, audit_enabled,
       authorized_capital, paid_up_capital, storage_limit_gb, storage_used_gb, onboarding_status, activation_ready, is_active, created_at, created_by)
SELECT pg_temp.k('client:' || v.key), pg_temp.k('firm'), COALESCE(v.trade, v.legal), v.legal, v.trade, v.type, v.pan, v.legal, v.cin, v.llpin, v.inc::date, v.nature, v.industry, v.turnover, v.staff,
       v.contact, v.email, v.mobile, 'Referral', v.cat, v.risk, v.prio, pg_temp.ca(v.key), pg_temp.ca(v.key), pg_temp.article(v.key), pg_temp.k('user:arjun'),
       true, v.tds, v.audit, v.auth, v.paid, 10, 1, v.stage, v.stage = 'active', true, v.created::timestamptz, pg_temp.k('user:arjun')
  FROM (VALUES
   ('sunrise', 'Sunrise Textiles Pvt Ltd', 'Sunrise Textiles', 'private_limited', 'AABCS1429B', 'U17110GJ2012PTC071234', NULL, '2012-06-14', 'Manufacture of cotton fabric and garments', 'Textiles', 142000000.00, 86,
     'Rahul Desai', 'rahul@sunrisetextiles.example', '+91 98700 11111', 'A', 'medium', 'high', true, true, 10000000.00, 5000000.00, 'active', '2026-01-15'),
   ('bluesky', 'BlueSky Software Solutions Pvt Ltd', 'BlueSky Tech', 'private_limited', 'AADCB2230M', 'U72200KA2016PTC091234', NULL, '2016-09-02', 'Software development and support', 'Information Technology', 68000000.00, 54,
     'Ananya Krishnan', 'ananya@blueskytech.example', '+91 98700 22222', 'A', 'low', 'medium', true, true, 5000000.00, 1000000.00, 'active', '2026-02-01'),
   ('redwood', 'Redwood Constructions LLP', NULL, 'llp', 'AAEFR1234F', NULL, 'AAB-1234', '2018-04-20', 'Civil construction and works contracts', 'Construction', 96000000.00, 40,
     'Vikram Singh', 'vikram@redwoodconstruct.example', '+91 98700 33333', 'B', 'medium', 'medium', true, true, NULL, NULL, 'active', '2026-03-10'),
   ('green', 'Green Pharma Distributors', 'Green Pharma', 'partnership', 'AABFG5678K', NULL, NULL, '2014-11-05', 'Wholesale of medicines', 'Pharmaceuticals', 121000000.00, 22,
     'Meena Kapoor', 'meena@greenpharma.example', '+91 98700 44444', 'B', 'high', 'high', true, true, NULL, NULL, 'active', '2026-03-15')
  ) v(key, legal, trade, type, pan, cin, llpin, inc, nature, industry, turnover, staff, contact, email, mobile, cat, risk, prio, tds, audit, auth, paid, stage, created);

INSERT INTO core_schema.branches (branch_id, tenant_id, organization_id, branch_name, branch_code, gstin, branch_manager, state_code, branch_email, branch_mobile, branch_address,
       is_gst_applicable, is_tds_applicable, is_audit_applicable, is_active, pan_number, created_at, created_by)
SELECT pg_temp.k('branch:' || v.key), pg_temp.k('firm'), o.organization_id, v.name, v.code, v.gstin, o.primary_contact_name, left(v.gstin, 2), o.primary_contact_email, o.primary_contact_mobile, v.address,
       true, o.tds_enabled, o.audit_enabled, true, o.pan_number, o.created_at + v.later * interval '1 day', o.relationship_manager_id
  FROM (VALUES
   ('sunrise', 'sunrise', 'Head Office', 'SUN-HO', '24AABCS1429B1Z0', '12, Industrial Estate, Surat', 0),
   ('sunrise-mum', 'sunrise', 'Mumbai Depot', 'SUN-MUM', '27AABCS1429B1ZU', 'Unit 4, Bhiwandi Warehouse Park, Thane', 30),
   ('bluesky', 'bluesky', 'Head Office', 'BLU-HO', '29AADCB2230M1ZP', '45, Koramangala, Bengaluru', 0),
   ('redwood', 'redwood', 'Head Office', 'RED-HO', '09AAEFR1234F1ZH', 'Plot 22, Sector 62, Noida', 0),
   ('green', 'green', 'Head Office', 'GRN-HO', '09AABFG5678K1ZW', '88, MG Road, Lucknow', 0)
  ) v(key, org, name, code, gstin, address, later)
  JOIN core_schema.organizations o ON o.organization_id = pg_temp.k('client:' || v.org);

INSERT INTO core_schema.user_organizations (tenant_id, user_id, organization_id, is_primary, created_by)
SELECT pg_temp.k('firm'), pg_temp.k('user:' || u), pg_temp.k('client:' || c), true, pg_temp.k('user:arjun')
  FROM (VALUES ('rahul', 'sunrise'), ('ananya', 'bluesky'), ('vikram', 'redwood'), ('meena', 'green')) v(u, c);

INSERT INTO core_schema.organization_addresses (organization_id, branch_id, address_type, address_line_1, city, district, state, state_code, country, pincode, is_active, created_at)
SELECT pg_temp.k('client:' || c), pg_temp.k('branch:' || b), t, l, city, city, st, sc, 'India', pin, true, d::timestamptz
  FROM (VALUES ('sunrise', 'sunrise', 'registered', '12, Industrial Estate', 'Surat', 'Gujarat', '24', '395003', '2026-01-15'),
               ('sunrise', 'sunrise-mum', 'branch', 'Unit 4, Bhiwandi Warehouse Park', 'Thane', 'Maharashtra', '27', '421302', '2026-02-14'),
               ('bluesky', 'bluesky', 'registered', '45, Koramangala', 'Bengaluru', 'Karnataka', '29', '560034', '2026-02-01'),
               ('redwood', 'redwood', 'registered', 'Plot 22, Sector 62', 'Noida', 'Uttar Pradesh', '09', '201309', '2026-03-10'),
               ('green', 'green', 'registered', '88, MG Road', 'Lucknow', 'Uttar Pradesh', '09', '226001', '2026-03-15')) v(c, b, t, l, city, st, sc, pin, d);

INSERT INTO core_schema.organization_contacts (tenant_id, organization_id, branch_id, contact_type, name, email, phone, is_primary, designation)
SELECT pg_temp.k('firm'), o.organization_id, b.branch_id, 'primary', o.primary_contact_name, o.primary_contact_email, o.primary_contact_mobile, true, u.designation
  FROM core_schema.organizations o JOIN core_schema.branches b ON b.organization_id = o.organization_id AND b.branch_name = 'Head Office'
  JOIN core_schema.user_organizations uo ON uo.organization_id = o.organization_id JOIN core_schema.users u ON u.user_id = uo.user_id
UNION ALL SELECT pg_temp.k('firm'), pg_temp.k('client:sunrise'), pg_temp.k('branch:sunrise'), 'accounts', 'Kiran Shah', 'accounts@sunrisetextiles.example', '+91 98700 11112', false, 'Accounts Manager';

INSERT INTO core_schema.organization_bank_accounts (tenant_id, organization_id, branch_id, bank_name, account_no, ifsc, branch, account_type)
SELECT pg_temp.k('firm'), pg_temp.k('client:' || c), pg_temp.k('branch:' || c), 'Sample Bank', n, 'SMPL0' || i, p, t
  FROM (VALUES ('sunrise', '000000001111', '000101', 'Surat', 'current'), ('sunrise', '000000001112', '000101', 'Surat', 'cc'), ('bluesky', '000000002222', '000202', 'Bengaluru', 'current'),
               ('redwood', '000000003333', '000303', 'Noida', 'current'), ('green', '000000004444', '000404', 'Lucknow', 'od')) v(c, n, i, p, t);

INSERT INTO core_schema.key_management_persons (organization_id, branch_id, full_name, designation, din_number, pan_number, mobile, email, date_of_birth, joining_date, status, is_active)
SELECT pg_temp.k('client:' || c), pg_temp.k('branch:' || c), n, d, din, pan, m, e, b::date, j::date, 'active', true
  FROM (VALUES ('sunrise', 'Rahul Desai', 'Director', '01234567', 'ABCPD1111A', '+91 98700 11111', 'rahul@sunrisetextiles.example', '1978-05-11', '2012-06-14'),
               ('sunrise', 'Nisha Desai', 'Director', '01234568', 'ABCPD2222B', '+91 98700 11113', 'nisha@sunrisetextiles.example', '1981-02-23', '2012-06-14'),
               ('bluesky', 'Ananya Krishnan', 'Director', '02345678', 'ABCPK3333C', '+91 98700 22222', 'ananya@blueskytech.example', '1985-09-30', '2016-09-02'),
               ('redwood', 'Vikram Singh', 'Designated Partner', '03456789', 'ABCPS4444D', '+91 98700 33333', 'vikram@redwoodconstruct.example', '1975-12-01', '2018-04-20'),
               ('green', 'Meena Kapoor', 'Partner', NULL, 'ABCPK5555E', '+91 98700 44444', 'meena@greenpharma.example', '1980-07-19', '2014-11-05')) v(c, n, d, din, pan, m, e, b, j);

INSERT INTO core_schema.onboarding_status (organization_id, branch_id, profile_completion_percentage, gst_setup_completed, tds_setup_completed, audit_setup_completed, document_setup_completed,
       user_setup_completed, branch_setup_completed, engagement_setup_completed, activation_ready, onboarding_stage, onboarding_owner, last_reviewed_at, reviewed_by)
SELECT o.organization_id, b.branch_id, CASE WHEN o.activation_ready THEN 100 ELSE 60 END, true, o.tds_enabled, o.audit_enabled, o.activation_ready, true, true, o.activation_ready, o.activation_ready,
       CASE WHEN o.activation_ready THEN 'completed' ELSE 'documents' END, o.assigned_article_id, o.created_at + interval '5 days', o.relationship_manager_id
  FROM core_schema.organizations o JOIN core_schema.branches b ON b.organization_id = o.organization_id AND b.branch_name = 'Head Office';

INSERT INTO core_schema.financial_years (tenant_id, year_code, starts_on, ends_on, is_current, created_at) VALUES
 (pg_temp.k('firm'), '2024-25', '2024-04-01', '2025-03-31', false, '2026-01-01'), (pg_temp.k('firm'), '2025-26', '2025-04-01', '2026-03-31', false, '2026-01-01'),
 (pg_temp.k('firm'), '2026-27', '2026-04-01', '2027-03-31', true, '2026-04-01');

INSERT INTO core_schema.engagements (engagement_id, tenant_id, organization_id, branch_id, engagement_code, engagement_name, engagement_type, service_line, financial_year, start_date, end_date,
       billing_frequency, engagement_value, assigned_partner_id, engagement_status, priority_level, is_renewable, renewal_date, is_active, created_by)
SELECT pg_temp.k('engagement:' || e), pg_temp.k('firm'), pg_temp.k('client:' || c), pg_temp.k('branch:' || c), code, n, t, l, fy, s::date, f::date, bf, v, pg_temp.k('user:arjun'), st, pr, rn, r::date, st = 'active', pg_temp.ca(c)
  FROM (VALUES ('sunrise-gst', 'sunrise', 'ENG-2627-001', 'GST compliance FY 2026-27', 'gst_compliance', 'GST', '2026-27', '2026-04-01', '2027-03-31', 'monthly', 120000.00, 'active', 'high', true, '2027-04-01'),
               ('sunrise-audit', 'sunrise', 'ENG-2627-002', 'Statutory audit FY 2026-27', 'statutory_audit', 'Audit', '2026-27', '2026-11-01', '2027-09-30', 'annual', 250000.00, 'active', 'high', true, '2027-10-01'),
               ('bluesky-audit', 'bluesky', 'ENG-2627-003', 'Internal audit FY 2026-27', 'internal_audit', 'Audit', '2026-27', '2026-12-01', '2027-03-31', 'annual', 90000.00, 'active', 'medium', true, '2027-04-01'),
               ('redwood-audit', 'redwood', 'ENG-2526-004', 'Statutory audit FY 2025-26', 'statutory_audit', 'Audit', '2025-26', '2026-05-01', '2026-09-30', 'annual', 180000.00, 'completed', 'medium', false, NULL),
               ('green-audit', 'green', 'ENG-2526-005', 'Tax audit FY 2025-26', 'tax_audit', 'Audit', '2025-26', '2026-06-10', '2026-10-31', 'annual', 75000.00, 'active', 'high', true, '2027-04-01')
       ) x(e, c, code, n, t, l, fy, s, f, bf, v, st, pr, rn, r);

INSERT INTO core_schema.client_notes (tenant_id, organization_id, branch_id, engagement_id, created_by, communication_type, communication_channel, subject, summary, storage_provider, storage_file_path,
       follow_up_required, follow_up_date, follow_up_status, is_internal, is_important, is_active, created_at)
VALUES (pg_temp.k('firm'), pg_temp.k('client:sunrise'), pg_temp.k('branch:sunrise'), pg_temp.k('engagement:sunrise-audit'), pg_temp.k('user:priya'), 'meeting', 'in_person', 'Interim audit planning',
        'Agreed the stock count date and the list of papers. Client will share the trial balance.', 'none', '', true, '2026-12-15', 'pending', true, true, true, '2026-11-25 15:00'),
       (pg_temp.k('firm'), pg_temp.k('client:green'), pg_temp.k('branch:green'), pg_temp.k('engagement:green-audit'), pg_temp.k('user:pooja'), 'call', 'phone', 'Tax audit papers pending',
        'Reminded the client about the stock statement.', 'none', '', true, '2026-12-11', 'pending', true, false, true, '2026-12-04 12:00');

-- ---------------------------------------------------------------- the firm's own subscription
INSERT INTO billing_schema.subscription_plans (plan_id, plan_code, name, billing_cycle, max_clients, max_users, features, price) VALUES
 (pg_temp.k('plan:starter'), 'starter', 'Starter', 'monthly', 10, 5, '{"storage_gb": 10}', 1999), (pg_temp.k('plan:pro'), 'professional', 'Professional', 'annual', 50, 50, '{"storage_gb": 100}', 49999);
INSERT INTO billing_schema.subscriptions (subscription_id, tenant_id, subscription_code, plan_id, plan_name, plan_type, purchased_units, used_units, max_organizations, max_users, storage_limit_gb, billing_frequency,
       start_date, expiry_date, renewal_date, subscription_status, amount_paid, currency_code, auto_renewal)
VALUES (pg_temp.k('subscription'), pg_temp.k('firm'), 'SUB-2026-001', pg_temp.k('plan:pro'), 'Professional', 'professional', 50, 4, 50, 50, 100, 'annual', '2026-04-01', '2027-03-31', '2027-04-01', 'active', 49999, 'INR', false);
INSERT INTO billing_schema.subscription_invoices (tenant_id, subscription_id, invoice_no, amount, status, due_date, paid_at)
VALUES (pg_temp.k('firm'), pg_temp.k('subscription'), 'INV-2026-001', 49999, 'paid', '2026-04-10', '2026-04-05 11:00');
INSERT INTO billing_schema.subscription_history (tenant_id, subscription_id, change_type, after_value, note, changed_at)
VALUES (pg_temp.k('firm'), pg_temp.k('subscription'), 'created', '{"plan": "professional", "pan_capacity": 50, "expiry_date": "2027-03-31"}', 'Annual Professional plan', '2026-04-01 10:00');
INSERT INTO billing_schema.payments (tenant_id, invoice_id, amount, paid_on, mode, reference, recorded_by)
SELECT tenant_id, invoice_id, 49999, '2026-04-05', 'bank_transfer', 'NEFT-SAMPLE-0001', pg_temp.k('user:arjun') FROM billing_schema.subscription_invoices WHERE invoice_no = 'INV-2026-001';

-- ---------------------------------------------------------------- documents (records only; storage_bucket stays empty)
INSERT INTO document_schema.document_folders (folder_id, tenant_id, organization_id, parent_folder_id, name, path, created_by) VALUES
 (pg_temp.k('folder:sunrise'), pg_temp.k('firm'), pg_temp.k('client:sunrise'), NULL, 'Sunrise Textiles', '/sunrise', pg_temp.k('user:priya')),
 (pg_temp.k('folder:sunrise-gst'), pg_temp.k('firm'), pg_temp.k('client:sunrise'), pg_temp.k('folder:sunrise'), 'GST', '/sunrise/gst', pg_temp.k('user:priya')),
 (pg_temp.k('folder:firm'), pg_temp.k('firm'), NULL, NULL, 'Firm library', '/firm', pg_temp.k('user:arjun'));

INSERT INTO document_schema.documents (document_id, tenant_id, organization_id, branch_id, owner_scope, owner_user_id, module, document_category, document_type, document_code, document_name, file_name, original_file_name,
       file_path, file_extension, mime_type, file_size_bytes, financial_year, uploaded_by, uploaded_at, created_by, created_at, document_status, upload_status, is_locked)
SELECT pg_temp.k('doc:' || v.key), pg_temp.k('firm'), CASE WHEN v.org IS NOT NULL THEN pg_temp.k('client:' || v.org) END, CASE WHEN v.org IS NOT NULL THEN pg_temp.k('branch:' || v.org) END,
       v.scope, CASE WHEN v.scope = 'staff' THEN pg_temp.k('user:' || v.who) END, v.module, v.category, v.type, 'DOC-SAMPLE-' || lpad(row_number() OVER (ORDER BY v.at, v.key)::text, 3, '0'),
       v.name, 'v' || v.ver || '.' || v.ext, v.name || '.' || v.ext, 'sample/' || pg_temp.k('doc:' || v.key) || '/v' || v.ver || '.' || v.ext, v.ext,
       CASE v.ext WHEN 'pdf' THEN 'application/pdf' WHEN 'csv' THEN 'text/csv' WHEN 'fvu' THEN 'text/plain'
                  WHEN 'docx' THEN 'application/vnd.openxmlformats-officedocument.wordprocessingml.document' ELSE 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet' END,
       v.kb * 1024, v.fy, pg_temp.k('user:' || v.who), v.at::timestamptz, pg_temp.k('user:' || v.who), v.at::timestamptz, v.status, 'available', false
  FROM (VALUES
   ('gst-cert', 'client', 'sunrise', 'onboarding', 'certificate', 'GST', 'GST Registration Certificate', 'pdf', 310, NULL, 'rohan', '2026-01-18 11:00', 'verified', 1),
   ('tan-cert', 'client', 'sunrise', 'onboarding', 'certificate', 'TDS', 'TAN Allotment Letter', 'pdf', 180, NULL, 'rohan', '2026-01-18 11:10', 'verified', 1),
   ('audit-report', 'client', 'sunrise', 'general', 'document', 'Audit', 'Audit Report FY 2024-25', 'pdf', 3400, '2024-25', 'priya', '2026-01-20 10:00', 'verified', 1),
   ('form16', 'client', 'sunrise', 'general', 'document', 'TDS', 'Form 16 FY 2025-26', 'pdf', 890, '2025-26', 'rohan', '2026-06-10 10:00', 'verified', 2),
   ('gstr1-ack', 'client', 'sunrise', 'gst', 'acknowledgement', 'GST', 'GSTR-1 October 2026 Acknowledgement', 'pdf', 198, '2026-27', 'rohan', '2026-11-10 17:20', 'verified', 1),
   ('gstr3b-ack', 'client', 'sunrise', 'gst', 'acknowledgement', 'GST', 'GSTR-3B October 2026 Acknowledgement', 'pdf', 245, '2026-27', 'rohan', '2026-11-19 16:30', 'verified', 1),
   ('sales', 'client', 'sunrise', 'tasks', 'requested', 'GST', 'Sales Register November 2026', 'xlsx', 420, '2026-27', 'rahul', '2026-12-05 18:00', 'verified', 1),
   ('purchase', 'client', 'sunrise', 'tasks', 'requested', 'GST', 'Purchase Register November 2026', 'xlsx', 515, '2026-27', 'rahul', '2026-12-06 12:30', 'uploaded', 1),
   ('bank', 'client', 'sunrise', 'tasks', 'requested', 'Financials', 'Bank Statements April to November 2026', 'pdf', 1240, '2026-27', 'rahul', '2026-12-04 19:10', 'uploaded', 1),
   ('gst-import', 'client', 'sunrise', 'gst', 'import', 'GST', 'GSTR-1 import November 2026', 'xlsx', 388, '2026-27', 'rohan', '2026-12-08 15:00', 'uploaded', 1),
   ('books', 'client', 'sunrise', 'gst', 'reconciliation', 'GST', 'Purchase Books October 2026', 'xlsx', 402, '2026-27', 'rohan', '2026-11-15 10:00', 'uploaded', 1),
   ('gstr2b', 'client', 'sunrise', 'gst', 'reconciliation', 'GST', 'GSTR-2B October 2026', 'xlsx', 377, '2026-27', 'rohan', '2026-11-15 10:05', 'uploaded', 1),
   ('tds-books', 'client', 'sunrise', 'tds', 'reconciliation', 'TDS', 'TDS Ledger Q4 FY 2025-26', 'xlsx', 120, '2025-26', 'rohan', '2026-05-20 11:00', 'uploaded', 1),
   ('tds-ais', 'client', 'sunrise', 'tds', 'reconciliation', 'TDS', 'AIS Extract Q4 FY 2025-26', 'xlsx', 98, '2025-26', 'rohan', '2026-05-20 11:05', 'uploaded', 1),
   ('fvu', 'client', 'sunrise', 'tds', 'fvu', 'TDS', '26Q Q4 FY 2025-26', 'fvu', 24, '2025-26', 'rohan', '2026-05-28 14:00', 'uploaded', 1),
   ('tds-ack', 'client', 'sunrise', 'tds', 'acknowledgement', 'TDS', '26Q Q4 FY 2025-26 Acknowledgement', 'pdf', 150, '2025-26', 'rohan', '2026-05-29 16:00', 'verified', 1),
   ('wp-receivables', 'client', 'sunrise', 'audit', 'working_paper', 'Audit', 'Trade Receivables Schedule', 'xlsx', 260, '2026-27', 'rohan', '2026-12-03 13:00', 'uploaded', 1),
   ('notice-reply', 'client', 'redwood', 'notices', 'response', 'Notices', 'Reply to GST notice', 'docx', 85, '2025-26', 'karthik', '2026-02-10 12:00', 'uploaded', 1),
   ('summary', 'client', 'sunrise', 'general', 'document', 'GST', 'Compliance Summary November 2026', 'pdf', 210, '2026-27', 'priya', '2026-12-01 10:00', 'uploaded', 1),
   ('bs-balance', 'client', 'bluesky', 'general', 'document', 'Financials', 'Balance Sheet Q2 FY 2026-27', 'xlsx', 456, '2026-27', 'sneha', '2026-10-25 10:00', 'verified', 1),
   ('bs-challan', 'client', 'bluesky', 'tasks', 'requested', 'TDS', 'TDS Challans Q4 FY 2025-26', 'pdf', 330, '2025-26', 'ananya', '2026-12-09 11:40', 'uploaded', 1),
   ('bs-chat', 'client', 'bluesky', 'communication', 'attachment', 'TDS', 'Nimbus Staffing Invoice', 'pdf', 140, NULL, 'ananya', '2026-12-09 11:45', 'uploaded', 1),
   ('rw-llp', 'client', 'redwood', 'general', 'document', 'Legal', 'LLP Agreement', 'pdf', 1850, NULL, 'karthik', '2026-03-12 10:00', 'verified', 1),
   ('rw-ack', 'client', 'redwood', 'gst', 'acknowledgement', 'GST', 'GSTR-1 November 2026 Acknowledgement', 'pdf', 210, '2026-27', 'aditya', '2026-12-09 15:00', 'uploaded', 1),
   ('green-stock', 'client', 'green', 'audit', 'evidence', 'Audit', 'Godown Visit Memo', 'pdf', 300, '2025-26', 'pooja', '2026-07-02 17:00', 'uploaded', 1),
   ('import-file', 'firm', NULL, 'onboarding', 'bulk_import', 'General', 'Client import April 2026', 'csv', 12, NULL, 'priya', '2026-04-01 09:30', 'uploaded', 1),
   ('article-form', 'staff', NULL, 'staff', 'document', 'General', 'Articleship Form', 'pdf', 95, NULL, 'rohan', '2026-02-10 10:00', 'uploaded', 1)
  ) v(key, scope, org, module, category, type, name, ext, kb, fy, who, at, status, ver);

INSERT INTO document_schema.document_versions (tenant_id, document_id, version_number, file_name, file_path, file_size_bytes, change_summary, uploaded_by, uploaded_at, approval_status, upload_status, created_by)
SELECT d.tenant_id, d.document_id, n, d.original_file_name, regexp_replace(d.file_path, '/v\d+\.', '/v' || n || '.'), d.file_size_bytes, CASE WHEN n > 1 THEN 'Corrected copy' END, d.uploaded_by,
       d.uploaded_at - (regexp_replace(d.file_name, '\D', '', 'g')::int - n) * interval '2 days', 'not_required', 'available', d.uploaded_by
  FROM document_schema.documents d, LATERAL generate_series(1, regexp_replace(d.file_name, '\D', '', 'g')::int) n;

INSERT INTO document_schema.file_processing_jobs (tenant_id, document_id, job_type, processing_engine, job_status, queue_time, started_at, completed_at, processing_duration_seconds, records_extracted, retry_count)
SELECT pg_temp.k('firm'), pg_temp.k('doc:' || d), t, 'sample', 'completed', a::timestamptz, a::timestamptz + interval '2 seconds', a::timestamptz + interval '9 seconds', 7, n, 0
  FROM (VALUES ('gst-import', 'gst_import', '2026-12-08 15:01', 42), ('gstr2b', 'reconciliation_import', '2026-11-15 10:06', 4)) v(d, t, a, n);

INSERT INTO core_schema.organization_registrations (tenant_id, organization_id, branch_id, registration_type, registration_number, details, valid_from, document_id, created_by)
SELECT b.tenant_id, b.organization_id, b.branch_id, 'GST', b.gstin, '{"type": "regular"}'::jsonb, b.created_at::date, CASE WHEN b.branch_code = 'SUN-HO' THEN pg_temp.k('doc:gst-cert') END, (SELECT relationship_manager_id FROM core_schema.organizations x WHERE x.organization_id = b.organization_id) FROM core_schema.branches b
UNION ALL SELECT o.tenant_id, o.organization_id, pg_temp.k('branch:sunrise'), 'TAN', 'SRTS12345B', '{}', '2012-07-01'::date, pg_temp.k('doc:tan-cert'), pg_temp.k('user:priya') FROM core_schema.organizations o WHERE o.organization_id = pg_temp.k('client:sunrise')
UNION ALL SELECT o.tenant_id, o.organization_id, NULL, 'PAN', o.pan_number, '{}', o.incorporation_date, NULL, o.relationship_manager_id FROM core_schema.organizations o;

-- ---------------------------------------------------------------- tax masters
INSERT INTO compliance_schema.compliance_master (master_type, master_category, master_code, master_name, display_order, is_active) VALUES
 ('gst_return', 'monthly', 'GSTR-1', 'Outward supplies', 1, true), ('gst_return', 'monthly', 'GSTR-3B', 'Summary return', 2, true), ('gst_return', 'monthly', 'GSTR-7', 'Tax deducted at source', 3, true),
 ('gst_return', 'annual', 'GSTR-9', 'Annual return', 4, true), ('state', 'gst_state_code', '09', 'Uttar Pradesh', 1, true), ('state', 'gst_state_code', '24', 'Gujarat', 2, true),
 ('state', 'gst_state_code', '27', 'Maharashtra', 3, true), ('state', 'gst_state_code', '29', 'Karnataka', 4, true);

INSERT INTO compliance_schema.hsn_sac_master (code_type, code, description, gst_rate, cgst_rate, sgst_rate, igst_rate, cess_rate, reverse_charge_applicable, itc_eligible, goods_or_services, is_active)
SELECT t, c, d, r, r / 2, r / 2, r, 0, false, true, g, true
  FROM (VALUES ('HSN', '5208', 'Woven fabrics of cotton', 5.00, 'goods'), ('HSN', '6203', 'Men''s suits, jackets and trousers', 18.00, 'goods'), ('HSN', '3004', 'Medicaments for retail sale', 5.00, 'goods'),
               ('HSN', '8708', 'Parts of motor vehicles', 18.00, 'goods'), ('SAC', '998314', 'Information technology design and development', 18.00, 'services'),
               ('SAC', '995411', 'Construction of residential buildings', 18.00, 'services')) v(t, c, d, r, g);

INSERT INTO compliance_schema.tds_section_master (form_type, section_code, description, default_rate, threshold_amount, effective_from, effective_to) VALUES
 ('24Q', '192', 'Salary (slab rates apply)', 0, NULL, '2025-04-01', '2026-03-31'), ('26Q', '194C', 'Contractors', 2, 30000, '2025-04-01', '2026-03-31'),
 ('26Q', '194H', 'Commission or brokerage', 2, 20000, '2025-04-01', '2026-03-31'), ('26Q', '194I', 'Rent of land or building', 10, 50000, '2025-04-01', '2026-03-31'),
 ('26Q', '194J', 'Professional fees', 10, 50000, '2025-04-01', '2026-03-31'), ('27Q', '195', 'Payments to non-residents', 20, NULL, '2025-04-01', '2026-03-31'),
 ('27EQ', '206C', 'Tax collected at source: scrap', 1, NULL, '2025-04-01', '2026-03-31');

INSERT INTO compliance_schema.vendors (vendor_id, tenant_id, organization_id, branch_id, vendor_code, vendor_name, vendor_type, pan_number, gstin_number, city, state, payment_terms, risk_category, status, created_by)
SELECT pg_temp.k('vendor:' || v), pg_temp.k('firm'), pg_temp.k('client:' || c), pg_temp.k('branch:' || c), code, n, t, substr(g, 3, 10), g, ci, s, '30 days', 'low', 'active', pg_temp.article(c)
  FROM (VALUES ('transport', 'sunrise', 'VEN-001', 'Rama Transport Services', 'contractor', '24AAGFR4521K1Z8', 'Surat', 'Gujarat'), ('delta', 'sunrise', 'VEN-002', 'Delta Services LLP', 'professional', '24AAEFD7788L1ZV', 'Surat', 'Gujarat'),
               ('mehta', 'sunrise', 'VEN-003', 'Mehta Properties', 'landlord', '24AAJPM3344M1ZI', 'Surat', 'Gujarat'), ('cotton', 'sunrise', 'VEN-004', 'Rama Cotton Ltd', 'supplier', '24AAACR6677Q1ZN', 'Rajkot', 'Gujarat'),
               ('cloud', 'bluesky', 'VEN-005', 'Cloudline Hosting Pvt Ltd', 'professional', '29AAGCC1122R1ZE', 'Bengaluru', 'Karnataka'), ('nimbus', 'bluesky', 'VEN-006', 'Nimbus Staffing Pvt Ltd', 'contractor', '29AAHCN3345S1ZN', 'Bengaluru', 'Karnataka'),
               ('shakti', 'redwood', 'VEN-007', 'Shakti Contractors', 'contractor', '09ABCPS7789U1Z4', 'Noida', 'Uttar Pradesh'), ('swift', 'green', 'VEN-008', 'Swift Logistics', 'contractor', '09AAKFS5567T1ZX', 'Lucknow', 'Uttar Pradesh')) x(v, c, code, n, t, g, ci, s);

INSERT INTO compliance_schema.organization_filing_configurations (tenant_id, organization_id, branch_id, compliance_type, return_type, registration_type, filing_frequency, default_reviewer_user_id, default_approver_user_id, applicable_from, is_active)
SELECT pg_temp.k('firm'), b.organization_id, b.branch_id, 'GST', r, 'regular', f, (SELECT relationship_manager_id FROM core_schema.organizations x WHERE x.organization_id = b.organization_id), pg_temp.k('user:arjun'), '2026-04-01'::date, true
  FROM core_schema.branches b, (VALUES ('GSTR-1', 'monthly'), ('GSTR-3B', 'monthly')) v(r, f)
UNION ALL SELECT pg_temp.k('firm'), o.organization_id, pg_temp.k('branch:sunrise'), 'TDS', '26Q', 'deductor', 'quarterly', pg_temp.k('user:priya'), pg_temp.k('user:arjun'), '2025-04-01'::date, true
  FROM core_schema.organizations o WHERE o.organization_id = pg_temp.k('client:sunrise');

INSERT INTO compliance_schema.portal_credentials (tenant_id, organization_id, branch_id, portal_type, portal_username, encrypted_password, encryption_key_reference, otp_required, credential_status, remarks, is_active, created_by)
SELECT pg_temp.k('firm'), pg_temp.k('client:' || c), pg_temp.k('branch:' || c), t, 'sample_' || c, 'SAMPLE-NOT-A-REAL-SECRET', 'sample', true, 'unverified', 'Sample row: cannot be used to sign in anywhere', true, pg_temp.k('user:priya')
  FROM (VALUES ('sunrise', 'GST'), ('sunrise', 'TRACES'), ('bluesky', 'GST')) v(c, t);

-- ---------------------------------------------------------------- GST
INSERT INTO compliance_schema.gst_registrations (gst_registration_id, tenant_id, organization_id, branch_id, gstin_number, gst_registration_type, legal_name, trade_name, registration_date, gst_filing_frequency, return_types,
       e_invoicing_applicable, lut_applicable, export_applicable, reverse_charge_applicable, hsn_summary_required, is_sez_taxpayer, status, certificate_document_id, created_by)
SELECT pg_temp.k('gstreg:' || b.branch_code), b.tenant_id, b.organization_id, b.branch_id, b.gstin, 'regular', o.legal_name, o.trade_name, GREATEST(o.incorporation_date, '2017-07-01'), 'monthly', '["GSTR-1", "GSTR-3B", "GSTR-9"]',
       o.annual_turnover > 50000000, false, false, false, true, false, 'active', CASE WHEN b.branch_code = 'SUN-HO' THEN pg_temp.k('doc:gst-cert') END, o.relationship_manager_id
  FROM core_schema.branches b JOIN core_schema.organizations o ON o.organization_id = b.organization_id;

INSERT INTO compliance_schema.gst_filings (filing_id, tenant_id, gst_registration_id, return_type, financial_year, tax_period, due_date, filed_date, filing_status, acknowledgement_number, taxable_turnover, output_tax, input_tax_credit,
       net_tax_liability, late_fee, interest_amount, preparation_mode, import_document_id, acknowledgement_document_id, created_by)
SELECT pg_temp.k('filing:' || k), pg_temp.k('firm'), pg_temp.k('gstreg:' || reg), rt, fy, p, due::date, filed::date, st, arn, tt, ot, itc, net, 0, 0, pm, CASE WHEN imp IS NOT NULL THEN pg_temp.k('doc:' || imp) END,
       CASE WHEN ack IS NOT NULL THEN pg_temp.k('doc:' || ack) END, pg_temp.k('user:' || who)
  FROM (VALUES ('sun-r1-oct', 'SUN-HO', 'GSTR-1', '2026-27', 'October 2026', '2026-11-11', '2026-11-10', 'filed', 'SAMPLE-ARN-0001', 1220000.00, 87000.00, NULL::numeric, NULL::numeric, 'online', NULL, 'gstr1-ack', 'rohan'),
               ('sun-3b-oct', 'SUN-HO', 'GSTR-3B', '2026-27', 'October 2026', '2026-11-20', '2026-11-19', 'filed', 'SAMPLE-ARN-0002', 1220000, 87000, 48000, 39000, 'online', NULL, 'gstr3b-ack', 'rohan'),
               ('sun-r1-nov', 'SUN-HO', 'GSTR-1', '2026-27', 'November 2026', '2026-12-11', NULL, 'in_review', NULL, NULL, NULL, NULL, NULL, 'import', 'gst-import', NULL, 'rohan'),
               ('sun-r9', 'SUN-HO', 'GSTR-9', '2025-26', 'FY 2025-26', '2026-12-31', NULL, 'draft', NULL, 14200000, 994000, 612000, 382000, 'online', NULL, NULL, 'rohan'),
               ('blu-r1-nov', 'BLU-HO', 'GSTR-1', '2026-27', 'November 2026', '2026-12-11', NULL, 'draft', NULL, NULL, NULL, NULL, NULL, 'online', NULL, NULL, 'sneha'),
               ('blu-3b-nov', 'BLU-HO', 'GSTR-3B', '2026-27', 'November 2026', '2026-12-20', NULL, 'draft', NULL, NULL, NULL, NULL, NULL, 'online', NULL, NULL, 'sneha'),
               ('red-r1-nov', 'RED-HO', 'GSTR-1', '2026-27', 'November 2026', '2026-12-11', '2026-12-09', 'filed', 'SAMPLE-ARN-0003', 2500000, 450000, NULL, NULL, 'online', NULL, 'rw-ack', 'aditya'),
               ('red-r7-oct', 'RED-HO', 'GSTR-7', '2026-27', 'October 2026', '2026-11-10', '2026-11-09', 'filed', 'SAMPLE-ARN-0004', 500000, 10000, NULL, 10000, 'online', NULL, NULL, 'aditya'),
               ('grn-3b-oct', 'GRN-HO', 'GSTR-3B', '2026-27', 'October 2026', '2026-11-20', NULL, 'draft', NULL, NULL, NULL, NULL, NULL, 'online', NULL, NULL, 'pooja')
       ) v(k, reg, rt, fy, p, due, filed, st, arn, tt, ot, itc, net, pm, imp, ack, who);

-- GSTR-1 October 2026, Sunrise: the tables below add up to taxable 12,20,000 and tax 87,000
INSERT INTO compliance_schema.gst_return_b2b_invoices (filing_id, invoice_no, invoice_date, buyer_gstin, receiver_name, invoice_type, place_of_supply, rate, taxable_value, igst, cgst, sgst, invoice_value) VALUES
 (pg_temp.k('filing:sun-r1-oct'), 'ST/26-27/0101', '2026-10-05', '29AACCK5566N1ZU', 'Kaveri Garments Pvt Ltd', 'regular', '29', 5, 500000, 25000, 0, 0, 525000),
 (pg_temp.k('filing:sun-r1-oct'), 'ST/26-27/0102', '2026-10-12', '24AAACR6677Q1ZN', 'Rama Cotton Ltd', 'regular', '24', 5, 300000, 0, 7500, 7500, 315000),
 (pg_temp.k('filing:sun-r1-oct'), 'ST/26-27/0103', '2026-10-20', '27AADCD8899P1ZI', 'Deccan Apparel Pvt Ltd', 'regular', '27', 18, 200000, 36000, 0, 0, 236000),
 (pg_temp.k('filing:red-r1-nov'), 'RC/26-27/0031', '2026-11-18', '09AAACN1357W1ZO', 'Nova Housing Ltd', 'regular', '09', 18, 2500000, 0, 225000, 225000, 2950000);
INSERT INTO compliance_schema.gst_return_b2cl_invoices (filing_id, invoice_no, invoice_date, invoice_value, place_of_supply, rate, taxable_value, igst)
VALUES (pg_temp.k('filing:sun-r1-oct'), 'ST/26-27/0104', '2026-10-22', 157500, '27', 5, 150000, 7500);
INSERT INTO compliance_schema.gst_return_b2cs_items (filing_id, state_code, supply_type, rate, taxable_value, igst, cgst, sgst) VALUES
 (pg_temp.k('filing:sun-r1-oct'), '24', 'intra', 5, 80000, 0, 2000, 2000), (pg_temp.k('filing:sun-r1-oct'), '09', 'inter', 5, 20000, 1000, 0, 0);
INSERT INTO compliance_schema.gst_return_credit_debit_notes (filing_id, is_registered, buyer_gstin, receiver_name, ur_type, note_no, note_date, note_type, note_value, place_of_supply, rate, taxable_value, igst) VALUES
 (pg_temp.k('filing:sun-r1-oct'), true, '29AACCK5566N1ZU', 'Kaveri Garments Pvt Ltd', NULL, 'CN/26-27/0007', '2026-10-28', 'credit', 21000, '29', 5, 20000, 1000),
 (pg_temp.k('filing:sun-r1-oct'), false, NULL, NULL, 'B2CL', 'CN/26-27/0008', '2026-10-29', 'credit', 10500, '27', 5, 10000, 500);
INSERT INTO compliance_schema.gst_return_exempt_supplies (filing_id, description, nature, inter_state_value, intra_state_value)
VALUES (pg_temp.k('filing:sun-r1-oct'), 'Exempted supplies to unregistered persons', 'exempted', 0, 40000);
INSERT INTO compliance_schema.gst_return_hsn_summary (filing_id, hsn_code, description, uom, total_qty, rate, taxable_value, igst, cgst, sgst, total_value) VALUES
 (pg_temp.k('filing:sun-r1-oct'), '5208', 'Woven fabrics of cotton', 'MTR', 10200, 5, 1020000, 32000, 9500, 9500, 1071000),
 (pg_temp.k('filing:sun-r1-oct'), '6203', 'Men''s suits, jackets and trousers', 'PCS', 80, 18, 200000, 36000, 0, 0, 236000),
 (pg_temp.k('filing:red-r1-nov'), '995411', 'Construction services', 'NA', 0, 18, 2500000, 0, 225000, 225000, 2950000);
INSERT INTO compliance_schema.gst_return_documents_issued (filing_id, nature_of_document, sr_no_from, sr_no_to, total_issued, cancelled) VALUES
 (pg_temp.k('filing:sun-r1-oct'), 'Invoices for outward supply', 'ST/26-27/0101', 'ST/26-27/0110', 10, 1), (pg_temp.k('filing:sun-r1-oct'), 'Credit note', 'CN/26-27/0007', 'CN/26-27/0008', 2, 0);
INSERT INTO compliance_schema.gst_return_3b_entries (filing_id, section_code, line_label, line_order, taxable_value, igst, cgst, sgst, cess, inter_state_value, intra_state_value, tax_payable, itc_paid, cash_paid, additional_cash_required) VALUES
 (pg_temp.k('filing:sun-3b-oct'), '3.1', '(a) Outward taxable supplies', 1, 1220000, 68000, 9500, 9500, 0, NULL, NULL, NULL, NULL, NULL, NULL),
 (pg_temp.k('filing:sun-3b-oct'), '3.1', '(c) Other outward supplies (nil rated, exempted)', 2, 40000, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL, NULL),
 (pg_temp.k('filing:sun-3b-oct'), '4', '(A)(5) All other ITC', 1, NULL, 20000, 14000, 14000, 0, NULL, NULL, NULL, NULL, NULL, NULL),
 (pg_temp.k('filing:sun-3b-oct'), '5', 'Exempt, nil rated inward supplies', 1, NULL, NULL, NULL, NULL, NULL, 0, 15000, NULL, NULL, NULL, NULL),
 (pg_temp.k('filing:sun-3b-oct'), '6.1', 'Integrated tax', 1, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 68000, 29000, 39000, 0),
 (pg_temp.k('filing:sun-3b-oct'), '6.1', 'Central tax', 2, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 9500, 9500, 0, 0),
 (pg_temp.k('filing:sun-3b-oct'), '6.1', 'State/UT tax', 3, NULL, NULL, NULL, NULL, NULL, NULL, NULL, 9500, 9500, 0, 0);
INSERT INTO compliance_schema.gst_challans (filing_id, challan_no, bsr_code, deposit_date, amount, mode) VALUES (pg_temp.k('filing:sun-3b-oct'), '26112400000001', '0000001', '2026-11-19', 39000, 'online');
INSERT INTO compliance_schema.gst_return_annual_entries (filing_id, particulars, line_order, books_value, returns_value) VALUES
 (pg_temp.k('filing:sun-r9'), 'Turnover', 1, 14200000, 14200000), (pg_temp.k('filing:sun-r9'), 'Output tax', 2, 994000, 994000), (pg_temp.k('filing:sun-r9'), 'Input tax credit', 3, 615000, 612000);
INSERT INTO compliance_schema.gst_tds_challans (filing_id, deductor_gstin, deductee_gstin, gross_value, tds_amount, challan_date)
VALUES (pg_temp.k('filing:red-r7-oct'), '09AAEFR1234F1ZH', '09ABCPS7789U1Z4', 500000, 10000, '2026-11-09');

-- ---------------------------------------------------------------- TDS (FY 2025-26 returns)
INSERT INTO compliance_schema.tds_configurations (tds_configuration_id, tenant_id, organization_id, branch_id, tan_number, tan_registration_date, salary_tds_applicable, vendor_tds_applicable, contractor_tds_applicable,
       tds_filing_frequency, payroll_integration, rule_configuration, last_filing_date, status, certificate_document_id)
SELECT pg_temp.k('tdsconf:' || c), pg_temp.k('firm'), pg_temp.k('client:' || c), pg_temp.k('branch:' || c), tan, d::date, c = 'sunrise', true, true, 'quarterly', false, '{}', l::date, 'active', CASE WHEN c = 'sunrise' THEN pg_temp.k('doc:tan-cert') END
  FROM (VALUES ('sunrise', 'SRTS12345B', '2012-07-01', '2026-05-29'), ('bluesky', 'BLRB23456C', '2016-10-01', '2026-01-30'), ('green', 'LKNG34567D', '2015-01-10', '2026-01-28'), ('redwood', 'MRTR45678E', '2018-06-01', '2026-01-29')) v(c, tan, d, l);

INSERT INTO compliance_schema.tds_returns (tds_return_id, tenant_id, organization_id, branch_id, tan, form_type, quarter, financial_year, status, filing_date, ack_no, assigned_to, tds_configuration_id, fvu_document_id, acknowledgement_document_id)
SELECT pg_temp.k('tdsret:' || k), c.tenant_id, c.organization_id, c.branch_id, c.tan_number, f, q, '2025-26', s, d::date, a, pg_temp.k('user:' || w), c.tds_configuration_id, CASE WHEN k = 'sun-26q' THEN pg_temp.k('doc:fvu') END, CASE WHEN k = 'sun-26q' THEN pg_temp.k('doc:tds-ack') END
  FROM (VALUES ('sun-26q', 'sunrise', '26Q', 'Q4', 'filed', '2026-05-29', 'SAMPLE-ACK-001', 'rohan'), ('sun-24q', 'sunrise', '24Q', 'Q4', 'filed', '2026-05-30', 'SAMPLE-ACK-002', 'rohan'),
               ('blu-26q', 'bluesky', '26Q', 'Q4', 'in_review', NULL, NULL, 'sneha'), ('grn-26q', 'green', '26Q', 'Q4', 'draft', NULL, NULL, 'pooja'), ('red-26q', 'redwood', '26Q', 'Q3', 'filed', '2026-01-29', 'SAMPLE-ACK-003', 'aditya')) v(k, org, f, q, s, d, a, w)
  JOIN compliance_schema.tds_configurations c ON c.tds_configuration_id = pg_temp.k('tdsconf:' || v.org);

INSERT INTO compliance_schema.tds_challans (tds_challan_id, tds_return_id, bsr_code, challan_date, challan_no, deposit_amount, tds_amount, interest, late_fee, payment_mode, minor_head)
SELECT pg_temp.k('tdsch:' || k), pg_temp.k('tdsret:' || r), '0000001', d::date, n, a, a, 0, 0, 'online', '200'
  FROM (VALUES ('sun-jan', 'sun-26q', '2026-02-06', '00121', 2000), ('sun-feb', 'sun-26q', '2026-03-06', '00145', 15000), ('sun-mar', 'sun-26q', '2026-04-28', '00188', 20000), ('sun-sal', 'sun-24q', '2026-04-28', '00189', 70000),
               ('blu-feb', 'blu-26q', '2026-03-06', '00301', 5000), ('blu-mar', 'blu-26q', '2026-04-29', '00322', 6000), ('grn-mar', 'grn-26q', '2026-04-30', '00410', 1200), ('red-nov', 'red-26q', '2025-12-06', '00501', 5000)) v(k, r, d, n, a);

INSERT INTO compliance_schema.tds_transactions (tenant_id, organization_id, branch_id, vendor_id, tds_configuration_id, transaction_date, voucher_number, invoice_number, section_code, transaction_amount, threshold_amount, taxable_amount, tds_rate, tds_amount,
       payment_date, challan_number, filing_status, created_by)
SELECT v.tenant_id, v.organization_id, v.branch_id, v.vendor_id, c.tds_configuration_id, x.d::date, x.vn, x.inv, x.s, x.a, m.threshold_amount, x.a, x.r, x.t, x.d::date, x.ch, x.st, pg_temp.k('user:' || x.w)
  FROM (VALUES ('transport', '2026-01-15', 'PV-0115', 'RT-771', '194C', 100000.00, 2.00, 2000.00, '00121', 'filed', 'rohan'), ('delta', '2026-02-10', 'PV-0162', 'DS-204', '194J', 150000, 10, 15000, '00145', 'filed', 'rohan'),
               ('mehta', '2026-03-05', 'PV-0201', 'MP-03', '194I', 200000, 10, 20000, '00188', 'filed', 'rohan'), ('cloud', '2026-02-18', 'PV-0090', 'CH-118', '194J', 50000, 10, 5000, '00301', 'in_review', 'sneha'),
               ('nimbus', '2026-03-20', 'PV-0104', 'NS-052', '194C', 300000, 2, 6000, '00322', 'in_review', 'sneha'), ('swift', '2026-03-12', 'PV-0310', 'SL-019', '194C', 60000, 2, 1200, '00410', 'draft', 'pooja'),
               ('shakti', '2025-11-22', 'PV-0420', 'SC-088', '194C', 500000, 1, 5000, '00501', 'filed', 'aditya')) x(v, d, vn, inv, s, a, r, t, ch, st, w)
  JOIN compliance_schema.vendors v ON v.vendor_id = pg_temp.k('vendor:' || x.v)
  JOIN compliance_schema.tds_configurations c ON c.organization_id = v.organization_id
  JOIN compliance_schema.tds_section_master m ON m.form_type = '26Q' AND m.section_code = x.s;

-- One line per payment above, linked to the challan it was paid with, plus two salary lines
INSERT INTO compliance_schema.tds_deductee_details (tds_return_id, tds_challan_id, deductee_name, pan, amount_paid, tds_deducted, tds_rate, section_code)
SELECT r.tds_return_id, ch.tds_challan_id, v.vendor_name, v.pan_number, t.transaction_amount, t.tds_amount, t.tds_rate, t.section_code
  FROM compliance_schema.tds_transactions t JOIN compliance_schema.vendors v ON v.vendor_id = t.vendor_id
  JOIN compliance_schema.tds_returns r ON r.organization_id = t.organization_id AND r.form_type = '26Q'
  JOIN compliance_schema.tds_challans ch ON ch.tds_return_id = r.tds_return_id AND ch.challan_no = t.challan_number
UNION ALL SELECT pg_temp.k('tdsret:sun-24q'), pg_temp.k('tdsch:sun-sal'), n, p, a, t, NULL, '192' FROM (VALUES ('Kiran Shah', 'ABCPS6666F', 450000.00, 52000.00), ('Neha Joshi', 'ABCPJ7777G', 300000, 18000)) e(n, p, a, t);

-- ---------------------------------------------------------------- reconciliations
INSERT INTO compliance_schema.reconciliation_runs (run_id, tenant_id, organization_id, branch_id, module, recon_type, financial_year, period_from, period_to, source_document_id_a, source_document_id_b, status, created_by) VALUES
 (pg_temp.k('recon:gst'), pg_temp.k('firm'), pg_temp.k('client:sunrise'), pg_temp.k('branch:sunrise'), 'gst', 'books_vs_2b', '2026-27', 'October 2026', 'October 2026', pg_temp.k('doc:books'), pg_temp.k('doc:gstr2b'), 'completed', pg_temp.k('user:rohan')),
 (pg_temp.k('recon:tds'), pg_temp.k('firm'), pg_temp.k('client:sunrise'), pg_temp.k('branch:sunrise'), 'tds', 'books_vs_ais', '2025-26', 'Q4', 'Q4', pg_temp.k('doc:tds-books'), pg_temp.k('doc:tds-ais'), 'completed', pg_temp.k('user:rohan'));
INSERT INTO compliance_schema.gst_reconciliation_items (run_id, invoice_no, invoice_date, gstin, party_name, books_amount, portal_amount, match_status, remarks)
SELECT pg_temp.k('recon:gst'), i, d::date, v.gstin_number, v.vendor_name, b, p, s, r
  FROM (VALUES ('cotton', 'RCL/2201', '2026-10-08', 45000.00, 45000.00, 'matched', NULL), ('delta', 'DS-311', '2026-10-14', 45000, 42000, 'mismatched', 'Ask vendor to amend GSTR-1'), ('transport', 'RT-902', '2026-10-21', 12500, NULL, 'missing', 'Not in GSTR-2B')) x(k, i, d, b, p, s, r)
  JOIN compliance_schema.vendors v ON v.vendor_id = pg_temp.k('vendor:' || x.k);
INSERT INTO compliance_schema.tds_reconciliation_items (run_id, voucher_no, voucher_date, pan, party_name, amount_paid, tds_books, tds_challan, tds_ais, match_status, remarks)
SELECT pg_temp.k('recon:tds'), t.voucher_number, t.transaction_date, v.pan_number, v.vendor_name, t.transaction_amount, t.tds_amount, t.tds_amount, CASE WHEN t.section_code = '194I' THEN 18000 ELSE t.tds_amount END,
       CASE WHEN t.section_code = '194I' THEN 'mismatched' ELSE 'matched' END, CASE WHEN t.section_code = '194I' THEN 'AIS shows a lower amount' END
  FROM compliance_schema.tds_transactions t JOIN compliance_schema.vendors v ON v.vendor_id = t.vendor_id WHERE t.organization_id = pg_temp.k('client:sunrise');

-- ---------------------------------------------------------------- audits
INSERT INTO audit_schema.audit_templates (template_id, tenant_id, template_code, template_name, audit_type, description, clause_structure, is_system) VALUES
 (pg_temp.k('atpl:statutory'), pg_temp.k('firm'), 'TPL-STAT', 'Statutory audit programme', 'statutory', 'Companies Act audit', '[{"number": "SA-505", "area": "Trade Receivables"}, {"number": "SA-550", "area": "Related Party"}]', false),
 (pg_temp.k('atpl:tax'), pg_temp.k('firm'), 'TPL-3CD', 'Tax audit (Form 3CD)', 'tax', 'Section 44AB audit', '[{"number": "14", "area": "Inventory"}, {"number": "34", "area": "TDS"}]', false);

INSERT INTO audit_schema.audit_engagements (audit_engagement_id, tenant_id, organization_id, branch_id, engagement_id, audit_code, audit_name, audit_type, financial_year, audit_period_from, audit_period_to, internal_audit_required, statutory_audit_required,
       tax_audit_required, concurrent_audit_required, assigned_partner_id, assigned_manager_id, assigned_auditor_id, risk_level, risk_score, audit_status, completion_percentage, review_status, reviewed_by, reviewed_at, start_date, target_completion_date,
       actual_completion_date, materiality_overall, materiality_performance, materiality_trivial, created_by)
SELECT pg_temp.k('audit:' || k), e.tenant_id, e.organization_id, e.branch_id, e.engagement_id, code, e.engagement_name, t, e.financial_year, (left(e.financial_year, 4) || '-04-01')::date, ((left(e.financial_year, 4)::int + 1) || '-03-31')::date,
       t = 'internal', t = 'statutory', t = 'tax', false, pg_temp.k('user:arjun'), pg_temp.ca(k), pg_temp.k('user:' || w), rl, rs, st, pct, rv, CASE WHEN rv = 'approved' THEN pg_temp.k('user:arjun') END, CASE WHEN rv = 'approved' THEN '2026-09-24 12:00'::timestamptz END,
       e.start_date, e.end_date, CASE WHEN st = 'completed' THEN '2026-09-25'::date END, m, m * 0.75, m * 0.05, pg_temp.ca(k)
  FROM (VALUES ('sunrise', 'sunrise-audit', 'AUD-2627-001', 'statutory', 'rohan', 'medium', 9.00, 'in_progress', 45.00, 'in_review', 1420000.00), ('green', 'green-audit', 'AUD-2526-002', 'tax', 'pooja', 'high', 16, 'in_progress', 40, 'pending', 1210000),
               ('bluesky', 'bluesky-audit', 'AUD-2627-003', 'internal', 'sneha', 'low', 4, 'planning', 10, 'pending', 680000), ('redwood', 'redwood-audit', 'AUD-2526-004', 'statutory', 'aditya', 'low', 4, 'completed', 100, 'approved', 960000)) v(k, eng, code, t, w, rl, rs, st, pct, rv, m)
  JOIN core_schema.engagements e ON e.engagement_id = pg_temp.k('engagement:' || v.eng);

INSERT INTO audit_schema.audit_stages (stage_id, audit_engagement_id, stage_name, stage_order, status, completed_by, completed_at)
SELECT pg_temp.k('stage:' || a || ':' || o), pg_temp.k('audit:' || a), n, o, CASE WHEN o < cur THEN 'completed' WHEN o = cur THEN 'in_progress' ELSE 'not_started' END,
       CASE WHEN o < cur THEN pg_temp.ca(a) END, CASE WHEN o < cur THEN d::timestamptz + o * interval '10 days' END
  FROM (VALUES ('sunrise', 3, '2026-11-01'), ('green', 3, '2026-06-10'), ('bluesky', 1, '2026-12-01'), ('redwood', 7, '2026-05-01')) v(a, cur, d),
       (VALUES (1, 'Planning'), (2, 'Risk Assessment'), (3, 'Working Papers'), (4, 'Observations'), (5, 'Reporting'), (6, 'Final Sign-off')) s(o, n);

INSERT INTO audit_schema.audit_clauses (clause_id, tenant_id, audit_engagement_id, clause_number, clause_title, audit_area, risk_category, mandatory_flag, expected_evidence, assigned_to, due_date, clause_status, completion_percentage)
SELECT pg_temp.k('clause:' || k), pg_temp.k('firm'), pg_temp.k('audit:' || a), n, t, ar, r, true, e, pg_temp.k('user:' || w), d::date, s, p
  FROM (VALUES ('receivables', 'sunrise', 'SA-505', 'External confirmations: trade receivables', 'Trade Receivables', 'high', 'Balance confirmations, ageing', 'rohan', '2026-12-20', 'in_progress', 60.00),
               ('related', 'sunrise', 'SA-550', 'Related party transactions', 'Related Party', 'medium', 'Register of contracts', 'rohan', '2027-01-10', 'pending', 0),
               ('stock', 'green', '14', 'Method of valuation of closing stock', 'Inventory', 'high', 'Stock statement', 'pooja', '2026-10-20', 'in_progress', 50),
               ('tds', 'green', '34', 'TDS / TCS compliance', 'TDS', 'medium', 'TDS returns and challans', 'pooja', '2026-10-25', 'in_progress', 70),
               ('access', 'bluesky', 'IA-01', 'User access controls', 'IT Controls', 'low', 'Access list', 'sneha', '2027-01-31', 'pending', 0),
               ('revenue', 'redwood', 'SA-500', 'Revenue from works contracts', 'Revenue', 'medium', 'Contracts and bills', 'aditya', '2026-08-31', 'completed', 100)) v(k, a, n, t, ar, r, e, w, d, s, p);

INSERT INTO audit_schema.audit_clause_responses (tenant_id, organization_id, audit_engagement_id, clause_id, response_data, response_status, review_comments, reviewed_by, reviewed_at, evidence_count, risk_level, is_exception, created_by)
SELECT c.tenant_id, a.organization_id, a.audit_engagement_id, c.clause_id, v.j::jsonb, v.s, v.rc, CASE WHEN v.s = 'approved' THEN a.assigned_manager_id END, CASE WHEN v.s = 'approved' THEN '2026-09-10 11:00'::timestamptz END, v.n, v.r, v.x, c.assigned_to
  FROM (VALUES ('receivables', '{"confirmations_sent": 20, "received": 14}', 'draft', NULL, 1, 'high', true), ('stock', '{"method": "FIFO", "count_done": false}', 'draft', NULL, 1, 'high', true),
               ('revenue', '{"sample_size": 25, "exceptions": 0}', 'approved', 'No issues', 0, 'low', false)) v(k, j, s, rc, n, r, x)
  JOIN audit_schema.audit_clauses c ON c.clause_id = pg_temp.k('clause:' || v.k) JOIN audit_schema.audit_engagements a ON a.audit_engagement_id = c.audit_engagement_id;

INSERT INTO audit_schema.audit_observations (observation_id, tenant_id, audit_engagement_id, clause_id, observation_number, observation_title, observation_description, observation_type, severity, risk_rating, recommendation, management_response, target_resolution_date,
       actual_resolution_date, status, assigned_to, created_by, created_at, audit_area)
SELECT pg_temp.k('obs:' || k), c.tenant_id, c.audit_engagement_id, c.clause_id, n, t, d, 'finding', s, s, r, m, td::date, ad::date, st, c.assigned_to, c.assigned_to, at::timestamptz, c.audit_area
  FROM (VALUES ('receivables', 'receivables', 'OBS-2026-001', 'Old receivables not provided for', 'Receivables of 34.2 lakh are older than 180 days and have no provision.', 'high', 'Create a provision using the expected credit loss model.', 'Will be reviewed with the Q3 accounts.', '2027-01-15', NULL, 'open', '2026-12-03 13:30'),
               ('related', 'related', 'OBS-2026-002', 'Related party disclosure incomplete', 'Payments of 8.5 lakh to a director-owned firm are not in the register.', 'medium', 'Update the register and the notes to accounts.', NULL, '2027-01-31', NULL, 'open', '2026-12-04 10:00'),
               ('stock', 'stock', 'OBS-2026-003', 'No physical stock count at year end', 'Management relied on book records only.', 'critical', 'Count the stock and reconcile it with the books.', NULL, '2026-12-20', NULL, 'open', '2026-07-02 17:30'),
               ('revenue', 'revenue', 'OBS-2026-004', 'Two bills posted in the wrong month', 'March bills were posted in April.', 'low', 'Pass a correction entry.', 'Corrected.', '2026-09-01', '2026-08-28', 'resolved', '2026-08-10 12:00')) v(k, ck, n, t, d, s, r, m, td, ad, st, at)
  JOIN audit_schema.audit_clauses c ON c.clause_id = pg_temp.k('clause:' || v.ck);

INSERT INTO audit_schema.audit_evidence (tenant_id, audit_engagement_id, clause_id, observation_id, document_id, evidence_type, evidence_title, file_name, file_size, uploaded_by, uploaded_at, verified_by, verified_at, verification_status)
SELECT o.tenant_id, o.audit_engagement_id, o.clause_id, o.observation_id, d.document_id, 'document', d.document_name, d.original_file_name, d.file_size_bytes, d.uploaded_by, d.uploaded_at, (SELECT relationship_manager_id FROM core_schema.organizations x WHERE x.organization_id = d.organization_id), d.uploaded_at + interval '1 day', 'verified'
  FROM (VALUES ('receivables', 'wp-receivables'), ('stock', 'green-stock')) v(o, d) JOIN audit_schema.audit_observations o ON o.observation_id = pg_temp.k('obs:' || v.o) JOIN document_schema.documents d ON d.document_id = pg_temp.k('doc:' || v.d);

INSERT INTO audit_schema.audit_working_papers (audit_engagement_id, stage_id, paper_ref, title, description, prepared_by, reviewed_by, status, document_id) VALUES
 (pg_temp.k('audit:sunrise'), pg_temp.k('stage:sunrise:3'), 'WP-01', 'Trade Receivables Schedule', 'Ageing and confirmations', pg_temp.k('user:rohan'), pg_temp.k('user:priya'), 'in_review', pg_temp.k('doc:wp-receivables')),
 (pg_temp.k('audit:sunrise'), pg_temp.k('stage:sunrise:3'), 'WP-02', 'Cash & Bank Verification', NULL, pg_temp.k('user:rohan'), NULL, 'draft', NULL),
 (pg_temp.k('audit:redwood'), pg_temp.k('stage:redwood:3'), 'WP-01', 'Revenue Testing', NULL, pg_temp.k('user:aditya'), pg_temp.k('user:karthik'), 'completed', NULL);
INSERT INTO audit_schema.audit_risk_assessments (audit_engagement_id, area, inherent_risk, control_risk, detection_risk, overall_risk, likelihood, impact, risk_score) VALUES
 (pg_temp.k('audit:sunrise'), 'Trade Receivables', 'high', 'medium', 'low', 'high', 3, 4, 12), (pg_temp.k('audit:sunrise'), 'Cash', 'medium', 'low', 'low', 'low', 2, 2, 4),
 (pg_temp.k('audit:green'), 'Inventory', 'high', 'high', 'medium', 'critical', 4, 5, 20), (pg_temp.k('audit:redwood'), 'Revenue', 'medium', 'medium', 'low', 'medium', 2, 4, 8);
INSERT INTO audit_schema.audit_questionnaires (questionnaire_id, audit_engagement_id, section, question_text, question_type) VALUES
 (pg_temp.k('question:1'), pg_temp.k('audit:sunrise'), 'General', 'Is there a written internal control policy?', 'yes_no'), (pg_temp.k('question:2'), pg_temp.k('audit:sunrise'), 'Cash', 'What is the daily cash limit?', 'text'),
 (pg_temp.k('question:3'), pg_temp.k('audit:green'), 'Inventory', 'Was stock counted at year end?', 'yes_no_na');
INSERT INTO audit_schema.audit_questionnaire_responses (questionnaire_id, audit_engagement_id, response_value, responded_by, responded_at)
SELECT q.questionnaire_id, q.audit_engagement_id, v.a, pg_temp.k('user:' || v.w), v.d::timestamptz FROM (VALUES (1, 'yes', 'rohan', '2026-11-12'), (2, 'Rs. 50,000', 'rohan', '2026-11-12'), (3, 'no', 'pooja', '2026-07-01')) v(n, a, w, d)
  JOIN audit_schema.audit_questionnaires q ON q.questionnaire_id = pg_temp.k('question:' || v.n);
INSERT INTO audit_schema.audit_sign_offs (audit_engagement_id, signed_by, sign_off_level, signed_at, comments) VALUES
 (pg_temp.k('audit:redwood'), pg_temp.k('user:karthik'), 'manager', '2026-09-23 17:00', 'Reviewed'), (pg_temp.k('audit:redwood'), pg_temp.k('user:arjun'), 'partner', '2026-09-25 12:00', 'Approved');
INSERT INTO audit_schema.custom_audit_clauses (custom_clause_id, tenant_id, organization_id, branch_id, audit_type, financial_year, clause_code, clause_title, audit_area, risk_category, mandatory_flag, expected_evidence, clause_order, status, created_by)
VALUES (pg_temp.k('cclause:1'), pg_temp.k('firm'), pg_temp.k('client:sunrise'), pg_temp.k('branch:sunrise'), 'statutory', '2026-27', 'CUST-001', 'Yarn wastage review', 'Inventory', 'medium', false, 'Wastage report', 1, 'active', pg_temp.k('user:priya'));
INSERT INTO audit_schema.organization_clause_configurations (tenant_id, organization_id, branch_id, template_id, audit_type, financial_year, enabled_clauses, disabled_clauses, custom_clauses, configuration_version, is_active, created_by)
VALUES (pg_temp.k('firm'), pg_temp.k('client:sunrise'), pg_temp.k('branch:sunrise'), pg_temp.k('atpl:statutory'), 'statutory', '2026-27', '["SA-505", "SA-550"]', '[]', '["CUST-001"]', 1, true, pg_temp.k('user:priya'));

-- ---------------------------------------------------------------- tasks
INSERT INTO workflow_schema.tasks (task_id, tenant_id, organization_id, branch_id, audit_engagement_id, task_code, task_title, task_description, task_type, priority, assigned_to, assigned_by, assigned_at, start_date, due_date, completed_date, completed_at,
       escalation_required, status, completion_percentage, created_by, created_at, is_active)
SELECT pg_temp.k('task:' || k), pg_temp.k('firm'), pg_temp.k('client:' || c), pg_temp.k('branch:' || c), CASE WHEN a IS NOT NULL THEN pg_temp.k('audit:' || a) END, code, t, d, ty, p, pg_temp.k('user:' || w), pg_temp.ca(c), cr::timestamptz, cr::date, due::date,
       fin::date, fin::timestamptz, esc, s, pct, pg_temp.ca(c), cr::timestamptz, true
  FROM (VALUES ('sun-gstr1', 'sunrise', NULL, 'TSK-2612-001', 'GSTR-1 Filing: November 2026', 'Monthly return of outward supplies', 'gst', 'high', 'rohan', '2026-12-01 10:00', '2026-12-11', NULL, false, 'in_progress', 60.00),
               ('blu-3b', 'bluesky', NULL, 'TSK-2612-002', 'GSTR-3B Filing: November 2026', 'Monthly summary return', 'gst', 'medium', 'sneha', '2026-12-01 10:05', '2026-12-20', NULL, false, 'todo', 0),
               ('sun-audit', 'sunrise', 'sunrise', 'TSK-2611-003', 'Interim Statutory Audit FY 2026-27', 'Companies Act audit, interim stage', 'audit', 'high', 'rohan', '2026-11-01 10:00', '2027-01-15', NULL, false, 'in_review', 45),
               ('red-gstr1', 'redwood', NULL, 'TSK-2612-004', 'GSTR-1 Filing: November 2026', 'Monthly return of outward supplies', 'gst', 'medium', 'aditya', '2026-12-01 10:10', '2026-12-11', '2026-12-09 15:00', false, 'done', 100),
               ('grn-audit', 'green', 'green', 'TSK-2606-006', 'Tax Audit FY 2025-26', 'Section 44AB tax audit report', 'audit', 'high', 'pooja', '2026-06-10 10:00', '2026-10-31', NULL, true, 'in_progress', 40),
               ('blu-tds', 'bluesky', NULL, 'TSK-2612-007', 'TDS Return 26Q: Q4 FY 2025-26', 'Late return; challans received from client', 'tds', 'high', 'sneha', '2026-12-02 11:00', '2026-12-15', NULL, false, 'in_review', 80)) v(k, c, a, code, t, d, ty, p, w, cr, due, fin, esc, s, pct);
UPDATE workflow_schema.tasks SET escalation_level = 1, escalated_to = pg_temp.k('user:arjun'), escalated_at = '2026-11-02 10:00' WHERE escalation_required;

INSERT INTO workflow_schema.task_assignees (task_id, user_id, is_lead, assigned_by, assigned_at) SELECT task_id, assigned_to, true, assigned_by, assigned_at FROM workflow_schema.tasks;
INSERT INTO workflow_schema.task_assignees (task_id, user_id, is_lead, assigned_by, assigned_at) VALUES (pg_temp.k('task:sun-audit'), pg_temp.k('user:sneha'), false, pg_temp.k('user:priya'), '2026-11-05 10:00');
INSERT INTO workflow_schema.task_status_history (task_id, from_status, to_status, changed_by, changed_at)
SELECT pg_temp.k('task:' || k), f, t, pg_temp.k('user:' || w), d::timestamptz
  FROM (VALUES ('sun-gstr1', 'todo', 'in_progress', 'rohan', '2026-12-03 10:00'), ('red-gstr1', 'todo', 'in_progress', 'aditya', '2026-12-05 10:00'), ('red-gstr1', 'in_progress', 'done', 'aditya', '2026-12-09 15:00'), ('sun-audit', 'todo', 'in_progress', 'rohan', '2026-11-05 10:00'),
               ('sun-audit', 'in_progress', 'in_review', 'rohan', '2026-12-03 14:00'), ('grn-audit', 'todo', 'in_progress', 'pooja', '2026-06-20 10:00'), ('blu-tds', 'todo', 'in_review', 'sneha', '2026-12-09 16:00')) v(k, f, t, w, d);
INSERT INTO workflow_schema.task_reminders (task_id, user_id, remind_at, note, is_sent) VALUES
 (pg_temp.k('task:blu-3b'), pg_temp.k('user:sneha'), '2026-12-17 10:00', 'Three days left', false), (pg_temp.k('task:sun-gstr1'), pg_temp.k('user:rohan'), '2026-12-10 09:00', 'Due tomorrow', true);
INSERT INTO workflow_schema.task_extension_requests (request_id, task_id, requested_by, original_due_date, proposed_due_date, reason, status)
VALUES (pg_temp.k('extension'), pg_temp.k('task:grn-audit'), pg_temp.k('user:pooja'), '2026-10-31', '2026-12-31', 'Stock statement not received from the client', 'pending');
INSERT INTO workflow_schema.queries (task_id, tenant_id, raised_by, assigned_to, question, response, status, raised_at, resolved_at) VALUES
 (pg_temp.k('task:sun-gstr1'), pg_temp.k('firm'), pg_temp.k('user:rohan'), pg_temp.k('user:priya'), 'Should the advance from Kaveri Garments be reported this month?', NULL, 'open', '2026-12-09 12:00', NULL),
 (pg_temp.k('task:blu-tds'), pg_temp.k('firm'), pg_temp.k('user:sneha'), pg_temp.k('user:priya'), 'Which section applies to hosting charges?', 'Use 194J for this contract.', 'resolved', '2026-12-04 12:00', '2026-12-04 15:00');
INSERT INTO workflow_schema.pending_actions (tenant_id, action_type, task_id, requested_by, assigned_to, note, new_date) VALUES
 (pg_temp.k('firm'), 'in_review', pg_temp.k('task:blu-tds'), pg_temp.k('user:sneha'), pg_temp.k('user:priya'), '26Q ready for review', NULL),
 (pg_temp.k('firm'), 'extension_request', pg_temp.k('task:grn-audit'), pg_temp.k('user:pooja'), pg_temp.k('user:karthik'), 'Waiting for the stock statement', '2026-12-31'),
 (pg_temp.k('firm'), 'query', pg_temp.k('task:sun-gstr1'), pg_temp.k('user:rohan'), pg_temp.k('user:priya'), 'Question about an advance', NULL);
INSERT INTO workflow_schema.approval_requests (tenant_id, approval_type, entity_type, entity_id, target_user_id, requested_by, payload, status, resolved_by, resolved_at, created_at) VALUES
 (pg_temp.k('firm'), 'gst_filing', 'gst_filing', pg_temp.k('filing:sun-r1-nov'), pg_temp.k('user:priya'), pg_temp.k('user:rohan'), '{"title": "GSTR-1 November 2026, Sunrise Textiles"}', 'pending', NULL, NULL, '2026-12-09 17:00'),
 (pg_temp.k('firm'), 'tds_return', 'tds_return', pg_temp.k('tdsret:blu-26q'), pg_temp.k('user:priya'), pg_temp.k('user:sneha'), '{"title": "26Q Q4 FY 2025-26, BlueSky Tech"}', 'pending', NULL, NULL, '2026-12-09 16:00'),
 (pg_temp.k('firm'), 'gst_filing', 'gst_filing', pg_temp.k('filing:red-r1-nov'), pg_temp.k('user:karthik'), pg_temp.k('user:aditya'), '{"title": "GSTR-1 November 2026, Redwood Constructions"}', 'approved', pg_temp.k('user:karthik'), '2026-12-09 12:00', '2026-12-08 17:00');
INSERT INTO workflow_schema.comments (comment_id, tenant_id, entity_type, entity_id, user_id, content, parent_comment_id, created_at) VALUES
 (pg_temp.k('comment:1'), pg_temp.k('firm'), 'task', pg_temp.k('task:sun-gstr1'), pg_temp.k('user:priya'), 'Please check the B2C totals before filing.', NULL, '2026-12-08 16:00'),
 (pg_temp.k('comment:2'), pg_temp.k('firm'), 'task', pg_temp.k('task:sun-gstr1'), pg_temp.k('user:rohan'), 'Checked. They match the sales register.', pg_temp.k('comment:1'), '2026-12-08 17:10');

INSERT INTO workflow_schema.checklists (checklist_id, tenant_id, organization_id, task_id, scope, title, created_by) VALUES
 (pg_temp.k('checklist:task'), pg_temp.k('firm'), pg_temp.k('client:sunrise'), pg_temp.k('task:sun-gstr1'), 'work_item', 'GSTR-1 filing steps', pg_temp.k('user:priya')),
 (pg_temp.k('checklist:custom'), pg_temp.k('firm'), NULL, NULL, 'custom', 'New client onboarding', pg_temp.k('user:priya'));
INSERT INTO workflow_schema.checklist_assignees VALUES (pg_temp.k('checklist:task'), pg_temp.k('user:rohan')), (pg_temp.k('checklist:custom'), pg_temp.k('user:rohan')), (pg_temp.k('checklist:custom'), pg_temp.k('user:sneha')), (pg_temp.k('checklist:custom'), pg_temp.k('user:aditya')), (pg_temp.k('checklist:custom'), pg_temp.k('user:pooja'));
INSERT INTO workflow_schema.checklist_sub_heads (sub_head_id, checklist_id, title, sort_order) VALUES
 (pg_temp.k('subhead:data'), pg_temp.k('checklist:task'), 'Data', 1), (pg_temp.k('subhead:file'), pg_temp.k('checklist:task'), 'Filing', 2), (pg_temp.k('subhead:kyc'), pg_temp.k('checklist:custom'), 'KYC papers', 1);
INSERT INTO workflow_schema.checklist_items (sub_head_id, label, sort_order, is_done, done_by, done_at)
SELECT pg_temp.k('subhead:' || s), l, o, d, CASE WHEN d THEN pg_temp.k('user:rohan') END, CASE WHEN d THEN '2026-12-08 12:00'::timestamptz END
  FROM (VALUES ('data', 'Sales register received', 1, true), ('data', 'Invoices checked', 2, true), ('file', 'Review by admin', 1, false), ('file', 'File on the GST portal', 2, false), ('kyc', 'PAN card', 1, false), ('kyc', 'GST certificate', 2, false)) v(s, l, o, d);

INSERT INTO workflow_schema.calendar_events (event_id, tenant_id, owner_user_id, title, description, event_date, start_time, end_time, event_type, remind_minutes) VALUES
 (pg_temp.k('event:gstr1'), pg_temp.k('firm'), pg_temp.k('user:priya'), 'GSTR-1 due: Sunrise and BlueSky', NULL, '2026-12-11', NULL, NULL, 'gst', 1440), (pg_temp.k('event:gstr3b'), pg_temp.k('firm'), pg_temp.k('user:priya'), 'GSTR-3B due: Sunrise and BlueSky', NULL, '2026-12-20', NULL, NULL, 'gst', 1440),
 (pg_temp.k('event:meeting'), pg_temp.k('firm'), pg_temp.k('user:priya'), 'Audit meeting: Sunrise Textiles', 'Interim audit review', '2026-12-15', '11:00', '12:00', 'meeting', 30),
 (pg_temp.k('event:gstr3b-k'), pg_temp.k('firm'), pg_temp.k('user:karthik'), 'GSTR-3B due: Redwood and Green Pharma', NULL, '2026-12-20', NULL, NULL, 'gst', 1440),
 (pg_temp.k('event:notice'), pg_temp.k('firm'), pg_temp.k('user:karthik'), 'Notice reply: Green Pharma', 'Income tax notice', '2026-12-14', '15:00', '16:00', 'notice', 60);
INSERT INTO workflow_schema.calendar_event_shares (event_id, user_id) VALUES (pg_temp.k('event:gstr1'), pg_temp.k('user:rohan')), (pg_temp.k('event:gstr1'), pg_temp.k('user:sneha')), (pg_temp.k('event:gstr3b'), pg_temp.k('user:sneha')), (pg_temp.k('event:meeting'), pg_temp.k('user:rohan')), (pg_temp.k('event:gstr3b-k'), pg_temp.k('user:aditya')), (pg_temp.k('event:gstr3b-k'), pg_temp.k('user:pooja')), (pg_temp.k('event:notice'), pg_temp.k('user:pooja'));
INSERT INTO workflow_schema.personal_items (tenant_id, owner_user_id, item_kind, title, detail, item_at) VALUES
 (pg_temp.k('firm'), pg_temp.k('user:rohan'), 'reminder', 'Call Rahul about the trial balance', NULL, '2026-12-11 11:00'), (pg_temp.k('firm'), pg_temp.k('user:sneha'), 'task', 'Prepare notes for the BlueSky audit', NULL, '2026-12-12 10:00'),
 (pg_temp.k('firm'), pg_temp.k('user:priya'), 'meeting', 'Weekly staff review', NULL, '2026-12-14 10:00'),
 (pg_temp.k('firm'), pg_temp.k('user:karthik'), 'meeting', 'Call Vikram about advance tax', NULL, '2026-12-11 16:00'), (pg_temp.k('firm'), pg_temp.k('user:aditya'), 'task', 'Collect October bank statement from Redwood', NULL, '2026-12-12 11:00'),
 (pg_temp.k('firm'), pg_temp.k('user:pooja'), 'reminder', 'Call Meena about the stock statement', NULL, '2026-12-11 10:30');

-- ---------------------------------------------------------------- document requests
INSERT INTO document_schema.document_requests (request_id, tenant_id, organization_id, branch_id, task_id, audit_engagement_id, requested_by, title, due_date, created_at)
SELECT pg_temp.k('request:' || k), t.tenant_id, t.organization_id, t.branch_id, t.task_id, t.audit_engagement_id, pg_temp.k('user:' || w), n, d::date, c::timestamptz
  FROM (VALUES ('gstr1', 'sun-gstr1', 'rohan', 'GSTR-1 November 2026', '2026-12-10', '2026-12-01 11:00'), ('audit', 'sun-audit', 'priya', 'Interim audit papers', '2026-12-08', '2026-11-25 16:00'),
               ('tds', 'blu-tds', 'sneha', 'TDS 26Q Q4 FY 2025-26', '2026-12-10', '2026-12-02 11:30'), ('stock', 'grn-audit', 'pooja', 'Tax audit papers', '2026-11-15', '2026-10-20 10:00')) v(k, t, w, n, d, c) JOIN workflow_schema.tasks t ON t.task_id = pg_temp.k('task:' || v.t);
INSERT INTO document_schema.document_request_items (request_id, document_name, description, is_required, is_received, document_id, received_at)
SELECT pg_temp.k('request:' || r), n, ds, q, d.document_id IS NOT NULL, d.document_id, d.uploaded_at
  FROM (VALUES ('gstr1', 'Sales Register', 'Month-wise sales data', true, 'sales'), ('gstr1', 'Purchase Register', NULL, true, 'purchase'), ('gstr1', 'B2C Invoice Summary', 'Sales to consumers', false, NULL), ('audit', 'Trial Balance April to November 2026', NULL, true, NULL),
               ('audit', 'Bank Statements (all accounts)', 'April to November 2026', true, 'bank'), ('tds', 'TDS Challan Details', 'Q4 challans', true, 'bs-challan'), ('stock', 'Stock Statement March 2026', NULL, true, NULL)) v(r, n, ds, q, dk)
  LEFT JOIN document_schema.documents d ON d.document_id = pg_temp.k('doc:' || v.dk);
UPDATE document_schema.document_requests r SET status = CASE WHEN x.got = x.n THEN 'complete' WHEN x.got = 0 THEN 'pending' ELSE 'partial' END
  FROM (SELECT request_id, count(*) n, count(*) FILTER (WHERE is_received) got FROM document_schema.document_request_items GROUP BY 1) x WHERE x.request_id = r.request_id;

-- ---------------------------------------------------------------- one-to-one chats
-- Owner with each CA, each CA with their own articles and clients, each article with their own client
INSERT INTO communication_schema.conversations (conversation_id, tenant_id, organization_id, channel, created_at)
SELECT pg_temp.k('chat:' || k), pg_temp.k('firm'), CASE WHEN c IS NOT NULL THEN pg_temp.k('client:' || c) END, CASE WHEN c IS NOT NULL THEN 'portal' ELSE 'internal' END, d::timestamptz
  FROM (VALUES ('arjun-priya', NULL, '2026-12-01 08:30'),
               ('arjun-karthik', NULL, '2026-12-01 08:35'),
               ('priya-rohan', NULL, '2026-12-01 09:00'),
               ('priya-sneha', NULL, '2026-12-01 09:05'),
               ('karthik-aditya', NULL, '2026-12-01 09:10'),
               ('karthik-pooja', NULL, '2026-12-01 09:15'),
               ('priya-rahul', 'sunrise', '2026-11-19 17:00'),
               ('priya-ananya', 'bluesky', '2026-12-02 11:00'),
               ('karthik-vikram', 'redwood', '2026-12-03 10:00'),
               ('karthik-meena', 'green', '2026-12-03 10:30'),
               ('rohan-rahul', 'sunrise', '2026-12-01 11:05'),
               ('sneha-ananya', 'bluesky', '2026-12-02 12:00'),
               ('aditya-vikram', 'redwood', '2026-12-07 10:00'),
               ('pooja-meena', 'green', '2026-12-04 11:00')) v(k, c, d);
INSERT INTO communication_schema.conversation_participants (conversation_id, tenant_id, user_id, role, joined_at)
SELECT c.conversation_id, c.tenant_id, pg_temp.k('user:' || split_part(k, '-', n)), CASE n WHEN 1 THEN 'owner' ELSE 'member' END, c.created_at
  FROM unnest(ARRAY['arjun-priya', 'arjun-karthik', 'priya-rohan', 'priya-sneha', 'karthik-aditya', 'karthik-pooja', 'priya-rahul', 'priya-ananya', 'karthik-vikram', 'karthik-meena', 'rohan-rahul', 'sneha-ananya', 'aditya-vikram', 'pooja-meena']) k
  JOIN communication_schema.conversations c ON c.conversation_id = pg_temp.k('chat:' || k), generate_series(1, 2) n;
INSERT INTO communication_schema.messages (message_id, conversation_id, tenant_id, sender_id, content, message_type, source, subject, sent_at, is_read, read_at)
SELECT pg_temp.k('msg:' || k), pg_temp.k('chat:' || c), pg_temp.k('firm'), pg_temp.k('user:' || w), m, mt, 'internal', s, d::timestamptz, r, CASE WHEN r THEN d::timestamptz + interval '20 minutes' END
  FROM (VALUES ('1', 'arjun-priya', 'arjun', 'Please send me the filing status of your clients on Friday.', 'text', NULL, '2026-12-09 09:00', true),
               ('2', 'arjun-priya', 'priya', 'Sure. Sunrise and BlueSky are on schedule.', 'text', NULL, '2026-12-09 09:40', true),
               ('3', 'arjun-karthik', 'arjun', 'The Green Pharma tax audit is overdue. What is pending?', 'text', NULL, '2026-12-09 09:10', true),
               ('4', 'arjun-karthik', 'karthik', 'Only the stock statement from the client. Pooja is following up.', 'text', NULL, '2026-12-09 10:15', false),
               ('5', 'priya-rohan', 'priya', 'Please finish the Sunrise GSTR-1 by tomorrow.', 'text', NULL, '2026-12-09 10:00', true),
               ('6', 'priya-rohan', 'rohan', 'On it. One question is open in the task.', 'text', NULL, '2026-12-09 12:05', true),
               ('7', 'priya-sneha', 'sneha', 'The BlueSky challans have arrived. 26Q is ready for your review.', 'text', NULL, '2026-12-09 16:05', false),
               ('8', 'karthik-aditya', 'aditya', 'Redwood GSTR-1 for November is filed.', 'text', NULL, '2026-12-09 15:05', true),
               ('9', 'karthik-aditya', 'karthik', 'Good work. Please upload the acknowledgement.', 'text', NULL, '2026-12-09 15:30', true),
               ('10', 'karthik-pooja', 'karthik', 'Did Green Pharma send the stock statement?', 'text', NULL, '2026-12-09 10:20', true),
               ('11', 'karthik-pooja', 'pooja', 'Not yet. I will call them today.', 'text', NULL, '2026-12-09 10:45', false),
               ('12', 'priya-rahul', 'priya', 'Please find your GSTR-3B acknowledgement for October.', 'document', 'GSTR-3B October 2026', '2026-11-19 17:05', true),
               ('13', 'priya-rahul', 'rahul', 'Thank you, received.', 'text', NULL, '2026-11-19 18:00', true),
               ('14', 'priya-rahul', 'rahul', 'I will send the trial balance this week.', 'text', NULL, '2026-12-09 19:05', false),
               ('15', 'priya-ananya', 'priya', 'Your internal audit starts this month. Can we meet on 16 December?', 'text', NULL, '2026-12-08 11:00', true),
               ('16', 'priya-ananya', 'ananya', 'Yes, 11 AM works for me.', 'text', NULL, '2026-12-08 12:10', true),
               ('17', 'karthik-vikram', 'vikram', 'Can we discuss the advance tax before 15 December?', 'text', NULL, '2026-12-08 09:00', true),
               ('18', 'karthik-vikram', 'karthik', 'Yes, I will call you on Friday.', 'text', NULL, '2026-12-08 09:45', false),
               ('19', 'karthik-meena', 'karthik', 'The income tax notice needs a reply. Please share last year’s return.', 'text', NULL, '2026-12-03 10:35', true),
               ('20', 'karthik-meena', 'meena', 'I will send it tomorrow.', 'text', NULL, '2026-12-03 12:00', true),
               ('21', 'rohan-rahul', 'rahul', 'I have uploaded the sales and purchase registers.', 'text', NULL, '2026-12-06 12:35', true),
               ('22', 'rohan-rahul', 'rohan', 'Received, thank you. The B2C summary is still pending.', 'text', NULL, '2026-12-07 10:00', true),
               ('23', 'sneha-ananya', 'sneha', 'Could you share the Nimbus Staffing invoice?', 'text', NULL, '2026-12-09 10:30', true),
               ('24', 'sneha-ananya', 'ananya', 'Attached.', 'document', NULL, '2026-12-09 11:46', true),
               ('25', 'aditya-vikram', 'aditya', 'Your November GSTR-1 is ready to file. Please confirm.', 'text', NULL, '2026-12-07 10:05', true),
               ('26', 'aditya-vikram', 'vikram', 'Confirmed, please go ahead.', 'text', NULL, '2026-12-08 08:20', true),
               ('27', 'pooja-meena', 'pooja', 'We still need the March stock statement for the tax audit.', 'text', NULL, '2026-12-04 11:05', true),
               ('28', 'pooja-meena', 'meena', 'I will ask my accountant to send it.', 'text', NULL, '2026-12-07 10:50', false)) v(k, c, w, m, mt, s, d, r);
INSERT INTO communication_schema.message_attachments (message_id, tenant_id, document_id, file_name)
SELECT pg_temp.k('msg:' || m), d.tenant_id, d.document_id, d.original_file_name FROM (VALUES ('12', 'gstr3b-ack'), ('24', 'bs-chat')) v(m, d) JOIN document_schema.documents d ON d.document_id = pg_temp.k('doc:' || v.d);

-- chats with a client login are the client's portal conversations (M024)
UPDATE communication_schema.messages m SET source = 'portal', purpose = 'message',
       direction = CASE WHEN r.role_code = 'client' THEN 'in' ELSE 'out' END,
       delivery_status = CASE WHEN r.role_code = 'client' THEN 'received' WHEN m.is_read THEN 'read' ELSE 'delivered' END
  FROM communication_schema.conversations c, core_schema.users u, core_schema.roles r
 WHERE c.conversation_id = m.conversation_id AND c.channel = 'portal' AND u.user_id = m.sender_id AND r.role_id = u.role_id;
UPDATE communication_schema.conversations c SET assigned_to = o.relationship_manager_id
  FROM core_schema.organizations o WHERE c.channel = 'portal' AND o.organization_id = c.organization_id;

-- ---------------------------------------------------------------- WhatsApp and e-mail (test channel)
INSERT INTO communication_schema.channel_settings (tenant_id, channel, provider, is_enabled, sender_address, updated_by) VALUES
 (pg_temp.k('firm'), 'whatsapp', 'test', true, '+91 90000 00000', pg_temp.k('user:arjun')),
 (pg_temp.k('firm'), 'email', 'test', true, 'office@auditlens.demo', pg_temp.k('user:arjun'));
INSERT INTO communication_schema.conversations (conversation_id, tenant_id, organization_id, channel, status, external_address, assigned_to, created_by, created_at) VALUES
 (pg_temp.k('chat:wa-green'), pg_temp.k('firm'), pg_temp.k('client:green'), 'whatsapp', 'open', NULL, pg_temp.k('user:karthik'), pg_temp.k('user:pooja'), '2026-10-20 10:05'),
 (pg_temp.k('chat:mail-unknown'), pg_temp.k('firm'), NULL, 'email', 'unassigned', 'accounts@unknown-sender.test', NULL, NULL, '2026-12-09 18:30');
INSERT INTO communication_schema.conversation_participants (conversation_id, tenant_id, user_id, role, joined_at) VALUES
 (pg_temp.k('chat:wa-green'), pg_temp.k('firm'), pg_temp.k('user:pooja'), 'owner', '2026-10-20 10:05'),
 (pg_temp.k('chat:wa-green'), pg_temp.k('firm'), pg_temp.k('user:karthik'), 'member', '2026-10-20 10:05');
INSERT INTO communication_schema.messages (message_id, conversation_id, tenant_id, sender_id, content, message_type, source, direction, purpose, delivery_status,
                                           delivery_updated_at, document_request_id, external_address, external_ref, subject, sent_at, is_read, read_at) VALUES
 (pg_temp.k('msg:wa1'), pg_temp.k('chat:wa-green'), pg_temp.k('firm'), pg_temp.k('user:pooja'), 'Documents requested: Tax audit papers. Please send: Stock Statement March 2026. Due 15 Nov 2026.',
  'system', 'whatsapp', 'out', 'document_request', 'read', '2026-10-20 10:30', pg_temp.k('request:stock'), '+91 98700 44444', 'test-out-wa1', NULL, '2026-10-20 10:06', true, '2026-10-20 10:30'),
 (pg_temp.k('msg:wa2'), pg_temp.k('chat:wa-green'), pg_temp.k('firm'), NULL, 'Noted. Our accountant will send it next week.',
  'text', 'whatsapp', 'in', 'message', 'received', '2026-10-21 09:00', pg_temp.k('request:stock'), '+91 98700 44444', 'test-in-wa2', NULL, '2026-10-21 09:00', true, '2026-10-21 09:30'),
 (pg_temp.k('msg:wa3'), pg_temp.k('chat:wa-green'), pg_temp.k('firm'), NULL, 'Overdue: Tax audit papers was due on 15 Nov 2026. Still pending: Stock Statement March 2026.',
  'system', 'whatsapp', 'out', 'overdue', 'delivered', '2026-11-16 09:01', pg_temp.k('request:stock'), '+91 98700 44444', 'test-out-wa3', NULL, '2026-11-16 09:00', false, NULL),
 (pg_temp.k('msg:mail1'), pg_temp.k('chat:mail-unknown'), pg_temp.k('firm'), NULL, 'Hello, please find our bank statement for the audit.',
  'text', 'email', 'in', 'message', 'received', '2026-12-09 18:30', NULL, 'accounts@unknown-sender.test', 'test-in-mail1', 'Bank statement', '2026-12-09 18:30', false, NULL);
INSERT INTO communication_schema.reminder_log (request_id, kind, sent_on, message_id) VALUES (pg_temp.k('request:stock'), 'overdue', '2026-11-16', pg_temp.k('msg:wa3'));
INSERT INTO communication_schema.access_log (tenant_id, user_id, conversation_id, reason, opened_at) VALUES
 (pg_temp.k('firm'), pg_temp.k('user:arjun'), pg_temp.k('chat:karthik-pooja'), 'Checking the Green Pharma follow-up', '2026-12-09 17:00');

-- Parquet archive records (placeholders; scripts/store_sample_files.py replaces them with real exports of the chats)
INSERT INTO document_schema.parquet_files (parquet_file_id, tenant_id, dataset_type, conversation_id, storage_bucket, storage_key, file_name, schema_version, record_count, period_from, period_to, storage_status, created_by) VALUES
 (pg_temp.k('parquet:chat'), pg_temp.k('firm'), 'communication', pg_temp.k('chat:priya-rahul'), 'sample-no-bucket', 'sample/parquet/communication/2026-11.parquet', '2026-11.parquet', '1', 2, '2026-11-01', '2026-11-30', 'pending', pg_temp.k('user:arjun')),
 (pg_temp.k('parquet:docs'), pg_temp.k('firm'), 'document_metadata', NULL, 'sample-no-bucket', 'sample/parquet/document_metadata/2026-11.parquet', '2026-11.parquet', '1', 1, '2026-11-01', '2026-11-30', 'pending', pg_temp.k('user:arjun'));
INSERT INTO document_schema.parquet_record_refs (tenant_id, parquet_file_id, message_id, document_id, row_number) VALUES
 (pg_temp.k('firm'), pg_temp.k('parquet:chat'), pg_temp.k('msg:12'), NULL, 0), (pg_temp.k('firm'), pg_temp.k('parquet:chat'), pg_temp.k('msg:13'), NULL, 1), (pg_temp.k('firm'), pg_temp.k('parquet:docs'), NULL, pg_temp.k('doc:gstr3b-ack'), 0);

-- ---------------------------------------------------------------- notices
INSERT INTO notice_schema.notices (notice_id, tenant_id, organization_id, branch_id, notice_no, notice_type, notice_sub_type, subject, issuing_authority, notice_date, response_due_date, severity, status, assigned_to, workflow_stage, description)
SELECT pg_temp.k('notice:' || c), pg_temp.k('firm'), pg_temp.k('client:' || c), pg_temp.k('branch:' || c), n, t, st, s, a, d::date, r::date, sv, ss, pg_temp.k('user:' || w), wf, NULL
  FROM (VALUES ('sunrise', 'SAMPLE/GST/2026/0145', 'gst', 'Scrutiny', 'GSTR-1 and GSTR-3B mismatch, FY 2024-25', 'GST Department', '2026-11-20', '2026-12-20', 'high', 'in_progress', 'rohan', 'response_preparation'),
               ('green', 'SAMPLE/IT/2026/4421', 'income_tax', 'Assessment', 'Limited scrutiny, AY 2025-26', 'Income Tax Department', '2026-10-01', '2026-11-30', 'critical', 'open', 'karthik', 'assigned'),
               ('bluesky', 'SAMPLE/GST/2026/0198', 'gst', 'Demand', 'ITC mismatch, Q3 FY 2024-25', 'GST Department', '2026-12-01', '2027-01-15', 'medium', 'open', 'sneha', 'assigned'),
               ('redwood', 'SAMPLE/GST/2026/0021', 'gst', 'Routine', 'Annual return verification', 'GST Department', '2026-01-25', '2026-02-25', 'low', 'closed', 'aditya', 'closed')) v(c, n, t, st, s, a, d, r, sv, ss, w, wf);
INSERT INTO notice_schema.notice_responses (notice_id, response_date, response_text, filed_by, ack_no, document_id) VALUES (pg_temp.k('notice:redwood'), '2026-02-12', 'Reply filed with the reconciliation.', pg_temp.k('user:karthik'), 'SAMPLE-REPLY-001', pg_temp.k('doc:notice-reply'));
INSERT INTO notice_schema.notice_workflow_history (notice_id, from_stage, to_stage, changed_by, changed_at) VALUES
 (pg_temp.k('notice:sunrise'), NULL, 'assigned', pg_temp.k('user:priya'), '2026-11-20 15:00'), (pg_temp.k('notice:sunrise'), 'assigned', 'response_preparation', pg_temp.k('user:rohan'), '2026-11-24 10:00'),
 (pg_temp.k('notice:green'), NULL, 'assigned', pg_temp.k('user:karthik'), '2026-10-03 10:00'), (pg_temp.k('notice:bluesky'), NULL, 'assigned', pg_temp.k('user:priya'), '2026-12-02 10:00'),
 (pg_temp.k('notice:redwood'), NULL, 'assigned', pg_temp.k('user:karthik'), '2026-01-27 10:00'), (pg_temp.k('notice:redwood'), 'assigned', 'closed', pg_temp.k('user:karthik'), '2026-02-25 10:00');

-- ---------------------------------------------------------------- alerts
INSERT INTO workflow_schema.notifications (tenant_id, organization_id, user_id, notification_type, channel, subject, message_body, reference_entity, reference_id, sent_at, delivery_status, retry_count, is_read, read_at, severity, created_at)
SELECT pg_temp.k('firm'), CASE WHEN c IS NOT NULL THEN pg_temp.k('client:' || c) END, pg_temp.k('user:' || u), 'alert', 'in_app', s, m, e, pg_temp.k(r), d::timestamptz, 'sent', 0, rd, CASE WHEN rd THEN d::timestamptz + interval '1 hour' END, sv, d::timestamptz
  FROM (VALUES ('karthik', 'green', 'Tax audit overdue', 'Green Pharma: the tax audit was due on 31 October 2026.', 'task', 'task:grn-audit', 'danger', '2026-12-10 08:00', false), ('priya', 'sunrise', 'GSTR-1 due tomorrow', 'Sunrise Textiles: GSTR-1 for November 2026.', 'task', 'task:sun-gstr1', 'warning', '2026-12-10 08:01', false),
               ('karthik', 'green', 'Notice reply overdue', 'Green Pharma: the income tax notice reply was due on 30 November 2026.', 'notice', 'notice:green', 'danger', '2026-12-01 08:00', true), ('arjun', 'green', 'Task escalated', 'Tax Audit FY 2025-26, Green Pharma', 'task', 'task:grn-audit', 'danger', '2026-11-02 10:00', false),
               ('rohan', 'sunrise', 'GSTR-1 due tomorrow', 'Sunrise Textiles: GSTR-1 for November 2026.', 'task', 'task:sun-gstr1', 'warning', '2026-12-10 08:02', false), ('rohan', 'sunrise', 'Document received', 'Purchase Register', 'document_request', 'request:gstr1', 'info', '2026-12-06 12:30', true),
               ('priya', 'bluesky', 'Review requested', 'TDS Return 26Q: Q4 FY 2025-26', 'task', 'task:blu-tds', 'info', '2026-12-09 16:00', false), ('aditya', 'redwood', 'New task assigned', 'GSTR-1 Filing: November 2026', 'task', 'task:red-gstr1', 'info', '2026-12-01 10:10', true), ('pooja', 'green', 'Tax audit overdue', 'Green Pharma: the tax audit was due on 31 October 2026.', 'task', 'task:grn-audit', 'danger', '2026-12-10 08:03', false),
               ('vikram', 'redwood', 'Return filed', 'GSTR-1 for November 2026 was filed.', 'task', 'task:red-gstr1', 'info', '2026-12-09 15:00', false), ('ananya', 'bluesky', 'Documents requested', 'TDS 26Q Q4 FY 2025-26: 1 document(s)', 'document_request', 'request:tds', 'info', '2026-12-02 11:30', true),
               ('sneha', 'bluesky', 'Document received', 'TDS Challan Details', 'document_request', 'request:tds', 'info', '2026-12-09 11:40', false), ('sneha', 'bluesky', 'New task assigned', 'GSTR-3B Filing: November 2026', 'task', 'task:blu-3b', 'info', '2026-12-01 10:05', true),
               ('rahul', 'sunrise', 'Documents requested', 'Interim audit papers: 2 document(s)', 'document_request', 'request:audit', 'info', '2026-11-25 16:00', false), ('meena', 'green', 'Documents requested', 'Tax audit papers: 1 document(s)', 'document_request', 'request:stock', 'info', '2026-10-20 10:00', true)) v(u, c, s, m, e, r, sv, d, rd);
INSERT INTO workflow_schema.notification_preferences (tenant_id, user_id, event_type, channel, is_enabled)
SELECT u.tenant_id, u.user_id, e, c, c = 'in_app' FROM core_schema.users u JOIN core_schema.roles r ON r.role_id = u.role_id AND r.role_code <> 'client', unnest(ARRAY['task_assigned', 'deadline', 'document_received']) e, unnest(ARRAY['in_app', 'email']) c;

-- ---------------------------------------------------------------- settings, reports, jobs, logs
INSERT INTO system_schema.system_settings (scope, tenant_id, key, value, updated_by) VALUES
 ('global', NULL, 'app.date_format', '"DD MMM YYYY"', pg_temp.k('user:arjun')), ('firm', pg_temp.k('firm'), 'firm.financial_year', '"2026-27"', pg_temp.k('user:arjun')), ('firm', pg_temp.k('firm'), 'reminders.days_before_due', '3', pg_temp.k('user:arjun'));
INSERT INTO system_schema.email_templates (tenant_id, event_type, subject, body_html, variables) VALUES
 (pg_temp.k('firm'), 'document_request', 'Documents needed: {{title}}', '<p>Dear {{name}}, please upload the requested documents.</p>', '["title", "name"]'), (pg_temp.k('firm'), 'deadline', 'Due soon: {{title}}', '<p>{{title}} is due on {{date}}.</p>', '["title", "date"]');
INSERT INTO system_schema.report_templates (template_id, tenant_id, name, report_type, config, created_by) VALUES
 (pg_temp.k('report:compliance'), pg_temp.k('firm'), 'Client compliance summary', 'compliance', '{"sections": ["gst", "tds", "audit"]}', pg_temp.k('user:arjun')), (pg_temp.k('report:staff'), pg_temp.k('firm'), 'Staff workload', 'staff', '{}', pg_temp.k('user:arjun'));
INSERT INTO system_schema.report_instances (template_id, tenant_id, generated_by, parameters, status, generated_at, document_id)
VALUES (pg_temp.k('report:compliance'), pg_temp.k('firm'), pg_temp.k('user:priya'), '{"client": "Sunrise Textiles", "period": "November 2026"}', 'completed', '2026-12-01 10:00', pg_temp.k('doc:summary'));
-- Paused, so that nothing starts by itself
INSERT INTO system_schema.scheduled_jobs (tenant_id, job_type, cron_expression, status, config) VALUES (pg_temp.k('firm'), 'deadline_reminders', '0 8 * * *', 'paused', '{"days_before": 3}'), (pg_temp.k('firm'), 'incoming_cleanup', '0 2 * * *', 'paused', '{}');

INSERT INTO security_schema.activity_logs (tenant_id, user_id, entity_type, entity_id, action, new_values, created_at)
SELECT o.tenant_id, o.created_by, 'organization', o.organization_id, 'create', jsonb_build_object('legal_name', o.legal_name), o.created_at FROM core_schema.organizations o
UNION ALL SELECT t.tenant_id, t.created_by, 'task', t.task_id, 'create', jsonb_build_object('title', t.task_title), t.created_at FROM workflow_schema.tasks t
UNION ALL SELECT d.tenant_id, d.uploaded_by, 'document', d.document_id, 'create', jsonb_build_object('file', d.original_file_name, 'version', 1), d.uploaded_at FROM document_schema.documents d;
INSERT INTO security_schema.audit_logs (tenant_id, user_id, entity_name, entity_id, action_type, new_value, ip_address, device_info, action_timestamp, status) VALUES
 (pg_temp.k('firm'), pg_temp.k('user:arjun'), 'users', pg_temp.k('user:sneha'), 'create', '{"role": "article"}', '192.0.2.10', 'Sample browser', '2026-03-01 10:00', 'success'),
 (pg_temp.k('firm'), pg_temp.k('user:priya'), 'user_sessions', NULL, 'login', NULL, '192.0.2.10', 'Sample browser', '2026-12-10 09:20', 'success');

-- ---------------------------------------------------------------- control plane (M025): PAN ledger, hosting check, an invitation
INSERT INTO billing_schema.pan_ledger (tenant_id, pan, status, organization_id, reserved_at, confirmed_at, reserved_by)
SELECT o.tenant_id, upper(btrim(o.pan_number)), 'active', (array_agg(o.organization_id ORDER BY o.created_at, o.organization_id))[1], min(o.created_at), min(o.created_at), pg_temp.k('user:arjun')
  FROM core_schema.organizations o WHERE NOT o.is_deleted AND o.pan_number IS NOT NULL GROUP BY o.tenant_id, upper(btrim(o.pan_number));
INSERT INTO platform_schema.infrastructure_checks (tenant_id, target, check_name, result, detail, checked_at)
VALUES (pg_temp.k('firm'), 'database', 'connect', 'passed', 'Hosted by AuditLens', '2026-04-01 09:00');
INSERT INTO core_schema.user_invitations (tenant_id, user_id, purpose, token_hash, expires_at, used_at, created_by, created_at)
VALUES (pg_temp.k('firm'), pg_temp.k('user:sneha'), 'activation', encode(sha256('sample-activation-token'::bytea), 'hex'), '2026-03-04 10:00', '2026-03-01 11:00', pg_temp.k('user:arjun'), '2026-03-01 10:00');

-- two-step login (M026): Rohan started the set-up but has not confirmed it, so nothing changes for his login.
-- The value is only a placeholder in the encrypted form; a real secret is made by the app with the server key.
INSERT INTO core_schema.user_mfa (tenant_id, user_id, secret_encrypted, created_at)
VALUES (pg_temp.k('firm'), pg_temp.k('user:rohan'), 'gAAAAA-sample-placeholder-not-a-real-secret', '2026-12-01 10:00');

-- ---------------------------------------------------------------- self-check: a problem here undoes everything above
-- ---------------------------------------------------------------- simple ids: 1, 2, 3 ... in every table (same step as M020)
ALTER TABLE core_schema.users DISABLE TRIGGER give_role_id;  -- only the uuids change here, not the role ids (adm_001 ...)
DO $number$
DECLARE t record; f record; cols text; seq text; n bigint; has_data boolean := EXISTS (SELECT 1 FROM core_schema.roles UNION ALL SELECT 1 FROM core_schema.tenants);
BEGIN
  CREATE TEMP TABLE our_tables ON COMMIT DROP AS
    SELECT r.oid, n.nspname::text AS s, r.relname::text AS tn,
           (SELECT a.attname::text FROM pg_constraint p JOIN pg_attribute a ON a.attrelid = r.oid AND a.attnum = p.conkey[1]
             WHERE p.conrelid = r.oid AND p.contype = 'p' AND cardinality(p.conkey) = 1) AS id,
           EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = r.oid AND a.attname = 'created_at' AND NOT a.attisdropped) AS dated
      FROM pg_class r JOIN pg_namespace n ON n.oid = r.relnamespace
     WHERE r.relkind = 'r' AND n.nspname IN ('core_schema','compliance_schema','audit_schema','document_schema','workflow_schema',
           'security_schema','billing_schema','notice_schema','communication_schema','system_schema','platform_schema');

  IF has_data THEN
    -- old id -> new number, per table, oldest row first
    CREATE TEMP TABLE id_map (old uuid PRIMARY KEY, new uuid NOT NULL) ON COMMIT DROP;
    FOR t IN SELECT * FROM our_tables WHERE id IS NOT NULL LOOP
      EXECUTE format($q$INSERT INTO id_map SELECT %1$I, ('00000000-0000-0000-0000-' || lpad(row_number() OVER (ORDER BY %2$s ctid)::text, 12, '0'))::uuid FROM %3$I.%4$I$q$,
                     t.id, CASE WHEN t.dated THEN 'created_at,' ELSE '' END, t.s, t.tn);
    END LOOP;
    ANALYZE id_map;
    -- the links are taken off while ids change and put back below; putting them back makes PostgreSQL check every row again
    CREATE TEMP TABLE links ON COMMIT DROP AS
      SELECT o.s, o.tn, c.conname::text AS name, pg_get_constraintdef(c.oid) AS def FROM pg_constraint c JOIN our_tables o ON o.oid = c.conrelid WHERE c.contype = 'f';
    FOR f IN SELECT * FROM links LOOP EXECUTE format('ALTER TABLE %I.%I DROP CONSTRAINT %I', f.s, f.tn, f.name); END LOOP;
    FOR t IN SELECT * FROM our_tables LOOP
      SELECT string_agg(format('%1$I = COALESCE((SELECT new FROM id_map WHERE old = x.%1$I), x.%1$I)', attname), ', ') INTO cols
        FROM pg_attribute WHERE attrelid = t.oid AND atttypid = 'uuid'::regtype AND attnum > 0 AND NOT attisdropped;
      IF cols IS NOT NULL THEN EXECUTE format('UPDATE %I.%I x SET %s', t.s, t.tn, cols); END IF;
    END LOOP;
    -- sample records without a stored file carry the document id in their path; real S3 paths are never touched
    UPDATE document_schema.documents SET file_path = regexp_replace(file_path, '^sample/[^/]+', 'sample/' || document_id) WHERE storage_bucket IS NULL;
    UPDATE document_schema.document_versions SET file_path = regexp_replace(file_path, '^sample/[^/]+', 'sample/' || document_id) WHERE storage_bucket IS NULL;
    FOR f IN SELECT * FROM links LOOP EXECUTE format('ALTER TABLE %I.%I ADD CONSTRAINT %I %s', f.s, f.tn, f.name, f.def); END LOOP;
  END IF;

  -- new rows continue the count of their own table
  FOR t IN SELECT * FROM our_tables WHERE id IS NOT NULL ORDER BY s, tn LOOP
    seq := format('%I.%I', t.s, t.tn || '_number');
    IF to_regclass(seq) IS NULL THEN EXECUTE format('CREATE SEQUENCE %s OWNED BY %I.%I.%I', seq, t.s, t.tn, t.id); END IF;
    EXECUTE format('SELECT count(*) FROM %I.%I', t.s, t.tn) INTO n;
    PERFORM setval(seq::regclass, GREATEST(n, 1), n > 0);
    EXECUTE format('ALTER TABLE %I.%I ALTER COLUMN %I SET DEFAULT core_schema.next_id(%L::regclass)', t.s, t.tn, t.id, seq);
  END LOOP;
END
$number$;
ALTER TABLE core_schema.users ENABLE TRIGGER give_role_id;

DO $check$
DECLARE t record; n bigint; tables int := 0; total bigint := 0; bad text;
BEGIN
  FOR t IN SELECT table_schema s, table_name tn,
                  EXISTS (SELECT 1 FROM information_schema.columns c WHERE c.table_schema = x.table_schema AND c.table_name = x.table_name AND c.column_name = 'tenant_id') has_firm,
                  (SELECT count(*) = 2 FROM information_schema.columns c WHERE c.table_schema = x.table_schema AND c.table_name = x.table_name AND c.column_name IN ('organization_id', 'branch_id')) has_branch
             FROM information_schema.tables x WHERE table_type = 'BASE TABLE' AND table_schema IN ('core_schema','compliance_schema','audit_schema','document_schema','workflow_schema',
                  'security_schema','billing_schema','notice_schema','communication_schema','system_schema','platform_schema') LOOP
    EXECUTE format('SELECT count(*) FROM %I.%I', t.s, t.tn) INTO n;
    IF n = 0 THEN RAISE EXCEPTION 'Table %.% is empty', t.s, t.tn; END IF;
    tables := tables + 1; total := total + n;
    IF t.has_branch THEN  -- a row's branch must belong to the row's client
      EXECUTE format('SELECT count(*) FROM %I.%I r JOIN core_schema.branches b ON b.branch_id = r.branch_id WHERE b.organization_id IS DISTINCT FROM r.organization_id', t.s, t.tn) INTO n;
      IF n > 0 THEN RAISE EXCEPTION '%.%: % row(s) use another client''s branch', t.s, t.tn, n; END IF;
    END IF;
  END LOOP;
  IF tables <> 111 THEN RAISE EXCEPTION 'Expected 111 tables, found %', tables; END IF;

  SELECT string_agg(what, '; ') INTO bad FROM (
    SELECT 'GSTR-1 tables do not match the filing' what WHERE EXISTS (
      SELECT 1 FROM compliance_schema.gst_filings f JOIN LATERAL (
        SELECT COALESCE(sum(v), 0) v, COALESCE(sum(x), 0) x FROM (
          SELECT taxable_value v, igst + cgst + sgst x FROM compliance_schema.gst_return_b2b_invoices WHERE filing_id = f.filing_id
          UNION ALL SELECT taxable_value, igst FROM compliance_schema.gst_return_b2cl_invoices WHERE filing_id = f.filing_id
          UNION ALL SELECT taxable_value, igst + cgst + sgst FROM compliance_schema.gst_return_b2cs_items WHERE filing_id = f.filing_id
          UNION ALL SELECT CASE note_type WHEN 'credit' THEN -1 ELSE 1 END * taxable_value, CASE note_type WHEN 'credit' THEN -1 ELSE 1 END * (igst + cgst + sgst)
                      FROM compliance_schema.gst_return_credit_debit_notes WHERE filing_id = f.filing_id) q) s ON true
       JOIN LATERAL (SELECT COALESCE(sum(taxable_value), 0) v, COALESCE(sum(igst + cgst + sgst), 0) x FROM compliance_schema.gst_return_hsn_summary WHERE filing_id = f.filing_id) h ON true
       WHERE f.return_type = 'GSTR-1' AND f.filing_status = 'filed' AND (s.v, s.x) IS DISTINCT FROM (f.taxable_turnover, f.output_tax) OR f.return_type = 'GSTR-1' AND f.filing_status = 'filed' AND (h.v, h.x) IS DISTINCT FROM (f.taxable_turnover, f.output_tax))
    UNION ALL SELECT 'GSTR-3B payment does not match the challan' WHERE EXISTS (
      SELECT 1 FROM compliance_schema.gst_filings f WHERE f.return_type = 'GSTR-3B' AND f.filing_status = 'filed'
         AND (f.output_tax - f.input_tax_credit <> f.net_tax_liability
           OR f.net_tax_liability <> (SELECT sum(amount) FROM compliance_schema.gst_challans c WHERE c.filing_id = f.filing_id)
           OR f.net_tax_liability <> (SELECT sum(cash_paid) FROM compliance_schema.gst_return_3b_entries e WHERE e.filing_id = f.filing_id AND section_code = '6.1')))
    UNION ALL SELECT 'TDS challan does not match its deductees' WHERE EXISTS (
      SELECT 1 FROM compliance_schema.tds_challans c LEFT JOIN compliance_schema.tds_deductee_details d ON d.tds_challan_id = c.tds_challan_id GROUP BY c.tds_challan_id, c.tds_amount HAVING c.tds_amount IS DISTINCT FROM sum(d.tds_deducted))
    UNION ALL SELECT 'TDS deductee is linked to another return''s challan' WHERE EXISTS (
      SELECT 1 FROM compliance_schema.tds_deductee_details d JOIN compliance_schema.tds_challans c ON c.tds_challan_id = d.tds_challan_id WHERE c.tds_return_id <> d.tds_return_id)
    UNION ALL SELECT 'An alert, approval, comment or activity points to nothing' WHERE EXISTS (
      SELECT 1 FROM (SELECT reference_entity e, reference_id id FROM workflow_schema.notifications UNION ALL SELECT entity_type, entity_id FROM workflow_schema.approval_requests
                     UNION ALL SELECT entity_type, entity_id FROM workflow_schema.comments UNION ALL SELECT entity_type, entity_id FROM security_schema.activity_logs) r
       WHERE NOT CASE e WHEN 'task' THEN EXISTS (SELECT 1 FROM workflow_schema.tasks WHERE task_id = r.id) WHEN 'notice' THEN EXISTS (SELECT 1 FROM notice_schema.notices WHERE notice_id = r.id)
                        WHEN 'document_request' THEN EXISTS (SELECT 1 FROM document_schema.document_requests WHERE request_id = r.id) WHEN 'document' THEN EXISTS (SELECT 1 FROM document_schema.documents WHERE document_id = r.id)
                        WHEN 'organization' THEN EXISTS (SELECT 1 FROM core_schema.organizations WHERE organization_id = r.id) WHEN 'gst_filing' THEN EXISTS (SELECT 1 FROM compliance_schema.gst_filings WHERE filing_id = r.id)
                        WHEN 'tds_return' THEN EXISTS (SELECT 1 FROM compliance_schema.tds_returns WHERE tds_return_id = r.id) ELSE false END)
    UNION ALL SELECT 'A requested document belongs to another client' WHERE EXISTS (
      SELECT 1 FROM document_schema.document_request_items i JOIN document_schema.document_requests r ON r.request_id = i.request_id JOIN document_schema.documents d ON d.document_id = i.document_id WHERE d.organization_id <> r.organization_id)
    UNION ALL SELECT 'An audit finding or evidence belongs to another audit' WHERE EXISTS (
      SELECT 1 FROM audit_schema.audit_observations o JOIN audit_schema.audit_clauses c ON c.clause_id = o.clause_id WHERE c.audit_engagement_id <> o.audit_engagement_id
      UNION ALL SELECT 1 FROM audit_schema.audit_evidence e JOIN audit_schema.audit_engagements a ON a.audit_engagement_id = e.audit_engagement_id JOIN document_schema.documents d ON d.document_id = e.document_id WHERE d.organization_id <> a.organization_id)
    UNION ALL SELECT 'A user has no role-based id' WHERE EXISTS (
      SELECT 1 FROM core_schema.users u JOIN core_schema.roles r USING (role_id) WHERE u.employee_code !~ ('^' || left(r.role_code, 3) || '_[0-9]{3,}$'))
    UNION ALL SELECT 'A chat with a client or between two people does not have exactly two people' WHERE EXISTS (
      SELECT 1 FROM communication_schema.conversations c WHERE c.status <> 'unassigned' AND 2 <> (SELECT count(*) FROM communication_schema.conversation_participants p WHERE p.conversation_id = c.conversation_id))
    UNION ALL SELECT 'A message was sent by someone outside the chat' WHERE EXISTS (
      SELECT 1 FROM communication_schema.messages m WHERE m.sender_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM communication_schema.conversation_participants p WHERE p.conversation_id = m.conversation_id AND p.user_id = m.sender_id))
    UNION ALL SELECT 'An article does not work under the CA of their client' WHERE EXISTS (
      SELECT 1 FROM core_schema.organizations o JOIN core_schema.users a ON a.user_id = o.assigned_article_id WHERE a.reports_to IS DISTINCT FROM o.relationship_manager_id)
    UNION ALL SELECT 'A CA does not have exactly 2 articles and 2 clients' WHERE EXISTS (
      SELECT 1 FROM core_schema.users u JOIN core_schema.roles r ON r.role_id = u.role_id AND r.role_code = 'admin'
       WHERE 2 <> (SELECT count(*) FROM core_schema.users a WHERE a.reports_to = u.user_id) OR 2 <> (SELECT count(*) FROM core_schema.organizations o WHERE o.relationship_manager_id = u.user_id))
    UNION ALL SELECT 'A task was not given by the client''s CA to the client''s article' WHERE EXISTS (
      SELECT 1 FROM workflow_schema.tasks tk JOIN core_schema.organizations o ON o.organization_id = tk.organization_id WHERE (tk.assigned_by, tk.assigned_to) IS DISTINCT FROM (o.relationship_manager_id, o.assigned_article_id))
    UNION ALL SELECT 'A client document was uploaded by someone outside the client''s team' WHERE EXISTS (
      SELECT 1 FROM document_schema.documents d JOIN core_schema.organizations o ON o.organization_id = d.organization_id
       WHERE d.uploaded_by NOT IN (o.relationship_manager_id, o.assigned_article_id) AND NOT EXISTS (SELECT 1 FROM core_schema.user_organizations uo WHERE uo.user_id = d.uploaded_by AND uo.organization_id = o.organization_id))
    UNION ALL SELECT 'A client chat includes someone outside the client''s team' WHERE EXISTS (
      SELECT 1 FROM communication_schema.conversation_participants p JOIN communication_schema.conversations c ON c.conversation_id = p.conversation_id JOIN core_schema.organizations o ON o.organization_id = c.organization_id
       WHERE p.user_id NOT IN (o.relationship_manager_id, o.assigned_article_id) AND NOT EXISTS (SELECT 1 FROM core_schema.user_organizations uo WHERE uo.user_id = p.user_id AND uo.organization_id = o.organization_id))
    UNION ALL SELECT 'A staff chat is not between a CA and their own article, or the owner and a CA' WHERE EXISTS (
      SELECT 1 FROM communication_schema.conversations c JOIN communication_schema.conversation_participants x ON x.conversation_id = c.conversation_id AND x.role = 'owner' JOIN communication_schema.conversation_participants y ON y.conversation_id = c.conversation_id AND y.role = 'member'
        JOIN core_schema.users yu ON yu.user_id = y.user_id JOIN core_schema.users xu ON xu.user_id = x.user_id JOIN core_schema.roles xr ON xr.role_id = xu.role_id JOIN core_schema.roles yr ON yr.role_id = yu.role_id
       WHERE c.organization_id IS NULL AND NOT (yu.reports_to = x.user_id) IS TRUE AND NOT (xr.role_code = 'super_admin' AND yr.role_code = 'admin'))
  ) q;
  IF bad IS NOT NULL THEN RAISE EXCEPTION 'Sample data check failed: %', bad; END IF;
  RAISE NOTICE 'Sample data loaded and checked: % tables, % rows.', tables, total;
END
$check$;

DROP FUNCTION pg_temp.ca(text), pg_temp.article(text), pg_temp.k(text);
COMMIT;
