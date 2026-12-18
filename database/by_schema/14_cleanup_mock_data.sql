-- =====================================================================
-- 14_cleanup_mock_data.sql
-- AuditLens: Safe Transactional Mock & Seed Data Removal Script
-- Preserves: All 11 schemas & 111 tables (DDL, constraints, indexes, triggers),
--            core_schema.roles, and any tenants listed in _keep_tenant_codes.
-- Take a backup before running:
--   pg_dump -h <host> -p <port> -U <user> -d <db> -Fc -f pre_cleanup.dump
-- =====================================================================
BEGIN;

DO $cleanup$
DECLARE
  -- Add any real firm codes to preserve (default keeps PLATFORM owner only; set '{}' to wipe all tenants)
  _keep_tenant_codes text[] := ARRAY['PLATFORM'];
  -- Keep subscription_plans (true recommended if creating new firms via Platform UI; set false to wipe plans too)
  _keep_plans        boolean := true;

  _wipe_tenants uuid[];
  _wipe_users   uuid[];
  _wipe_orgs    uuid[];
  _wipe_filings uuid[];
  _wipe_tds_ret uuid[];
  _wipe_audits  uuid[];
  _wipe_recons  uuid[];
  _wipe_tasks   uuid[];
  _wipe_checks  uuid[];
  _wipe_events  uuid[];
  _wipe_notices uuid[];
  _wipe_reqs    uuid[];
  _row_count    bigint;
  _total        bigint := 0;
  _ambiguous    text;
