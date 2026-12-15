-- =====================================================================
-- M018  Records can no longer be mixed between clients, audits or returns + missing lookup indexes
-- Run after 060. One transaction: any error (for example existing wrong links) leaves the database unchanged.
-- Adds rules and indexes only. No table, column or data is changed.
-- =====================================================================
BEGIN;

-- 1. Targets for the two-column links below
ALTER TABLE core_schema.branches ADD CONSTRAINT uq_branches_owner UNIQUE (branch_id, organization_id);
ALTER TABLE core_schema.engagements ADD CONSTRAINT uq_engagements_owner UNIQUE (engagement_id, organization_id);
ALTER TABLE compliance_schema.vendors ADD CONSTRAINT uq_vendors_owner UNIQUE (vendor_id, organization_id);
ALTER TABLE compliance_schema.tds_configurations ADD CONSTRAINT uq_tds_configurations_owner UNIQUE (tds_configuration_id, organization_id);
ALTER TABLE audit_schema.audit_clauses ADD CONSTRAINT uq_audit_clauses_owner UNIQUE (clause_id, audit_engagement_id);
ALTER TABLE audit_schema.audit_observations ADD CONSTRAINT uq_audit_observations_owner UNIQUE (observation_id, audit_engagement_id);
ALTER TABLE audit_schema.audit_stages ADD CONSTRAINT uq_audit_stages_owner UNIQUE (stage_id, audit_engagement_id);
ALTER TABLE audit_schema.audit_questionnaires ADD CONSTRAINT uq_audit_questionnaires_owner UNIQUE (questionnaire_id, audit_engagement_id);
ALTER TABLE compliance_schema.tds_challans ADD CONSTRAINT uq_tds_challans_owner UNIQUE (tds_challan_id, tds_return_id);

-- 2. A record's branch must belong to the record's client
ALTER TABLE audit_schema.audit_engagements ADD CONSTRAINT fk_audit_engagements_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE audit_schema.custom_audit_clauses ADD CONSTRAINT fk_custom_audit_clauses_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE audit_schema.organization_clause_configurations ADD CONSTRAINT fk_organization_clause_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE communication_schema.conversations ADD CONSTRAINT fk_conversations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE compliance_schema.gst_registrations ADD CONSTRAINT fk_gst_registrations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE compliance_schema.organization_filing_configurations ADD CONSTRAINT fk_organization_filing_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE compliance_schema.portal_credentials ADD CONSTRAINT fk_portal_credentials_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE compliance_schema.reconciliation_runs ADD CONSTRAINT fk_reconciliation_runs_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE compliance_schema.tds_configurations ADD CONSTRAINT fk_tds_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE compliance_schema.tds_returns ADD CONSTRAINT fk_tds_returns_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE compliance_schema.tds_transactions ADD CONSTRAINT fk_tds_transactions_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE compliance_schema.vendors ADD CONSTRAINT fk_vendors_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE core_schema.client_notes ADD CONSTRAINT fk_client_notes_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE core_schema.engagements ADD CONSTRAINT fk_engagements_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE core_schema.key_management_persons ADD CONSTRAINT fk_key_management_persons_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE core_schema.onboarding_status ADD CONSTRAINT fk_onboarding_status_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE core_schema.organization_addresses ADD CONSTRAINT fk_organization_addresses_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE core_schema.organization_bank_accounts ADD CONSTRAINT fk_organization_bank_accounts_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE core_schema.organization_contacts ADD CONSTRAINT fk_organization_contacts_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE core_schema.organization_registrations ADD CONSTRAINT fk_organization_registrations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE document_schema.document_folders ADD CONSTRAINT fk_document_folders_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE document_schema.document_requests ADD CONSTRAINT fk_document_requests_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE document_schema.documents ADD CONSTRAINT fk_documents_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE notice_schema.notices ADD CONSTRAINT fk_notices_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE workflow_schema.notifications ADD CONSTRAINT fk_notifications_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);
ALTER TABLE workflow_schema.tasks ADD CONSTRAINT fk_tasks_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches (branch_id, organization_id);

-- 3. A record's client must belong to the record's firm (the other tables already have this rule)
ALTER TABLE audit_schema.audit_clause_responses ADD CONSTRAINT fk_audit_clause_responses_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE audit_schema.custom_audit_clauses ADD CONSTRAINT fk_custom_audit_clauses_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE audit_schema.organization_clause_configurations ADD CONSTRAINT fk_organization_clause_configurations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE communication_schema.conversations ADD CONSTRAINT fk_conversations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE compliance_schema.organization_filing_configurations ADD CONSTRAINT fk_organization_filing_configurations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE compliance_schema.portal_credentials ADD CONSTRAINT fk_portal_credentials_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE compliance_schema.tds_transactions ADD CONSTRAINT fk_tds_transactions_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE core_schema.client_notes ADD CONSTRAINT fk_client_notes_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE core_schema.organization_bank_accounts ADD CONSTRAINT fk_organization_bank_accounts_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE core_schema.organization_contacts ADD CONSTRAINT fk_organization_contacts_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE document_schema.document_folders ADD CONSTRAINT fk_document_folders_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE document_schema.document_requests ADD CONSTRAINT fk_document_requests_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE workflow_schema.checklists ADD CONSTRAINT fk_checklists_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);
ALTER TABLE workflow_schema.notifications ADD CONSTRAINT fk_notifications_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations (organization_id, tenant_id);

