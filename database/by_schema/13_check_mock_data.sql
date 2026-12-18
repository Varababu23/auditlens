-- =====================================================================
-- 13_check_mock_data.sql
-- Pure Read-Only Mock & Seed Data Verification Script (pgAdmin & psql)
-- Single SELECT query: no transactions, no TEMP tables, no modifications.
-- =====================================================================
WITH
table_counts AS MATERIALIZED (
  SELECT
    table_schema::text AS schema_name,
    table_name::text   AS table_name,
    (xpath('/row/n/text()', query_to_xml(format('SELECT count(*) AS n FROM %I.%I', table_schema, table_name), false, true, '')))[1]::text::bigint AS row_count
  FROM information_schema.tables
  WHERE table_type = 'BASE TABLE'
    AND table_schema IN (
      'core_schema','compliance_schema','audit_schema','document_schema',
      'workflow_schema','security_schema','billing_schema','notice_schema',
      'communication_schema','system_schema','platform_schema'
    )
),
mock_findings AS MATERIALIZED (
  SELECT 'core_schema.tenants' AS table_name, count(*)::bigint AS match_count,
         coalesce(string_agg(tenant_code || ' (' || company_name || ')', ', '), 'none') AS detail
    FROM core_schema.tenants
   WHERE tenant_code IN ('DEMO', 'LOTUS', 'BANYAN', 'T3')
      OR lower(company_email) ~ '@(auditlens\.demo|lotus\.demo|banyan\.demo|o\.test)$'
      OR lower(company_name) IN ('auditlens demo ca firm', 'auditlens demo firm', 'lotus associates', 'banyan associates')

  UNION ALL
  SELECT 'core_schema.users', count(*)::bigint,
         coalesce(string_agg(email, ', ' ORDER BY email), 'none')
    FROM core_schema.users
   WHERE lower(email) ~ '@(auditlens\.demo|lotus\.demo|banyan\.demo|o\.test)$'

  UNION ALL
  SELECT 'core_schema.organizations', count(*)::bigint,
         coalesce(string_agg(legal_name || ' [' || coalesce(pan_number, 'no-pan') || ']', ', '), 'none')
    FROM core_schema.organizations
   WHERE pan_number IN ('AABCS1429B','AADCB2230M','AAEFR1234F','AABFG5678K','LTSCF1111C','BNYSF2222F','STOAA1111A','STOBB2222B')
      OR lower(coalesce(primary_contact_email, '')) ~ '\.(example|test|demo)$'

  UNION ALL
  SELECT 'core_schema.organization_bank_accounts', count(*)::bigint, 'Sample Bank / SMPL* IFSC'
    FROM core_schema.organization_bank_accounts
   WHERE bank_name = 'Sample Bank' OR ifsc LIKE 'SMPL%'

  UNION ALL
  SELECT 'core_schema.user_sessions', count(*)::bigint, 'RFC5737 192.0.2.10 / Sample browser'
    FROM core_schema.user_sessions
   WHERE ip_address = '192.0.2.10'::inet OR device_info = 'Sample browser'

  UNION ALL
  SELECT 'core_schema.user_invitations', count(*)::bigint, 'sample-activation-token hash'
    FROM core_schema.user_invitations
   WHERE token_hash = encode(sha256('sample-activation-token'::bytea), 'hex')

  UNION ALL
  SELECT 'core_schema.user_mfa', count(*)::bigint, 'gAAAAA-sample-placeholder-not-a-real-secret'
    FROM core_schema.user_mfa
   WHERE secret_encrypted LIKE 'gAAAAA-sample-placeholder%'

  UNION ALL
  SELECT 'document_schema.documents', count(*)::bigint, 'DOC-SAMPLE-* or sample/* path'
    FROM document_schema.documents
   WHERE document_code LIKE 'DOC-SAMPLE-%' OR file_path LIKE 'sample/%'

  UNION ALL
  SELECT 'document_schema.document_versions', count(*)::bigint, 'sample/* path'
    FROM document_schema.document_versions
   WHERE file_path LIKE 'sample/%'

  UNION ALL
  SELECT 'document_schema.parquet_files', count(*)::bigint, 'sample-no-bucket or sample/* key'
    FROM document_schema.parquet_files
   WHERE storage_bucket = 'sample-no-bucket' OR storage_key LIKE 'sample/%'

  UNION ALL
  SELECT 'compliance_schema.portal_credentials', count(*)::bigint, 'sample_* / SAMPLE-NOT-A-REAL-SECRET'
    FROM compliance_schema.portal_credentials
   WHERE portal_username LIKE 'sample_%' OR encrypted_password = 'SAMPLE-NOT-A-REAL-SECRET'

  UNION ALL
  SELECT 'compliance_schema.gst_filings', count(*)::bigint, 'SAMPLE-ARN-*'
    FROM compliance_schema.gst_filings
   WHERE acknowledgement_number LIKE 'SAMPLE-ARN-%'

  UNION ALL
  SELECT 'compliance_schema.tds_returns', count(*)::bigint, 'SAMPLE-ACK-*'
    FROM compliance_schema.tds_returns
   WHERE ack_no LIKE 'SAMPLE-ACK-%'

  UNION ALL
  SELECT 'notice_schema.notices', count(*)::bigint, 'SAMPLE/* notice_no'
    FROM notice_schema.notices
   WHERE notice_no LIKE 'SAMPLE/%'

  UNION ALL
  SELECT 'notice_schema.notice_responses', count(*)::bigint, 'SAMPLE-REPLY-*'
    FROM notice_schema.notice_responses
   WHERE ack_no LIKE 'SAMPLE-REPLY-%'

  UNION ALL
  SELECT 'billing_schema.payments', count(*)::bigint, 'NEFT-SAMPLE-*'
    FROM billing_schema.payments
   WHERE reference LIKE 'NEFT-SAMPLE-%'

  UNION ALL
  SELECT 'communication_schema.messages', count(*)::bigint, 'test-* external_ref or *.test address'
    FROM communication_schema.messages
   WHERE external_ref LIKE 'test-%' OR lower(coalesce(external_address, '')) LIKE '%.test'

  UNION ALL
  SELECT 'communication_schema.conversations', count(*)::bigint, '*.test external_address'
    FROM communication_schema.conversations
   WHERE lower(coalesce(external_address, '')) LIKE '%.test'

  UNION ALL
  SELECT 'security_schema.audit_logs', count(*)::bigint, 'RFC5737 192.0.2.10 / Sample browser'
    FROM security_schema.audit_logs
   WHERE ip_address = '192.0.2.10'::inet OR device_info = 'Sample browser'
),
text_scan AS MATERIALIZED (
  SELECT
    col.table_schema::text || '.' || col.table_name::text AS table_name,
    col.column_name::text AS column_name,
    (xpath('/row/cnt/text()', q.x))[1]::text::bigint AS match_count,
    (xpath('/row/sample/text()', q.x))[1]::text AS sample_value
  FROM information_schema.columns col
  JOIN table_counts tc
    ON tc.schema_name = col.table_schema::text
   AND tc.table_name  = col.table_name::text
   AND tc.row_count > 0
  CROSS JOIN LATERAL (
    SELECT query_to_xml(
      format(
        'SELECT count(*) AS cnt, min(left(%1$I::text, 120)) AS sample FROM %2$I.%3$I WHERE %1$I::text ~* %4$L',
        col.column_name, col.table_schema, col.table_name,
        '(@auditlens\.demo|@lotus\.demo|@banyan\.demo|\.example\b|\.test\b|DOC-SAMPLE-|SAMPLE-ARN-|SAMPLE-ACK-|SAMPLE-REPLY-|SAMPLE-NOT-A-REAL-SECRET|NEFT-SAMPLE-|sample-no-bucket|gAAAAA-sample|Sample Bank|Sample browser|192\.0\.2\.10|unknown-sender\.test|lorem ipsum|\bdummy\b|\bplaceholder\b)'
      ), false, true, ''
    ) AS x
  ) q
  WHERE col.data_type IN ('text', 'character varying', 'character', 'jsonb', 'inet')
)
SELECT * FROM (
  SELECT
    '0_SUMMARY' AS section,
    'VERDICT' AS table_or_object,
    (SELECT coalesce(sum(match_count), 0) FROM mock_findings)
      + (SELECT coalesce(sum(match_count), 0) FROM text_scan WHERE match_count > 0) AS count,
    CASE
      WHEN (SELECT coalesce(sum(match_count), 0) FROM mock_findings) = 0
       AND (SELECT coalesce(sum(match_count), 0) FROM text_scan WHERE match_count > 0) = 0
      THEN 'CLEAN: No verified mock, seed, dummy, or placeholder data detected across ' ||
           (SELECT count(*) FROM table_counts) || ' tables (' ||
           (SELECT count(*) FROM table_counts WHERE row_count > 0) || ' populated).'
      ELSE 'MOCK DATA FOUND: See 1_MOCK_SIGNATURE and 2_FULL_TEXT_SCAN rows below.'
    END AS details

  UNION ALL
  SELECT '1_MOCK_SIGNATURE', table_name, match_count, detail
    FROM mock_findings
   WHERE match_count > 0

  UNION ALL
  SELECT '2_FULL_TEXT_SCAN', table_name || '.' || column_name, match_count, sample_value
    FROM text_scan
   WHERE match_count > 0

  UNION ALL
  SELECT '3_POPULATED_TABLE', schema_name || '.' || table_name, row_count, 'non-empty table'
    FROM table_counts
   WHERE row_count > 0

  UNION ALL
  SELECT '4_REFERENCE_CHECK', 'core_schema.tenants (non-mock)', 1,
         tenant_code || ' | ' || company_name || ' | status=' || status
    FROM core_schema.tenants
   WHERE tenant_code NOT IN ('DEMO', 'LOTUS', 'BANYAN', 'T3')

  UNION ALL
  SELECT '4_REFERENCE_CHECK', 'billing_schema.subscription_plans', count(*),
         coalesce(string_agg(plan_code, ', ' ORDER BY plan_code), 'none')
    FROM billing_schema.subscription_plans
) report
ORDER BY section, table_or_object;
