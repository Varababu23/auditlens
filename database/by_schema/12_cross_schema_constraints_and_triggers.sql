-- =====================================================================
-- 12_cross_schema_constraints_and_triggers.sql
-- All cross-schema foreign keys and cross-schema triggers across the 11 schemas.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: audit_clause_responses audit_clause_responses_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clause_responses audit_clause_responses_organization_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: audit_clause_responses audit_clause_responses_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clause_responses audit_clause_responses_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_clause_responses audit_clause_responses_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT audit_clause_responses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clauses audit_clauses_assigned_to_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clauses audit_clauses_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clauses audit_clauses_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_clauses audit_clauses_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clauses
    ADD CONSTRAINT audit_clauses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_assigned_auditor_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_assigned_auditor_id_fkey FOREIGN KEY (assigned_auditor_id) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_assigned_manager_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_assigned_manager_id_fkey FOREIGN KEY (assigned_manager_id) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_assigned_partner_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_assigned_partner_id_fkey FOREIGN KEY (assigned_partner_id) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_branch_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: audit_engagements audit_engagements_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_engagement_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_engagement_id_fkey FOREIGN KEY (engagement_id) REFERENCES core_schema.engagements(engagement_id);

--
-- Name: audit_engagements audit_engagements_organization_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: audit_engagements audit_engagements_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_engagements audit_engagements_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_engagements audit_engagements_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT audit_engagements_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_evidence audit_evidence_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_evidence audit_evidence_document_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: audit_evidence audit_evidence_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_evidence audit_evidence_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_evidence audit_evidence_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_evidence audit_evidence_verified_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_evidence
    ADD CONSTRAINT audit_evidence_verified_by_fkey FOREIGN KEY (verified_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_observations audit_observations_assigned_to_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: audit_observations audit_observations_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_observations audit_observations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_observations audit_observations_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_observations
    ADD CONSTRAINT audit_observations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_questionnaire_responses audit_questionnaire_responses_responded_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_questionnaire_responses
    ADD CONSTRAINT audit_questionnaire_responses_responded_by_fkey FOREIGN KEY (responded_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_sign_offs audit_sign_offs_signed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_sign_offs
    ADD CONSTRAINT audit_sign_offs_signed_by_fkey FOREIGN KEY (signed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_stages audit_stages_completed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_stages
    ADD CONSTRAINT audit_stages_completed_by_fkey FOREIGN KEY (completed_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_templates audit_templates_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates
    ADD CONSTRAINT audit_templates_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_working_papers audit_working_papers_document_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: audit_working_papers audit_working_papers_prepared_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_prepared_by_fkey FOREIGN KEY (prepared_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_working_papers audit_working_papers_reviewed_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_working_papers
    ADD CONSTRAINT audit_working_papers_reviewed_by_fkey FOREIGN KEY (reviewed_by) REFERENCES core_schema.users(user_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_branch_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_organization_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: custom_audit_clauses custom_audit_clauses_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT custom_audit_clauses_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_clause_responses fk_audit_clause_responses_client_of_firm; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_clause_responses
    ADD CONSTRAINT fk_audit_clause_responses_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: audit_engagements fk_audit_engagements_branch_of_client; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT fk_audit_engagements_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: audit_engagements fk_audit_engagements_org_tenant; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT fk_audit_engagements_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: audit_engagements fk_audit_engagements_same_engagement; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_engagements
    ADD CONSTRAINT fk_audit_engagements_same_engagement FOREIGN KEY (engagement_id, organization_id) REFERENCES core_schema.engagements(engagement_id, organization_id);

--
-- Name: audit_templates fk_audit_templates_created_by; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates
    ADD CONSTRAINT fk_audit_templates_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_templates fk_audit_templates_updated_by; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.audit_templates
    ADD CONSTRAINT fk_audit_templates_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: custom_audit_clauses fk_custom_audit_clauses_branch_of_client; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT fk_custom_audit_clauses_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: custom_audit_clauses fk_custom_audit_clauses_client_of_firm; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.custom_audit_clauses
    ADD CONSTRAINT fk_custom_audit_clauses_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: organization_clause_configurations fk_organization_clause_configurations_branch_of_client; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT fk_organization_clause_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: organization_clause_configurations fk_organization_clause_configurations_client_of_firm; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT fk_organization_clause_configurations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_branch_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_created_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_organization_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: organization_clause_configurations organization_clause_configurations_updated_by_fkey; Type: FK CONSTRAINT; Schema: audit_schema; Owner: -
--

ALTER TABLE ONLY audit_schema.organization_clause_configurations
    ADD CONSTRAINT organization_clause_configurations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: pan_ledger pan_ledger_reserved_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.pan_ledger
    ADD CONSTRAINT pan_ledger_reserved_by_fkey FOREIGN KEY (reserved_by) REFERENCES core_schema.users(user_id);

--
-- Name: pan_ledger pan_ledger_tenant_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.pan_ledger
    ADD CONSTRAINT pan_ledger_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: payments payments_recorded_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.payments
    ADD CONSTRAINT payments_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES core_schema.users(user_id);

--
-- Name: subscription_history subscription_history_changed_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_history
    ADD CONSTRAINT subscription_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id);

--
-- Name: subscription_invoices subscription_invoices_tenant_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscription_invoices
    ADD CONSTRAINT subscription_invoices_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: subscriptions subscriptions_created_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: subscriptions subscriptions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: subscriptions subscriptions_updated_by_fkey; Type: FK CONSTRAINT; Schema: billing_schema; Owner: -
--

ALTER TABLE ONLY billing_schema.subscriptions
    ADD CONSTRAINT subscriptions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: channel_settings channel_settings_tenant_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings
    ADD CONSTRAINT channel_settings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: conversation_participants conversation_participants_user_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT conversation_participants_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: conversations conversations_branch_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: conversations conversations_organization_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: conversations conversations_task_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: conversations conversations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: access_log fk_access_log_user; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.access_log
    ADD CONSTRAINT fk_access_log_user FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: message_attachments fk_attachments_doc_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT fk_attachments_doc_tenant FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: channel_settings fk_channel_settings_updated_by; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings
    ADD CONSTRAINT fk_channel_settings_updated_by FOREIGN KEY (updated_by, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: conversations fk_conversations_assigned_to; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_assigned_to FOREIGN KEY (assigned_to, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: conversations fk_conversations_branch_of_client; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: conversations fk_conversations_client_of_firm; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: conversations fk_conversations_created_by; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_created_by FOREIGN KEY (created_by, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: conversations fk_conversations_engagement; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT fk_conversations_engagement FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: messages fk_messages_document_request; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT fk_messages_document_request FOREIGN KEY (document_request_id) REFERENCES document_schema.document_requests(request_id);

--
-- Name: conversation_participants fk_participants_user_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT fk_participants_user_tenant FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: message_attachments message_attachments_document_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT message_attachments_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: messages messages_sender_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES core_schema.users(user_id);

--
-- Name: reminder_log reminder_log_request_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.reminder_log
    ADD CONSTRAINT reminder_log_request_id_fkey FOREIGN KEY (request_id) REFERENCES document_schema.document_requests(request_id);

--
-- Name: compliance_master fk_compliance_master_created_by; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.compliance_master
    ADD CONSTRAINT fk_compliance_master_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: compliance_master fk_compliance_master_updated_by; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.compliance_master
    ADD CONSTRAINT fk_compliance_master_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_filings fk_gst_filings_ack_doc; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT fk_gst_filings_ack_doc FOREIGN KEY (acknowledgement_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: gst_filings fk_gst_filings_import_doc; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT fk_gst_filings_import_doc FOREIGN KEY (import_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: gst_registrations fk_gst_registrations_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT fk_gst_registrations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: gst_registrations fk_gst_registrations_certificate; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT fk_gst_registrations_certificate FOREIGN KEY (certificate_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: gst_registrations fk_gst_registrations_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT fk_gst_registrations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: hsn_sac_master fk_hsn_sac_master_created_by; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.hsn_sac_master
    ADD CONSTRAINT fk_hsn_sac_master_created_by FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: hsn_sac_master fk_hsn_sac_master_updated_by; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.hsn_sac_master
    ADD CONSTRAINT fk_hsn_sac_master_updated_by FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations fk_organization_filing_configurations_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT fk_organization_filing_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: organization_filing_configurations fk_organization_filing_configurations_client_of_firm; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT fk_organization_filing_configurations_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: portal_credentials fk_portal_credentials_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT fk_portal_credentials_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: portal_credentials fk_portal_credentials_client_of_firm; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT fk_portal_credentials_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: reconciliation_runs fk_recon_runs_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT fk_recon_runs_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: reconciliation_runs fk_reconciliation_runs_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT fk_reconciliation_runs_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tds_configurations fk_tds_configurations_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT fk_tds_configurations_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tds_configurations fk_tds_configurations_certificate; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT fk_tds_configurations_certificate FOREIGN KEY (certificate_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: tds_configurations fk_tds_configurations_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT fk_tds_configurations_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: tds_returns fk_tds_returns_ack_doc; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_ack_doc FOREIGN KEY (acknowledgement_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: tds_returns fk_tds_returns_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tds_returns fk_tds_returns_fvu_doc; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_fvu_doc FOREIGN KEY (fvu_document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: tds_returns fk_tds_returns_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT fk_tds_returns_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: tds_transactions fk_tds_transactions_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT fk_tds_transactions_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tds_transactions fk_tds_transactions_client_of_firm; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT fk_tds_transactions_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: vendors fk_vendors_branch_of_client; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT fk_vendors_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: vendors fk_vendors_org_tenant; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT fk_vendors_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: gst_filings gst_filings_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_filings gst_filings_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: gst_filings gst_filings_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_filings
    ADD CONSTRAINT gst_filings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_registrations gst_registrations_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: gst_registrations gst_registrations_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: gst_registrations gst_registrations_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: gst_registrations gst_registrations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: gst_registrations gst_registrations_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.gst_registrations
    ADD CONSTRAINT gst_registrations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations organization_filing_configuration_default_approver_user_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configuration_default_approver_user_id_fkey FOREIGN KEY (default_approver_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations organization_filing_configuration_default_reviewer_user_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configuration_default_reviewer_user_id_fkey FOREIGN KEY (default_reviewer_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: organization_filing_configurations organization_filing_configurations_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.organization_filing_configurations
    ADD CONSTRAINT organization_filing_configurations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: portal_credentials portal_credentials_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: portal_credentials portal_credentials_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: portal_credentials portal_credentials_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: portal_credentials portal_credentials_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: portal_credentials portal_credentials_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.portal_credentials
    ADD CONSTRAINT portal_credentials_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: reconciliation_runs reconciliation_runs_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: reconciliation_runs reconciliation_runs_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: reconciliation_runs reconciliation_runs_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: reconciliation_runs reconciliation_runs_source_document_id_a_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_source_document_id_a_fkey FOREIGN KEY (source_document_id_a) REFERENCES document_schema.documents(document_id);

--
-- Name: reconciliation_runs reconciliation_runs_source_document_id_b_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_source_document_id_b_fkey FOREIGN KEY (source_document_id_b) REFERENCES document_schema.documents(document_id);

--
-- Name: reconciliation_runs reconciliation_runs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: reconciliation_runs reconciliation_runs_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.reconciliation_runs
    ADD CONSTRAINT reconciliation_runs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_configurations tds_configurations_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: tds_configurations tds_configurations_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_configurations tds_configurations_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: tds_configurations tds_configurations_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: tds_configurations tds_configurations_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_configurations
    ADD CONSTRAINT tds_configurations_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_returns tds_returns_assigned_to_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: tds_returns tds_returns_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: tds_returns tds_returns_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: tds_returns tds_returns_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_returns
    ADD CONSTRAINT tds_returns_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: tds_transactions tds_transactions_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: tds_transactions tds_transactions_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: tds_transactions tds_transactions_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: tds_transactions tds_transactions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: tds_transactions tds_transactions_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.tds_transactions
    ADD CONSTRAINT tds_transactions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: vendors vendors_branch_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: vendors vendors_created_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: vendors vendors_organization_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: vendors vendors_tenant_id_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: vendors vendors_updated_by_fkey; Type: FK CONSTRAINT; Schema: compliance_schema; Owner: -
--

ALTER TABLE ONLY compliance_schema.vendors
    ADD CONSTRAINT vendors_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: organization_registrations fk_org_registrations_document; Type: FK CONSTRAINT; Schema: core_schema; Owner: -
--

ALTER TABLE ONLY core_schema.organization_registrations
    ADD CONSTRAINT fk_org_registrations_document FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: document_folders document_folders_branch_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: document_folders document_folders_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_folders document_folders_organization_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: document_folders document_folders_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: document_requests document_requests_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: document_requests document_requests_branch_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: document_requests document_requests_organization_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: document_requests document_requests_requested_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_requests document_requests_task_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: document_requests document_requests_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: document_versions document_versions_approved_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_approved_by_fkey FOREIGN KEY (approved_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_versions document_versions_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_versions document_versions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: document_versions document_versions_updated_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_versions document_versions_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id);

--
-- Name: documents documents_branch_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: documents documents_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: documents documents_organization_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: documents documents_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: documents documents_updated_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: documents documents_uploaded_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_uploaded_by_fkey FOREIGN KEY (uploaded_by) REFERENCES core_schema.users(user_id);

--
-- Name: file_processing_jobs file_processing_jobs_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: file_processing_jobs file_processing_jobs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: file_processing_jobs file_processing_jobs_updated_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: document_folders fk_document_folders_branch_of_client; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT fk_document_folders_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: document_folders fk_document_folders_client_of_firm; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT fk_document_folders_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: document_requests fk_document_requests_branch_of_client; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT fk_document_requests_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: document_requests fk_document_requests_client_of_firm; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT fk_document_requests_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: documents fk_documents_branch_of_client; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT fk_documents_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: documents fk_documents_financial_year; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT fk_documents_financial_year FOREIGN KEY (tenant_id, financial_year) REFERENCES core_schema.financial_years(tenant_id, year_code);

--
-- Name: documents fk_documents_org_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT fk_documents_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: documents fk_documents_owner_user; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT fk_documents_owner_user FOREIGN KEY (owner_user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: parquet_files fk_parquet_client; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT fk_parquet_client FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: parquet_files fk_parquet_files_conv_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT fk_parquet_files_conv_tenant FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id);

--
-- Name: parquet_record_refs fk_parquet_ref_msg_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT fk_parquet_ref_msg_tenant FOREIGN KEY (message_id, tenant_id) REFERENCES communication_schema.messages(message_id, tenant_id);

--
-- Name: parquet_files fk_parquet_user; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT fk_parquet_user FOREIGN KEY (owner_user_id, tenant_id) REFERENCES core_schema.users(user_id, tenant_id);

--
-- Name: parquet_files fk_parquet_year; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT fk_parquet_year FOREIGN KEY (tenant_id, financial_year) REFERENCES core_schema.financial_years(tenant_id, year_code);

--
-- Name: parquet_files parquet_files_created_by_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT parquet_files_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: parquet_files parquet_files_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT parquet_files_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: parquet_record_refs parquet_record_refs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT parquet_record_refs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: notices fk_notices_branch_of_client; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT fk_notices_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: notices fk_notices_org_tenant; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT fk_notices_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: notice_responses notice_responses_document_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses
    ADD CONSTRAINT notice_responses_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: notice_responses notice_responses_filed_by_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses
    ADD CONSTRAINT notice_responses_filed_by_fkey FOREIGN KEY (filed_by) REFERENCES core_schema.users(user_id);

--
-- Name: notice_workflow_history notice_workflow_history_changed_by_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_workflow_history
    ADD CONSTRAINT notice_workflow_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id);

--
-- Name: notices notices_assigned_to_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: notices notices_branch_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: notices notices_organization_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: notices notices_tenant_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: firm_infrastructure firm_infrastructure_tenant_id_fkey; Type: FK CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure
    ADD CONSTRAINT firm_infrastructure_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: firm_infrastructure firm_infrastructure_updated_by_fkey; Type: FK CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.firm_infrastructure
    ADD CONSTRAINT firm_infrastructure_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: infrastructure_checks infrastructure_checks_checked_by_fkey; Type: FK CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.infrastructure_checks
    ADD CONSTRAINT infrastructure_checks_checked_by_fkey FOREIGN KEY (checked_by) REFERENCES core_schema.users(user_id);

--
-- Name: infrastructure_checks infrastructure_checks_tenant_id_fkey; Type: FK CONSTRAINT; Schema: platform_schema; Owner: -
--

ALTER TABLE ONLY platform_schema.infrastructure_checks
    ADD CONSTRAINT infrastructure_checks_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: activity_logs activity_logs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.activity_logs
    ADD CONSTRAINT activity_logs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: activity_logs activity_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.activity_logs
    ADD CONSTRAINT activity_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: audit_logs audit_logs_created_by_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_logs audit_logs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: audit_logs audit_logs_updated_by_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: audit_logs audit_logs_user_id_fkey; Type: FK CONSTRAINT; Schema: security_schema; Owner: -
--

ALTER TABLE ONLY security_schema.audit_logs
    ADD CONSTRAINT audit_logs_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: email_templates email_templates_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.email_templates
    ADD CONSTRAINT email_templates_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: report_instances fk_report_instances_document; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT fk_report_instances_document FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: report_instances report_instances_generated_by_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT report_instances_generated_by_fkey FOREIGN KEY (generated_by) REFERENCES core_schema.users(user_id);

--
-- Name: report_instances report_instances_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_instances
    ADD CONSTRAINT report_instances_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: report_templates report_templates_created_by_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_templates
    ADD CONSTRAINT report_templates_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: report_templates report_templates_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.report_templates
    ADD CONSTRAINT report_templates_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: scheduled_jobs scheduled_jobs_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.scheduled_jobs
    ADD CONSTRAINT scheduled_jobs_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: system_settings system_settings_tenant_id_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.system_settings
    ADD CONSTRAINT system_settings_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: system_settings system_settings_updated_by_fkey; Type: FK CONSTRAINT; Schema: system_schema; Owner: -
--

ALTER TABLE ONLY system_schema.system_settings
    ADD CONSTRAINT system_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: approval_requests approval_requests_requested_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id);

--
-- Name: approval_requests approval_requests_resolved_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id);

--
-- Name: approval_requests approval_requests_target_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_target_user_id_fkey FOREIGN KEY (target_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: approval_requests approval_requests_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: calendar_event_shares calendar_event_shares_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares
    ADD CONSTRAINT calendar_event_shares_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: calendar_events calendar_events_owner_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_events
    ADD CONSTRAINT calendar_events_owner_user_id_fkey FOREIGN KEY (owner_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: calendar_events calendar_events_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_events
    ADD CONSTRAINT calendar_events_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: checklist_assignees checklist_assignees_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_assignees
    ADD CONSTRAINT checklist_assignees_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: checklist_items checklist_items_done_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_items
    ADD CONSTRAINT checklist_items_done_by_fkey FOREIGN KEY (done_by) REFERENCES core_schema.users(user_id);

--
-- Name: checklists checklists_created_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: checklists checklists_organization_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: checklists checklists_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: comments comments_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments
    ADD CONSTRAINT comments_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: comments comments_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments
    ADD CONSTRAINT comments_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: checklists fk_checklists_client_of_firm; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT fk_checklists_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: notifications fk_notifications_branch_of_client; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT fk_notifications_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: notifications fk_notifications_client_of_firm; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT fk_notifications_client_of_firm FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: tasks fk_tasks_branch_of_client; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT fk_tasks_branch_of_client FOREIGN KEY (branch_id, organization_id) REFERENCES core_schema.branches(branch_id, organization_id);

--
-- Name: tasks fk_tasks_org_tenant; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT fk_tasks_org_tenant FOREIGN KEY (organization_id, tenant_id) REFERENCES core_schema.organizations(organization_id, tenant_id);

--
-- Name: notification_preferences notification_preferences_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notification_preferences
    ADD CONSTRAINT notification_preferences_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: notification_preferences notification_preferences_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notification_preferences
    ADD CONSTRAINT notification_preferences_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: notifications notifications_branch_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: notifications notifications_created_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: notifications notifications_organization_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: notifications notifications_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: notifications notifications_updated_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: notifications notifications_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: pending_actions pending_actions_assigned_to_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: pending_actions pending_actions_requested_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id);

--
-- Name: pending_actions pending_actions_resolved_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id);

--
-- Name: pending_actions pending_actions_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: personal_items personal_items_owner_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.personal_items
    ADD CONSTRAINT personal_items_owner_user_id_fkey FOREIGN KEY (owner_user_id) REFERENCES core_schema.users(user_id);

--
-- Name: personal_items personal_items_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.personal_items
    ADD CONSTRAINT personal_items_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: queries queries_assigned_to_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: queries queries_raised_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_raised_by_fkey FOREIGN KEY (raised_by) REFERENCES core_schema.users(user_id);

--
-- Name: queries queries_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: task_assignees task_assignees_assigned_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees
    ADD CONSTRAINT task_assignees_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES core_schema.users(user_id);

--
-- Name: task_assignees task_assignees_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees
    ADD CONSTRAINT task_assignees_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: task_extension_requests task_extension_requests_requested_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests
    ADD CONSTRAINT task_extension_requests_requested_by_fkey FOREIGN KEY (requested_by) REFERENCES core_schema.users(user_id);

--
-- Name: task_extension_requests task_extension_requests_resolved_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests
    ADD CONSTRAINT task_extension_requests_resolved_by_fkey FOREIGN KEY (resolved_by) REFERENCES core_schema.users(user_id);

--
-- Name: task_reminders task_reminders_user_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_reminders
    ADD CONSTRAINT task_reminders_user_id_fkey FOREIGN KEY (user_id) REFERENCES core_schema.users(user_id);

--
-- Name: task_status_history task_status_history_changed_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_status_history
    ADD CONSTRAINT task_status_history_changed_by_fkey FOREIGN KEY (changed_by) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_assigned_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_assigned_to_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_assigned_to_fkey FOREIGN KEY (assigned_to) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_audit_engagement_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_audit_engagement_id_fkey FOREIGN KEY (audit_engagement_id) REFERENCES audit_schema.audit_engagements(audit_engagement_id);

--
-- Name: tasks tasks_branch_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_branch_id_fkey FOREIGN KEY (branch_id) REFERENCES core_schema.branches(branch_id);

--
-- Name: tasks tasks_created_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_created_by_fkey FOREIGN KEY (created_by) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_escalated_to_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_escalated_to_fkey FOREIGN KEY (escalated_to) REFERENCES core_schema.users(user_id);

--
-- Name: tasks tasks_organization_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_organization_id_fkey FOREIGN KEY (organization_id) REFERENCES core_schema.organizations(organization_id);

--
-- Name: tasks tasks_tenant_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_tenant_id_fkey FOREIGN KEY (tenant_id) REFERENCES core_schema.tenants(tenant_id);

--
-- Name: tasks tasks_updated_by_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES core_schema.users(user_id);

--
-- Name: tenants trg_firm_infrastructure_default; Type: TRIGGER; Schema: core_schema; Owner: -
--

CREATE TRIGGER trg_firm_infrastructure_default AFTER INSERT ON core_schema.tenants FOR EACH ROW EXECUTE FUNCTION platform_schema.fn_firm_infrastructure_default();

COMMIT;