-- 4. Linked records must belong to the same client, audit or TDS return
ALTER TABLE audit_schema.audit_engagements ADD CONSTRAINT fk_audit_engagements_same_engagement FOREIGN KEY (engagement_id, organization_id) REFERENCES core_schema.engagements (engagement_id, organization_id);
ALTER TABLE core_schema.client_notes ADD CONSTRAINT fk_client_notes_same_engagement FOREIGN KEY (engagement_id, organization_id) REFERENCES core_schema.engagements (engagement_id, organization_id);
ALTER TABLE compliance_schema.tds_transactions ADD CONSTRAINT fk_tds_transactions_same_vendor FOREIGN KEY (vendor_id, organization_id) REFERENCES compliance_schema.vendors (vendor_id, organization_id);
ALTER TABLE compliance_schema.tds_transactions ADD CONSTRAINT fk_tds_transactions_same_config FOREIGN KEY (tds_configuration_id, organization_id) REFERENCES compliance_schema.tds_configurations (tds_configuration_id, organization_id);
ALTER TABLE compliance_schema.tds_returns ADD CONSTRAINT fk_tds_returns_same_config FOREIGN KEY (tds_configuration_id, organization_id) REFERENCES compliance_schema.tds_configurations (tds_configuration_id, organization_id);
ALTER TABLE audit_schema.audit_clause_responses ADD CONSTRAINT fk_audit_clause_responses_same_clause FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses (clause_id, audit_engagement_id);
ALTER TABLE audit_schema.audit_observations ADD CONSTRAINT fk_audit_observations_same_clause FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses (clause_id, audit_engagement_id);
ALTER TABLE audit_schema.audit_evidence ADD CONSTRAINT fk_audit_evidence_same_clause FOREIGN KEY (clause_id, audit_engagement_id) REFERENCES audit_schema.audit_clauses (clause_id, audit_engagement_id);
ALTER TABLE audit_schema.audit_evidence ADD CONSTRAINT fk_audit_evidence_same_observation FOREIGN KEY (observation_id, audit_engagement_id) REFERENCES audit_schema.audit_observations (observation_id, audit_engagement_id);
ALTER TABLE audit_schema.audit_working_papers ADD CONSTRAINT fk_audit_working_papers_same_stage FOREIGN KEY (stage_id, audit_engagement_id) REFERENCES audit_schema.audit_stages (stage_id, audit_engagement_id);
ALTER TABLE audit_schema.audit_questionnaire_responses ADD CONSTRAINT fk_audit_questionnaire_responses_same_question FOREIGN KEY (questionnaire_id, audit_engagement_id) REFERENCES audit_schema.audit_questionnaires (questionnaire_id, audit_engagement_id);
ALTER TABLE compliance_schema.tds_deductee_details ADD CONSTRAINT fk_tds_deductee_details_same_challan FOREIGN KEY (tds_challan_id, tds_return_id) REFERENCES compliance_schema.tds_challans (tds_challan_id, tds_return_id);