BEGIN
  SELECT COALESCE(array_agg(tenant_id), '{}')
    INTO _wipe_tenants
    FROM core_schema.tenants
   WHERE NOT (tenant_code = ANY(_keep_tenant_codes));

  SELECT COALESCE(array_agg(user_id), '{}')
    INTO _wipe_users
    FROM core_schema.users
   WHERE tenant_id = ANY(_wipe_tenants);

  SELECT string_agg(t.tenant_code || ' (' || t.company_name || ')', ', ')
    INTO _ambiguous
    FROM core_schema.tenants t
   WHERE t.tenant_code = ANY(_keep_tenant_codes)
     AND (t.created_by = ANY(_wipe_users) OR t.updated_by = ANY(_wipe_users));
  IF _ambiguous IS NOT NULL THEN
    RAISE EXCEPTION 'Aborted: kept tenant(s) reference user(s) scheduled for removal: %', _ambiguous;
  END IF;

  SELECT COALESCE(array_agg(organization_id), '{}')     INTO _wipe_orgs    FROM core_schema.organizations          WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(filing_id), '{}')           INTO _wipe_filings FROM compliance_schema.gst_filings       WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(tds_return_id), '{}')       INTO _wipe_tds_ret FROM compliance_schema.tds_returns       WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(audit_engagement_id), '{}') INTO _wipe_audits  FROM audit_schema.audit_engagements      WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(run_id), '{}')              INTO _wipe_recons  FROM compliance_schema.reconciliation_runs WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(task_id), '{}')             INTO _wipe_tasks   FROM workflow_schema.tasks               WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(checklist_id), '{}')        INTO _wipe_checks  FROM workflow_schema.checklists          WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(event_id), '{}')            INTO _wipe_events  FROM workflow_schema.calendar_events     WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(notice_id), '{}')           INTO _wipe_notices FROM notice_schema.notices               WHERE tenant_id = ANY(_wipe_tenants);
  SELECT COALESCE(array_agg(request_id), '{}')          INTO _wipe_reqs    FROM document_schema.document_requests   WHERE tenant_id = ANY(_wipe_tenants);

  -- 1. Break self-referential & preserved-table nullable FKs
  UPDATE workflow_schema.comments         SET parent_comment_id = NULL WHERE tenant_id = ANY(_wipe_tenants) AND parent_comment_id IS NOT NULL;
  UPDATE document_schema.document_folders SET parent_folder_id  = NULL WHERE tenant_id = ANY(_wipe_tenants) AND parent_folder_id  IS NOT NULL;
  UPDATE core_schema.users                SET reports_to = NULL, created_by = NULL, updated_by = NULL
   WHERE user_id = ANY(_wipe_users) OR reports_to = ANY(_wipe_users) OR created_by = ANY(_wipe_users) OR updated_by = ANY(_wipe_users);
  UPDATE core_schema.tenants              SET created_by = NULL, updated_by = NULL WHERE tenant_id = ANY(_wipe_tenants);
  UPDATE core_schema.roles                SET created_by = NULL, updated_by = NULL WHERE created_by = ANY(_wipe_users) OR updated_by = ANY(_wipe_users);
  UPDATE system_schema.system_settings    SET updated_by = NULL WHERE updated_by = ANY(_wipe_users);

  -- 2. Delete in topological FK order (children -> parents)
  -- Workflow
  DELETE FROM workflow_schema.task_status_history       WHERE task_id = ANY(_wipe_tasks);     GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.task_reminders            WHERE task_id = ANY(_wipe_tasks);     GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.task_extension_requests   WHERE task_id = ANY(_wipe_tasks);     GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.task_assignees            WHERE task_id = ANY(_wipe_tasks);     GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.pending_actions           WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.queries                   WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.comments                  WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.checklist_items
   WHERE sub_head_id IN (SELECT sub_head_id FROM workflow_schema.checklist_sub_heads WHERE checklist_id = ANY(_wipe_checks));
  GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.checklist_sub_heads       WHERE checklist_id = ANY(_wipe_checks); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.checklist_assignees       WHERE checklist_id = ANY(_wipe_checks); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.checklists                WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.calendar_event_shares     WHERE event_id = ANY(_wipe_events);   GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.calendar_events           WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.personal_items            WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.notification_preferences  WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.notifications             WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.approval_requests         WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- Notices
  DELETE FROM notice_schema.notice_workflow_history     WHERE notice_id = ANY(_wipe_notices); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM notice_schema.notice_responses            WHERE notice_id = ANY(_wipe_notices); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM notice_schema.notices                     WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- Audit
  DELETE FROM audit_schema.audit_evidence                   WHERE tenant_id = ANY(_wipe_tenants);          GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_clause_responses           WHERE tenant_id = ANY(_wipe_tenants);          GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_observations               WHERE tenant_id = ANY(_wipe_tenants);          GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_clauses                    WHERE tenant_id = ANY(_wipe_tenants);          GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_working_papers             WHERE audit_engagement_id = ANY(_wipe_audits); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_questionnaire_responses    WHERE audit_engagement_id = ANY(_wipe_audits); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_questionnaires             WHERE audit_engagement_id = ANY(_wipe_audits); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_risk_assessments           WHERE audit_engagement_id = ANY(_wipe_audits); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_sign_offs                  WHERE audit_engagement_id = ANY(_wipe_audits); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_stages                     WHERE audit_engagement_id = ANY(_wipe_audits); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.organization_clause_configurations WHERE tenant_id = ANY(_wipe_tenants);        GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.custom_audit_clauses             WHERE tenant_id = ANY(_wipe_tenants);          GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_templates                  WHERE tenant_id = ANY(_wipe_tenants) OR tenant_id IS NULL; GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- Compliance
  DELETE FROM compliance_schema.gst_reconciliation_items     WHERE run_id = ANY(_wipe_recons);           GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.tds_reconciliation_items     WHERE run_id = ANY(_wipe_recons);           GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.reconciliation_runs          WHERE tenant_id = ANY(_wipe_tenants);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_challans                 WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_tds_challans             WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_3b_entries        WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_annual_entries    WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_b2b_invoices      WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_b2cl_invoices     WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_b2cs_items        WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_credit_debit_notes WHERE filing_id = ANY(_wipe_filings);      GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_documents_issued  WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_exempt_supplies   WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_return_hsn_summary       WHERE filing_id = ANY(_wipe_filings);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_filings                  WHERE tenant_id = ANY(_wipe_tenants);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.gst_registrations            WHERE tenant_id = ANY(_wipe_tenants);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.tds_deductee_details         WHERE tds_return_id = ANY(_wipe_tds_ret);   GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.tds_challans                 WHERE tds_return_id = ANY(_wipe_tds_ret);   GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.tds_returns                  WHERE tenant_id = ANY(_wipe_tenants);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.tds_transactions             WHERE tenant_id = ANY(_wipe_tenants);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.tds_configurations           WHERE tenant_id = ANY(_wipe_tenants);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.vendors                      WHERE tenant_id = ANY(_wipe_tenants);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.organization_filing_configurations WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.portal_credentials           WHERE tenant_id = ANY(_wipe_tenants);       GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- Communication, Parquet & Document Requests
  DELETE FROM communication_schema.reminder_log              WHERE request_id = ANY(_wipe_reqs);   GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM communication_schema.message_attachments       WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM communication_schema.access_log                WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM communication_schema.conversation_participants WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM document_schema.parquet_record_refs            WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM document_schema.parquet_files                  WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM communication_schema.messages                  WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM communication_schema.conversations             WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM communication_schema.channel_settings          WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM document_schema.document_request_items         WHERE request_id = ANY(_wipe_reqs);   GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM document_schema.document_requests              WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- Client Notes, Tasks, Audit Engagements, Engagements
  DELETE FROM core_schema.client_notes                       WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM workflow_schema.tasks                          WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM audit_schema.audit_engagements                 WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.engagements                        WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- System & Security
  DELETE FROM system_schema.report_instances
   WHERE tenant_id = ANY(_wipe_tenants)
      OR template_id IN (SELECT template_id FROM system_schema.report_templates WHERE tenant_id IS NULL);
  GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM system_schema.report_templates                 WHERE tenant_id = ANY(_wipe_tenants) OR tenant_id IS NULL; GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM system_schema.email_templates                  WHERE tenant_id = ANY(_wipe_tenants) OR tenant_id IS NULL; GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM system_schema.scheduled_jobs                   WHERE tenant_id = ANY(_wipe_tenants) OR tenant_id IS NULL; GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM system_schema.system_settings                  WHERE tenant_id = ANY(_wipe_tenants) OR tenant_id IS NULL; GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM security_schema.activity_logs                  WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM security_schema.audit_logs                     WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- Documents & Organization Children
  DELETE FROM core_schema.organization_registrations         WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM document_schema.file_processing_jobs           WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM document_schema.document_versions              WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM document_schema.documents                      WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM document_schema.document_folders               WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.key_management_persons             WHERE organization_id = ANY(_wipe_orgs); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.onboarding_status                  WHERE organization_id = ANY(_wipe_orgs); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.organization_addresses             WHERE organization_id = ANY(_wipe_orgs); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.organization_bank_accounts         WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.organization_contacts              WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.user_organizations                 WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- Billing & Platform
  DELETE FROM billing_schema.pan_ledger                      WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM billing_schema.payments                        WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM billing_schema.subscription_history            WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM billing_schema.subscription_invoices           WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM billing_schema.subscriptions                   WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM platform_schema.infrastructure_checks          WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM platform_schema.firm_infrastructure            WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- Users, Branches, Organizations, Financial Years, Tenants
  DELETE FROM core_schema.user_invitations                   WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.user_mfa                           WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.user_permissions                   WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.user_sessions                      WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.branches                           WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.organizations                      WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.financial_years                    WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.users                              WHERE user_id = ANY(_wipe_users);     GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM core_schema.tenants                            WHERE tenant_id = ANY(_wipe_tenants); GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  -- 3. Sample tax masters
  DELETE FROM compliance_schema.compliance_master;   GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.hsn_sac_master;      GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  DELETE FROM compliance_schema.tds_section_master;  GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;

  IF NOT _keep_plans THEN
    DELETE FROM billing_schema.subscription_plans p
     WHERE NOT EXISTS (SELECT 1 FROM billing_schema.subscriptions s WHERE s.plan_id = p.plan_id);
    GET DIAGNOSTICS _row_count = ROW_COUNT; _total := _total + _row_count;
  END IF;

  RAISE NOTICE 'Cleanup complete: % row(s) deleted.', _total;
END
$cleanup$;

COMMIT;
