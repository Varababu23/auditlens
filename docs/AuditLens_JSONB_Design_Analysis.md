# AuditLens — JSON / JSONB Design Analysis

**Status: analysis + proposals; nothing executed.** Rule applied: JSONB only for genuinely nested/variable data; IDs, FKs, dates, amounts, statuses, user refs and frequently filtered attributes are relational columns.

## 1. Existing JSONB columns in the baseline (28, verified from DDL)
| Table | Column | Nullability |
|---|---|---|
| core_schema.roles | permissions | NN |
| compliance_schema.hsn_sac_master | keywords | null |
| billing_schema.subscription_plans | features | NN |
| core_schema.organizations | compliance_configuration | null |
| core_schema.organizations | communication_preferences | null |
| core_schema.client_notes | tags | null |
| core_schema.client_notes | communication_metadata | null |
| compliance_schema.gst_registrations | return_types | null |
| compliance_schema.tds_configurations | rule_configuration | null |
| audit_schema.audit_templates | clause_structure | NN |
| audit_schema.organization_clause_configurations | enabled_clauses | NN |
| audit_schema.organization_clause_configurations | disabled_clauses | null |
| audit_schema.organization_clause_configurations | custom_clauses | null |
| audit_schema.audit_questionnaires | options | null |
| document_schema.documents | extracted_data | null |
| document_schema.documents | tags | null |
| document_schema.file_processing_jobs | output_data | null |
| audit_schema.audit_clause_responses | response_data | NN |
| workflow_schema.tasks | workflow_data | null |
| security_schema.audit_logs | old_value | null |
| security_schema.audit_logs | new_value | null |
| security_schema.activity_logs | old_values | null |
| security_schema.activity_logs | new_values | null |
| system_schema.email_templates | variables | null |
| system_schema.report_templates | config | NN |
| system_schema.report_instances | parameters | null |
| system_schema.scheduled_jobs | config | null |
| system_schema.system_settings | value | NN |

Most are unused by any frontend field I could trace (e.g. `permissions`, `extracted_data`, `output_data`, `tags`). They are informational; no change proposed.

## 2. JSONB used by the approved plan, with evidence
| # | Column | FE source property | Structure (from FE types) | Why JSONB | Required? | Validation | Query/index need | Relational candidates |
|---|---|---|---|---|---|---|---|---|
| J1 | `organizations.communication_preferences` | `SettingsProfile`: `notifyFilingReminders, notifyDocRequests, notifyNoticeAlerts, clientPortalAccess, primaryCommMode, commWhatsAppEnabled, commEmailEnabled, commPortalEnabled, commInternalEnabled, whatsappNumber, whatsappAutoReply, emailPrimary, emailCc, emailAutoAck, portalInviteEmail, commPreferredLanguage, commBusinessHoursOnly` | flat set of 17 per-client preferences, changes with product | Optional | booleans, enum for `primaryCommMode` (`email|whatsapp|portal|internal`), email format | none now; GIN not needed | If the backend must *filter clients by channel* (e.g. all WhatsApp-enabled), promote `primaryCommMode` to a column. `whatsappNumber`/`emailPrimary` duplicate contact data — consider keeping them relational. **Decision DX1** |
| J2 | `organizations.compliance_configuration` | `settingsProfile.financialYear`, `moduleDocs{gst|tds|audit}[]{id,name,required}` | required-document lists per module: array of `{id,name,required}` | variable-length nested lists | Optional | `required` boolean; names non-empty | none | `financialYear` is a stable business attribute → better as a column or an `organization_registrations`-style row; flagged DX1 |
| J3 | `workflow_schema.tasks.workflow_data` | Work Center: `gstin, form_type, return_period, quarter, gst_filing_due`, reminder flags, module-specific fields | module-specific extras per `WorkType` | different shape per task kind | Optional | per task_type | none | `due_date`, `status`, `priority`, assignees are already relational. `gstin`/`quarter` duplicates could be columns if filtered (DX3) |
| J4 | `workflow_schema.approval_requests.payload` | Users approvals: `extraScreens`, new-user form fields | snapshot of a proposed user/permission change until approved | snapshot of arbitrary request | Required (default `{}`) | per `approval_type` | none | `approval_type`, `status`, `requested_by`, `target_user_id` are columns |
| J5 | `core_schema.organization_registrations.details` | onboarding steps 4–6: extra attributes of each registration (e.g. validity, scheme) | free attributes per registration type | varies by type | Optional | none | none | `registration_type`, `registration_number`, `valid_from/to` are columns |
| J6 | `audit_schema.audit_clause_responses.response_data` (existing) | `AuditPage` tax forms 3CA/3CB/3CD/3CE rows `TaxFormItem[]` | list of form rows with free sub-fields | per-form dynamic rows | Optional | `TaxFormItem` shape | none | clause id, status are relational |
| J7 | `system_schema.system_settings` value JSONB (existing) | SettingsPage firm settings | key/value | arbitrary settings | Required | key whitelist | unique `(scope, tenant_id, key)` (M011) | none |
| J8 | `compliance_schema.gst_registrations.return_types` (FilingConfig GSTINConfig, orphan) | `FilingConfigPage` | list of enabled return types per GSTIN | small list | Optional | enum of `GSTR1/3B/9…` | none | page is unrouted |

### Example payloads
```json
// J1 organizations.communication_preferences
{"primaryCommMode":"whatsapp","commWhatsAppEnabled":true,"commEmailEnabled":true,"commPortalEnabled":false,
 "commInternalEnabled":true,"notifyFilingReminders":true,"notifyDocRequests":true,"notifyNoticeAlerts":true,
 "whatsappNumber":"9XXXXXXXXX","emailPrimary":"a@firm.test","commPreferredLanguage":"en","commBusinessHoursOnly":false}
// J2 organizations.compliance_configuration
{"financialYear":"2025-26","requiredDocuments":{"gst":[{"id":"d1","name":"Sales register","required":true}],"tds":[],"audit":[]}}
// J4 approval_requests.payload
{"extraScreens":["gst","tds"],"user":{"full_name":"A B","email":"ab@firm.test","role":"article"}}
```

## 3. Things deliberately NOT stored as JSONB
Whole onboarding form (it maps to organizations, contacts, branches, registrations, GST/TDS config), GST sheets (typed tables, D4), reconciliation rows (typed tables), calendar/checklists/personal items (typed tables), chat message metadata (`subject`, `external_ref`, `sender_name` become columns, E-01).

## 4. Open points
Key names inside J1/J2/J3 are **not yet approved** (DX1). No GIN index is proposed because no filter query exists in the FE. No example payload is verified against a backend (none available).