-- 5. Indexes for links that had none (lists by client, task, filing, audit, ...)
CREATE INDEX ix_audit_clause_responses_audit_engagement ON audit_schema.audit_clause_responses (audit_engagement_id);
CREATE INDEX ix_audit_clause_responses_clause ON audit_schema.audit_clause_responses (clause_id);
CREATE INDEX ix_audit_clause_responses_organization ON audit_schema.audit_clause_responses (organization_id);
CREATE INDEX ix_audit_engagements_engagement ON audit_schema.audit_engagements (engagement_id);
CREATE INDEX ix_audit_evidence_clause ON audit_schema.audit_evidence (clause_id);
CREATE INDEX ix_audit_evidence_document ON audit_schema.audit_evidence (document_id);
CREATE INDEX ix_audit_evidence_observation ON audit_schema.audit_evidence (observation_id);
CREATE INDEX ix_audit_observations_clause ON audit_schema.audit_observations (clause_id);
CREATE INDEX ix_audit_questionnaire_responses_audit_engagement ON audit_schema.audit_questionnaire_responses (audit_engagement_id);
CREATE INDEX ix_audit_questionnaire_responses_questionnaire ON audit_schema.audit_questionnaire_responses (questionnaire_id);
CREATE INDEX ix_audit_questionnaires_audit_engagement ON audit_schema.audit_questionnaires (audit_engagement_id);
CREATE INDEX ix_audit_sign_offs_audit_engagement ON audit_schema.audit_sign_offs (audit_engagement_id);
CREATE INDEX ix_audit_working_papers_document ON audit_schema.audit_working_papers (document_id);
CREATE INDEX ix_audit_working_papers_stage ON audit_schema.audit_working_papers (stage_id);
CREATE INDEX ix_custom_audit_clauses_organization ON audit_schema.custom_audit_clauses (organization_id);
CREATE INDEX ix_organization_clause_configurations_organization ON audit_schema.organization_clause_configurations (organization_id);
CREATE INDEX ix_organization_clause_configurations_template ON audit_schema.organization_clause_configurations (template_id);
CREATE INDEX ix_subscription_invoices_subscription ON billing_schema.subscription_invoices (subscription_id);
CREATE INDEX ix_subscriptions_plan ON billing_schema.subscriptions (plan_id);
CREATE INDEX ix_conversations_task ON communication_schema.conversations (task_id);
CREATE INDEX ix_gst_challans_filing ON compliance_schema.gst_challans (filing_id);
CREATE INDEX ix_gst_tds_challans_filing ON compliance_schema.gst_tds_challans (filing_id);
CREATE INDEX ix_organization_filing_configurations_organization ON compliance_schema.organization_filing_configurations (organization_id);
CREATE INDEX ix_portal_credentials_organization ON compliance_schema.portal_credentials (organization_id);
CREATE INDEX ix_reconciliation_runs_organization ON compliance_schema.reconciliation_runs (organization_id);
CREATE INDEX ix_reconciliation_runs_source_document_a ON compliance_schema.reconciliation_runs (source_document_id_a);
CREATE INDEX ix_reconciliation_runs_source_document_b ON compliance_schema.reconciliation_runs (source_document_id_b);
CREATE INDEX ix_tds_configurations_organization ON compliance_schema.tds_configurations (organization_id);
CREATE INDEX ix_tds_deductee_details_tds_challan ON compliance_schema.tds_deductee_details (tds_challan_id);
CREATE INDEX ix_tds_returns_tds_configuration ON compliance_schema.tds_returns (tds_configuration_id);
CREATE INDEX ix_tds_transactions_organization ON compliance_schema.tds_transactions (organization_id);
CREATE INDEX ix_tds_transactions_tds_configuration ON compliance_schema.tds_transactions (tds_configuration_id);
CREATE INDEX ix_tds_transactions_vendor ON compliance_schema.tds_transactions (vendor_id);
CREATE INDEX ix_vendors_organization ON compliance_schema.vendors (organization_id);
CREATE INDEX ix_branches_organization ON core_schema.branches (organization_id);
CREATE INDEX ix_client_notes_engagement ON core_schema.client_notes (engagement_id);
CREATE INDEX ix_client_notes_organization ON core_schema.client_notes (organization_id);
CREATE INDEX ix_engagements_organization ON core_schema.engagements (organization_id);
CREATE INDEX ix_onboarding_status_organization ON core_schema.onboarding_status (organization_id);
CREATE INDEX ix_organization_addresses_organization ON core_schema.organization_addresses (organization_id);
CREATE INDEX ix_organization_bank_accounts_organization ON core_schema.organization_bank_accounts (organization_id);
CREATE INDEX ix_organization_contacts_organization ON core_schema.organization_contacts (organization_id);
CREATE INDEX ix_document_folders_organization ON document_schema.document_folders (organization_id);
CREATE INDEX ix_document_folders_parent_folder ON document_schema.document_folders (parent_folder_id);
CREATE INDEX ix_document_request_items_document ON document_schema.document_request_items (document_id);
CREATE INDEX ix_document_requests_organization ON document_schema.document_requests (organization_id);
CREATE INDEX ix_document_requests_task ON document_schema.document_requests (task_id);
CREATE INDEX ix_file_processing_jobs_document ON document_schema.file_processing_jobs (document_id);
CREATE INDEX ix_notice_responses_document ON notice_schema.notice_responses (document_id);
CREATE INDEX ix_notice_responses_notice ON notice_schema.notice_responses (notice_id);
CREATE INDEX ix_notice_workflow_history_notice ON notice_schema.notice_workflow_history (notice_id);
CREATE INDEX ix_notices_organization ON notice_schema.notices (organization_id);
CREATE INDEX ix_report_instances_template ON system_schema.report_instances (template_id);
CREATE INDEX ix_checklist_items_sub_head ON workflow_schema.checklist_items (sub_head_id);
CREATE INDEX ix_checklist_sub_heads_checklist ON workflow_schema.checklist_sub_heads (checklist_id);
CREATE INDEX ix_checklists_organization ON workflow_schema.checklists (organization_id);
CREATE INDEX ix_checklists_task ON workflow_schema.checklists (task_id);
CREATE INDEX ix_comments_parent_comment ON workflow_schema.comments (parent_comment_id);
CREATE INDEX ix_notifications_organization ON workflow_schema.notifications (organization_id);
CREATE INDEX ix_pending_actions_task ON workflow_schema.pending_actions (task_id);
CREATE INDEX ix_queries_task ON workflow_schema.queries (task_id);
CREATE INDEX ix_task_extension_requests_task ON workflow_schema.task_extension_requests (task_id);
CREATE INDEX ix_task_reminders_task ON workflow_schema.task_reminders (task_id);
CREATE INDEX ix_task_status_history_task ON workflow_schema.task_status_history (task_id);
CREATE INDEX ix_tasks_audit_engagement ON workflow_schema.tasks (audit_engagement_id);

COMMIT;
