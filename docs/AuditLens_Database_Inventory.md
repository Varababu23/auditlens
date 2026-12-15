# AuditLens — Database Inventory (reconstructed statically from `POSTRE SQL TABLES AUDIT.sql`)

Method: Python parser over the SQL text (script: `scratchpad/inv.py`). **No SQL was executed.** `Create_All_Tables.sql` is byte-identical to this file (`cmp` = identical). `Schemas_Creation.sql` = the 10 `CREATE SCHEMA` lines + `CREATE EXTENSION pgcrypto`.

**Totals:** 77 tables, 1277 columns, 10 schemas, 1 extension (`pgcrypto`). Indexes/triggers/views/functions/sequences declared: none (UNIQUE/PK constraints only create implicit indexes).

## Schemas

| Schema | Tables |
|---|---|
| audit_schema | 14 |
| billing_schema | 3 |
| communication_schema | 4 |
| compliance_schema | 17 |
| core_schema | 14 |
| document_schema | 6 |
| notice_schema | 3 |
| security_schema | 2 |
| system_schema | 5 |
| workflow_schema | 9 |

> Verification note: the earlier Phase 2 report counts (77 tables; core 14, compliance 17, audit 14, document 6, workflow 9, notice 3, communication 4, security 2, billing 3, system 5) are **confirmed** by this parse.


## audit_schema

### audit_schema.audit_templates  _[n/a]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| template_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | Y |  |  | core_schema.tenants.tenant_id |  |
| template_code | VARCHAR(50) | N |  |  |  |  |
| template_name | VARCHAR(255) | N |  |  |  |  |
| audit_type | VARCHAR(50) | N |  |  |  |  |
| description | TEXT | Y |  |  |  |  |
| clause_structure | JSONB | N | '{}' |  |  |  |
| is_system | BOOLEAN | N | FALSE |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| created_by | UUID | Y |  |  |  |  |
| updated_by | UUID | Y |  |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_audit_templates_code UNIQUE (template_code)`

### audit_schema.audit_engagements  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| audit_engagement_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | N |  |  | core_schema.branches.branch_id |  |
| engagement_id | UUID | N |  |  | core_schema.engagements.engagement_id |  |
| audit_code | VARCHAR(50) | N |  |  |  |  |
| audit_name | VARCHAR(255) | N |  |  |  |  |
| audit_type | VARCHAR(50) | N |  |  |  |  |
| financial_year | VARCHAR(20) | N |  |  |  |  |
| audit_period_from | DATE | N |  |  |  |  |
| audit_period_to | DATE | N |  |  |  |  |
| internal_audit_required | BOOLEAN | N |  |  |  |  |
| statutory_audit_required | BOOLEAN | N |  |  |  |  |
| tax_audit_required | BOOLEAN | N |  |  |  |  |
| concurrent_audit_required | BOOLEAN | N |  |  |  |  |
| previous_auditor_name | VARCHAR(255) | Y |  |  |  |  |
| last_audit_date | DATE | Y |  |  |  |  |
| assigned_partner_id | UUID | Y |  |  | core_schema.users.user_id |  |
| assigned_manager_id | UUID | Y |  |  | core_schema.users.user_id |  |
| assigned_auditor_id | UUID | Y |  |  | core_schema.users.user_id |  |
| risk_level | VARCHAR(20) | N |  |  |  |  |
| risk_score | NUMERIC(5,2) | Y |  |  |  |  |
| audit_status | VARCHAR(30) | N |  |  |  |  |
| completion_percentage | NUMERIC(5,2) | N |  |  |  |  |
| review_status | VARCHAR(30) | N |  |  |  |  |
| reviewed_by | UUID | Y |  |  | core_schema.users.user_id |  |
| reviewed_at | TIMESTAMPTZ | Y |  |  |  |  |
| start_date | DATE | N |  |  |  |  |
| target_completion_date | DATE | Y |  |  |  |  |
| actual_completion_date | DATE | Y |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_audit_engagements_audit_code UNIQUE (audit_code)`

### audit_schema.custom_audit_clauses  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| custom_clause_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| audit_type | VARCHAR(50) | N |  |  |  |  |
| financial_year | VARCHAR(20) | N |  |  |  |  |
| clause_code | VARCHAR(50) | N |  |  |  |  |
| clause_title | VARCHAR(255) | N |  |  |  |  |
| clause_description | TEXT | Y |  |  |  |  |
| audit_area | VARCHAR(100) | Y |  |  |  |  |
| risk_category | VARCHAR(50) | Y |  |  |  |  |
| mandatory_flag | BOOLEAN | N |  |  |  |  |
| expected_evidence | TEXT | Y |  |  |  |  |
| clause_order | INTEGER | Y |  |  |  |  |
| status | VARCHAR(30) | N |  |  |  |  |
| created_by | UUID | N |  |  | core_schema.users.user_id |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_custom_audit_clauses_clause_code UNIQUE (clause_code)`

### audit_schema.organization_clause_configurations  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| config_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| template_id | UUID | N |  |  | audit_schema.audit_templates.template_id |  |
| audit_type | VARCHAR(50) | N |  |  |  |  |
| financial_year | VARCHAR(20) | N |  |  |  |  |
| enabled_clauses | JSONB | N |  |  |  |  |
| disabled_clauses | JSONB | Y |  |  |  |  |
| custom_clauses | JSONB | Y |  |  |  |  |
| configuration_version | INTEGER | N |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_by | UUID | N |  |  | core_schema.users.user_id |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### audit_schema.audit_clauses  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| clause_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| clause_number | VARCHAR(50) | N |  |  |  |  |
| clause_title | VARCHAR(255) | N |  |  |  |  |
| clause_description | TEXT | Y |  |  |  |  |
| audit_area | VARCHAR(100) | N |  |  |  |  |
| risk_category | VARCHAR(50) | Y |  |  |  |  |
| mandatory_flag | BOOLEAN | N |  |  |  |  |
| expected_evidence | TEXT | Y |  |  |  |  |
| assigned_to | UUID | Y |  |  | core_schema.users.user_id |  |
| due_date | DATE | Y |  |  |  |  |
| clause_status | VARCHAR(30) | N |  |  |  |  |
| completion_percentage | NUMERIC(5,2) | N |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### audit_schema.audit_stages  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| stage_id | UUID | N | gen_random_uuid() | PK |  |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| stage_name | VARCHAR(100) | N |  |  |  |  |
| stage_order | SMALLINT | N |  |  |  |  |
| status | VARCHAR(15) | N | 'not_started' |  |  | status IN ('not_started', 'in_progress', 'completed', 'na') |
| completed_by | UUID | Y |  |  | core_schema.users.user_id |  |
| completed_at | TIMESTAMPTZ | Y |  |  |  |  |
| notes | TEXT | Y |  |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |

### audit_schema.audit_questionnaires  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| questionnaire_id | UUID | N | gen_random_uuid() | PK |  |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| section | VARCHAR(100) | Y |  |  |  |  |
| question_text | TEXT | N |  |  |  |  |
| question_type | VARCHAR(15) | N |  |  |  | question_type IN ('yes_no', 'text', 'multiple') |
| options | JSONB | Y |  |  |  |  |

### audit_schema.audit_risk_assessments  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| assessment_id | UUID | N | gen_random_uuid() | PK |  |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| area | VARCHAR(100) | N |  |  |  |  |
| inherent_risk | VARCHAR(10) | Y |  |  |  | inherent_risk IN ('low', 'medium', 'high') |
| control_risk | VARCHAR(10) | Y |  |  |  | control_risk IN ('low', 'medium', 'high') |
| detection_risk | VARCHAR(10) | Y |  |  |  | detection_risk IN ('low', 'medium', 'high') |
| overall_risk | VARCHAR(10) | Y |  |  |  | overall_risk IN ('low', 'medium', 'high', 'critical') |
| remarks | TEXT | Y |  |  |  |  |

### audit_schema.audit_clause_responses  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| response_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| clause_id | UUID | N |  |  | audit_schema.audit_clauses.clause_id |  |
| response_data | JSONB | N |  |  |  |  |
| response_status | VARCHAR(30) | N |  |  |  |  |
| review_comments | TEXT | Y |  |  |  |  |
| reviewed_by | UUID | Y |  |  | core_schema.users.user_id |  |
| reviewed_at | TIMESTAMPTZ | Y |  |  |  |  |
| evidence_count | INTEGER | Y |  |  |  |  |
| risk_level | VARCHAR(20) | Y |  |  |  |  |
| is_exception | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### audit_schema.audit_observations  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| observation_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| clause_id | UUID | N |  |  | audit_schema.audit_clauses.clause_id |  |
| observation_number | VARCHAR(50) | N |  |  |  |  |
| observation_title | VARCHAR(255) | N |  |  |  |  |
| observation_description | TEXT | N |  |  |  |  |
| observation_type | VARCHAR(50) | N |  |  |  |  |
| severity | VARCHAR(20) | N |  |  |  |  |
| risk_rating | VARCHAR(20) | N |  |  |  |  |
| root_cause | TEXT | Y |  |  |  |  |
| recommendation | TEXT | Y |  |  |  |  |
| management_response | TEXT | Y |  |  |  |  |
| target_resolution_date | DATE | Y |  |  |  |  |
| actual_resolution_date | DATE | Y |  |  |  |  |
| status | VARCHAR(30) | N |  |  |  |  |
| assigned_to | UUID | Y |  |  | core_schema.users.user_id |  |
| created_by | UUID | N |  |  | core_schema.users.user_id |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_audit_observations_observation_number UNIQUE (observation_number)`

### audit_schema.audit_evidence  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| evidence_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| clause_id | UUID | Y |  |  | audit_schema.audit_clauses.clause_id |  |
| observation_id | UUID | Y |  |  | audit_schema.audit_observations.observation_id |  |
| document_id | UUID | Y |  |  | document_schema.documents.document_id |  |
| evidence_type | VARCHAR(50) | N |  |  |  |  |
| evidence_title | VARCHAR(255) | N |  |  |  |  |
| evidence_description | TEXT | Y |  |  |  |  |
| file_name | VARCHAR(255) | N |  |  |  |  |
| file_path | TEXT | N |  |  |  |  |
| file_size | BIGINT | Y |  |  |  |  |
| uploaded_by | UUID | N |  |  | core_schema.users.user_id |  |
| uploaded_at | TIMESTAMPTZ | N |  |  |  |  |
| verified_by | UUID | Y |  |  | core_schema.users.user_id |  |
| verified_at | TIMESTAMPTZ | Y |  |  |  |  |
| verification_status | VARCHAR(30) | N |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### audit_schema.audit_questionnaire_responses  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| response_id | UUID | N | gen_random_uuid() | PK |  |  |
| questionnaire_id | UUID | N |  |  | audit_schema.audit_questionnaires.questionnaire_id |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| response_value | TEXT | N |  |  |  |  |
| responded_by | UUID | Y |  |  | core_schema.users.user_id |  |
| responded_at | TIMESTAMPTZ | Y | now() |  |  |  |

### audit_schema.audit_sign_offs  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| sign_off_id | UUID | N | gen_random_uuid() | PK |  |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| signed_by | UUID | N |  |  | core_schema.users.user_id |  |
| sign_off_level | VARCHAR(30) | Y |  |  |  |  |
| signed_at | TIMESTAMPTZ | N | now() |  |  |  |
| comments | TEXT | Y |  |  |  |  |

### audit_schema.audit_working_papers  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| paper_id | UUID | N | gen_random_uuid() | PK |  |  |
| audit_engagement_id | UUID | N |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| stage_id | UUID | Y |  |  | audit_schema.audit_stages.stage_id |  |
| paper_ref | VARCHAR(50) | Y |  |  |  |  |
| title | VARCHAR(255) | N |  |  |  |  |
| description | TEXT | Y |  |  |  |  |
| prepared_by | UUID | Y |  |  | core_schema.users.user_id |  |
| reviewed_by | UUID | Y |  |  | core_schema.users.user_id |  |
| status | VARCHAR(20) | Y | 'draft' |  |  |  |
| document_id | UUID | Y |  |  | document_schema.documents.document_id |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |


## billing_schema

### billing_schema.subscription_plans  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| plan_id | UUID | N | gen_random_uuid() | PK |  |  |
| name | VARCHAR(100) | N |  |  |  |  |
| billing_cycle | VARCHAR(10) | N |  |  |  | billing_cycle IN ('monthly', 'annual') |
| max_clients | INTEGER | Y |  |  |  |  |
| max_users | INTEGER | Y |  |  |  |  |
| features | JSONB | N | '{}' |  |  |  |
| price | NUMERIC(10,2) | N |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |

**Table constraints:** `CONSTRAINT uq_subscription_plans_name UNIQUE (name)`

### billing_schema.subscriptions  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| subscription_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| subscription_code | VARCHAR(50) | N |  |  |  |  |
| plan_name | VARCHAR(100) | N |  |  |  |  |
| plan_type | VARCHAR(50) | N |  |  |  |  |
| purchased_units | INTEGER | N |  |  |  |  |
| used_units | INTEGER | N |  |  |  |  |
| max_organizations | INTEGER | N |  |  |  |  |
| max_users | INTEGER | N |  |  |  |  |
| storage_limit_gb | INTEGER | N |  |  |  |  |
| billing_frequency | VARCHAR(30) | N |  |  |  |  |
| start_date | DATE | N |  |  |  |  |
| expiry_date | DATE | N |  |  |  |  |
| renewal_date | DATE | Y |  |  |  |  |
| subscription_status | VARCHAR(30) | N |  |  |  |  |
| amount_paid | NUMERIC(18,2) | Y |  |  |  |  |
| currency_code | VARCHAR(10) | Y |  |  |  |  |
| auto_renewal | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_subscriptions_subscription_code UNIQUE (subscription_code)`

### billing_schema.subscription_invoices  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| invoice_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| subscription_id | UUID | N |  |  | billing_schema.subscriptions.subscription_id |  |
| invoice_no | VARCHAR(50) | N |  |  |  |  |
| amount | NUMERIC(10,2) | N |  |  |  |  |
| status | VARCHAR(10) | N | 'unpaid' |  |  | status IN ('paid', 'unpaid', 'overdue') |
| due_date | DATE | N |  |  |  |  |
| paid_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_subscription_invoices_invoice_no UNIQUE (invoice_no)`


## communication_schema

### communication_schema.conversations  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| conversation_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | Y |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| task_id | UUID | Y |  |  | workflow_schema.tasks.task_id |  |
| channel | VARCHAR(15) | N |  |  |  | channel IN ('internal', 'whatsapp', 'email', 'sms') |
| title | VARCHAR(255) | Y |  |  |  |  |
| is_resolved | BOOLEAN | N | FALSE |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |

### communication_schema.messages  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| message_id | UUID | N | gen_random_uuid() | PK |  |  |
| conversation_id | UUID | N |  |  | communication_schema.conversations.conversation_id |  |
| sender_id | UUID | Y |  |  | core_schema.users.user_id |  |
| content | TEXT | N |  |  |  |  |
| message_type | VARCHAR(15) | N | 'text' |  |  | message_type IN ('text', 'document', 'system') |
| source | VARCHAR(15) | N | 'internal' |  |  | source IN ('internal', 'whatsapp', 'email') |
| sent_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_read | BOOLEAN | N | FALSE |  |  |  |

### communication_schema.conversation_participants  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| participant_id | UUID | N | gen_random_uuid() | PK |  |  |
| conversation_id | UUID | N |  |  | communication_schema.conversations.conversation_id |  |
| user_id | UUID | N |  |  | core_schema.users.user_id |  |
| role | VARCHAR(10) | N | 'member' |  |  | role IN ('owner', 'member') |
| joined_at | TIMESTAMPTZ | N | now() |  |  |  |

### communication_schema.message_attachments  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| attachment_id | UUID | N | gen_random_uuid() | PK |  |  |
| message_id | UUID | N |  |  | communication_schema.messages.message_id |  |
| document_id | UUID | Y |  |  | document_schema.documents.document_id |  |
| file_name | VARCHAR(500) | Y |  |  |  |  |
| file_url | TEXT | Y |  |  |  |  |


## compliance_schema

### compliance_schema.compliance_master  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| master_id | UUID | N | gen_random_uuid() | PK |  |  |
| master_type | VARCHAR(100) | N |  |  |  |  |
| master_category | VARCHAR(100) | Y |  |  |  |  |
| master_code | VARCHAR(100) | N |  |  |  |  |
| master_name | VARCHAR(255) | N |  |  |  |  |
| description | TEXT | Y |  |  |  |  |
| parent_master_code | VARCHAR(100) | Y |  |  |  |  |
| gst_rate | NUMERIC(5,2) | Y |  |  |  |  |
| display_order | INTEGER | Y |  |  |  |  |
| effective_from | DATE | Y |  |  |  |  |
| effective_to | DATE | Y |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  |  |  |
| updated_by | UUID | Y |  |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### compliance_schema.hsn_sac_master  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| hsn_sac_id | UUID | N | gen_random_uuid() | PK |  |  |
| code_type | VARCHAR(20) | N |  |  |  |  |
| code | VARCHAR(20) | N |  |  |  |  |
| description | TEXT | N |  |  |  |  |
| short_description | VARCHAR(255) | Y |  |  |  |  |
| chapter_code | VARCHAR(10) | Y |  |  |  |  |
| chapter_name | VARCHAR(255) | Y |  |  |  |  |
| section_code | VARCHAR(10) | Y |  |  |  |  |
| section_name | VARCHAR(255) | Y |  |  |  |  |
| gst_rate | NUMERIC(5,2) | Y |  |  |  |  |
| cgst_rate | NUMERIC(5,2) | Y |  |  |  |  |
| sgst_rate | NUMERIC(5,2) | Y |  |  |  |  |
| igst_rate | NUMERIC(5,2) | Y |  |  |  |  |
| cess_rate | NUMERIC(5,2) | Y |  |  |  |  |
| reverse_charge_applicable | BOOLEAN | N |  |  |  |  |
| rcm_category | VARCHAR(100) | Y |  |  |  |  |
| itc_eligible | BOOLEAN | N |  |  |  |  |
| goods_or_services | VARCHAR(20) | N |  |  |  |  |
| effective_from | DATE | Y |  |  |  |  |
| effective_to | DATE | Y |  |  |  |  |
| notification_reference | VARCHAR(255) | Y |  |  |  |  |
| risk_category | VARCHAR(50) | Y |  |  |  |  |
| keywords | JSONB | Y |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  |  |  |
| updated_by | UUID | Y |  |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_hsn_sac_master_code UNIQUE (code)`

### compliance_schema.gst_registrations  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| gst_registration_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | N |  |  | core_schema.branches.branch_id |  |
| gstin_number | VARCHAR(15) | N |  |  |  |  |
| gst_registration_type | VARCHAR(50) | N |  |  |  |  |
| legal_name | VARCHAR(255) | N |  |  |  |  |
| trade_name | VARCHAR(255) | Y |  |  |  |  |
| registration_date | DATE | Y |  |  |  |  |
| gst_filing_frequency | VARCHAR(30) | N |  |  |  |  |
| return_types | JSONB | Y |  |  |  |  |
| e_invoicing_applicable | BOOLEAN | N |  |  |  |  |
| lut_applicable | BOOLEAN | N |  |  |  |  |
| export_applicable | BOOLEAN | N |  |  |  |  |
| reverse_charge_applicable | BOOLEAN | N |  |  |  |  |
| hsn_summary_required | BOOLEAN | N |  |  |  |  |
| is_sez_taxpayer | BOOLEAN | N |  |  |  |  |
| gst_username | VARCHAR(255) | Y |  |  |  |  |
| encrypted_gst_password | TEXT | Y |  |  |  |  |
| last_sync_at | TIMESTAMPTZ | Y |  |  |  |  |
| status | VARCHAR(30) | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_gst_registrations_gstin_number UNIQUE (gstin_number)`

### compliance_schema.organization_filing_configurations  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| filing_configuration_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| compliance_type | VARCHAR(100) | N |  |  |  |  |
| return_type | VARCHAR(100) | Y |  |  |  |  |
| registration_type | VARCHAR(100) | Y |  |  |  |  |
| filing_frequency | VARCHAR(50) | N |  |  |  |  |
| default_reviewer_user_id | UUID | Y |  |  | core_schema.users.user_id |  |
| default_approver_user_id | UUID | Y |  |  | core_schema.users.user_id |  |
| applicable_from | DATE | N |  |  |  |  |
| applicable_to | DATE | Y |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### compliance_schema.portal_credentials  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| credential_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| portal_type | VARCHAR(100) | N |  |  |  |  |
| portal_username | VARCHAR(255) | N |  |  |  |  |
| encrypted_password | TEXT | N |  |  |  |  |
| encryption_key_reference | VARCHAR(255) | Y |  |  |  |  |
| registered_mobile | VARCHAR(20) | Y |  |  |  |  |
| registered_email | VARCHAR(255) | Y |  |  |  |  |
| otp_required | BOOLEAN | N |  |  |  |  |
| last_verified_at | TIMESTAMPTZ | Y |  |  |  |  |
| credential_status | VARCHAR(30) | N |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_by | UUID | N |  |  | core_schema.users.user_id |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### compliance_schema.tds_configurations  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| tds_configuration_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | N |  |  | core_schema.branches.branch_id |  |
| tan_number | VARCHAR(20) | N |  |  |  |  |
| tan_registration_date | DATE | Y |  |  |  |  |
| salary_tds_applicable | BOOLEAN | N |  |  |  |  |
| vendor_tds_applicable | BOOLEAN | N |  |  |  |  |
| contractor_tds_applicable | BOOLEAN | N |  |  |  |  |
| tds_filing_frequency | VARCHAR(30) | N |  |  |  |  |
| payroll_integration | BOOLEAN | N |  |  |  |  |
| rule_configuration | JSONB | Y |  |  |  |  |
| last_filing_date | DATE | Y |  |  |  |  |
| next_due_date | DATE | Y |  |  |  |  |
| status | VARCHAR(30) | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_tds_configurations_tan_number UNIQUE (tan_number)`

### compliance_schema.vendors  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| vendor_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | N |  |  | core_schema.branches.branch_id |  |
| vendor_code | VARCHAR(50) | N |  |  |  |  |
| vendor_name | VARCHAR(255) | N |  |  |  |  |
| vendor_type | VARCHAR(50) | Y |  |  |  |  |
| pan_number | VARCHAR(10) | Y |  |  |  |  |
| gstin_number | VARCHAR(15) | Y |  |  |  |  |
| contact_person | VARCHAR(255) | Y |  |  |  |  |
| mobile_number | VARCHAR(20) | Y |  |  |  |  |
| email | VARCHAR(255) | Y |  |  |  |  |
| address | TEXT | Y |  |  |  |  |
| city | VARCHAR(100) | Y |  |  |  |  |
| state | VARCHAR(100) | Y |  |  |  |  |
| pincode | VARCHAR(10) | Y |  |  |  |  |
| payment_terms | VARCHAR(100) | Y |  |  |  |  |
| risk_category | VARCHAR(30) | Y |  |  |  |  |
| status | VARCHAR(30) | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_vendors_vendor_code UNIQUE (vendor_code)`

### compliance_schema.gst_filings  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| filing_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| gst_registration_id | UUID | N |  |  | compliance_schema.gst_registrations.gst_registration_id |  |
| return_type | VARCHAR(20) | N |  |  |  |  |
| financial_year | VARCHAR(20) | N |  |  |  |  |
| tax_period | VARCHAR(20) | N |  |  |  |  |
| due_date | DATE | N |  |  |  |  |
| filed_date | DATE | Y |  |  |  |  |
| filing_status | VARCHAR(30) | N |  |  |  |  |
| acknowledgement_number | VARCHAR(100) | Y |  |  |  |  |
| taxable_turnover | NUMERIC(18,2) | Y |  |  |  |  |
| output_tax | NUMERIC(18,2) | Y |  |  |  |  |
| input_tax_credit | NUMERIC(18,2) | Y |  |  |  |  |
| net_tax_liability | NUMERIC(18,2) | Y |  |  |  |  |
| late_fee | NUMERIC(18,2) | Y |  |  |  |  |
| interest_amount | NUMERIC(18,2) | Y |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_gst_filings_acknowledgement_number UNIQUE (acknowledgement_number)`

### compliance_schema.gst_challans  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| challan_id | UUID | N | gen_random_uuid() | PK |  |  |
| filing_id | UUID | N |  |  | compliance_schema.gst_filings.filing_id |  |
| challan_no | VARCHAR(50) | Y |  |  |  |  |
| bsr_code | VARCHAR(7) | Y |  |  |  |  |
| deposit_date | DATE | N |  |  |  |  |
| amount | NUMERIC(18,2) | N |  |  |  |  |
| mode | VARCHAR(10) | Y |  |  |  | mode IN ('online', 'offline') |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |

### compliance_schema.gst_return_b2b_invoices  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| invoice_line_id | UUID | N | gen_random_uuid() | PK |  |  |
| filing_id | UUID | N |  |  | compliance_schema.gst_filings.filing_id |  |
| invoice_no | VARCHAR(50) | N |  |  |  |  |
| invoice_date | DATE | N |  |  |  |  |
| buyer_gstin | VARCHAR(15) | N |  |  |  |  |
| taxable_value | NUMERIC(18,2) | N |  |  |  |  |
| igst | NUMERIC(18,2) | Y | 0 |  |  |  |
| cgst | NUMERIC(18,2) | Y | 0 |  |  |  |
| sgst | NUMERIC(18,2) | Y | 0 |  |  |  |
| cess | NUMERIC(18,2) | Y | 0 |  |  |  |
| invoice_type | VARCHAR(20) | Y |  |  |  | invoice_type IN ('regular', 'debit_note', 'credit_note', 'advance', 'revised') |

### compliance_schema.gst_return_b2cs_items  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| b2cs_item_id | UUID | N | gen_random_uuid() | PK |  |  |
| filing_id | UUID | N |  |  | compliance_schema.gst_filings.filing_id |  |
| state_code | VARCHAR(2) | N |  |  |  |  |
| rate | NUMERIC(5,2) | N |  |  |  |  |
| taxable_value | NUMERIC(18,2) | N |  |  |  |  |
| igst | NUMERIC(18,2) | Y | 0 |  |  |  |
| cgst | NUMERIC(18,2) | Y | 0 |  |  |  |
| sgst | NUMERIC(18,2) | Y | 0 |  |  |  |

### compliance_schema.gst_return_hsn_summary  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| hsn_summary_id | UUID | N | gen_random_uuid() | PK |  |  |
| filing_id | UUID | N |  |  | compliance_schema.gst_filings.filing_id |  |
| hsn_code | VARCHAR(8) | N |  |  |  |  |
| description | VARCHAR(255) | Y |  |  |  |  |
| uom | VARCHAR(10) | Y |  |  |  |  |
| total_qty | NUMERIC(18,3) | Y |  |  |  |  |
| taxable_value | NUMERIC(18,2) | N |  |  |  |  |
| igst | NUMERIC(18,2) | Y | 0 |  |  |  |
| cgst | NUMERIC(18,2) | Y | 0 |  |  |  |
| sgst | NUMERIC(18,2) | Y | 0 |  |  |  |
| cess | NUMERIC(18,2) | Y | 0 |  |  |  |

### compliance_schema.gst_tds_challans  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| gst_tds_challan_id | UUID | N | gen_random_uuid() | PK |  |  |
| filing_id | UUID | N |  |  | compliance_schema.gst_filings.filing_id |  |
| deductor_gstin | VARCHAR(15) | N |  |  |  |  |
| deductee_gstin | VARCHAR(15) | N |  |  |  |  |
| gross_value | NUMERIC(18,2) | N |  |  |  |  |
| tds_amount | NUMERIC(18,2) | N |  |  |  |  |
| challan_date | DATE | N |  |  |  |  |

### compliance_schema.tds_returns  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| tds_return_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | N |  |  | core_schema.branches.branch_id |  |
| tan | VARCHAR(10) | N |  |  |  |  |
| form_type | VARCHAR(5) | N |  |  |  | form_type IN ('24Q', '26Q', '27Q', '27EQ') |
| quarter | VARCHAR(6) | N |  |  |  |  |
| financial_year | VARCHAR(7) | N |  |  |  |  |
| status | VARCHAR(20) | N | 'draft' |  |  | status IN ('draft', 'submitted', 'filed') |
| filing_date | DATE | Y |  |  |  |  |
| ack_no | VARCHAR(50) | Y |  |  |  |  |
| assigned_to | UUID | Y |  |  | core_schema.users.user_id |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |

### compliance_schema.tds_challans  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| tds_challan_id | UUID | N | gen_random_uuid() | PK |  |  |
| tds_return_id | UUID | N |  |  | compliance_schema.tds_returns.tds_return_id |  |
| bsr_code | VARCHAR(7) | N |  |  |  |  |
| challan_date | DATE | N |  |  |  |  |
| challan_no | VARCHAR(5) | Y |  |  |  |  |
| deposit_amount | NUMERIC(18,2) | N |  |  |  |  |
| tds_amount | NUMERIC(18,2) | N |  |  |  |  |
| interest | NUMERIC(18,2) | Y | 0 |  |  |  |
| late_fee | NUMERIC(18,2) | Y | 0 |  |  |  |
| payment_mode | VARCHAR(10) | Y |  |  |  | payment_mode IN ('online', 'offline') |

### compliance_schema.tds_deductee_details  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| deductee_id | UUID | N | gen_random_uuid() | PK |  |  |
| tds_return_id | UUID | N |  |  | compliance_schema.tds_returns.tds_return_id |  |
| tds_challan_id | UUID | Y |  |  | compliance_schema.tds_challans.tds_challan_id |  |
| deductee_name | VARCHAR(255) | N |  |  |  |  |
| pan | VARCHAR(10) | Y |  |  |  |  |
| amount_paid | NUMERIC(18,2) | N |  |  |  |  |
| tds_deducted | NUMERIC(18,2) | N |  |  |  |  |
| tds_rate | NUMERIC(5,2) | Y |  |  |  |  |
| section_code | VARCHAR(10) | Y |  |  |  |  |
| remarks | VARCHAR(300) | Y |  |  |  |  |

### compliance_schema.tds_transactions  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| tds_transaction_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | N |  |  | core_schema.branches.branch_id |  |
| vendor_id | UUID | N |  |  | compliance_schema.vendors.vendor_id |  |
| tds_configuration_id | UUID | N |  |  | compliance_schema.tds_configurations.tds_configuration_id |  |
| transaction_date | DATE | N |  |  |  |  |
| voucher_number | VARCHAR(100) | Y |  |  |  |  |
| invoice_number | VARCHAR(100) | Y |  |  |  |  |
| section_code | VARCHAR(20) | N |  |  |  |  |
| transaction_amount | NUMERIC(18,2) | N |  |  |  |  |
| threshold_amount | NUMERIC(18,2) | Y |  |  |  |  |
| taxable_amount | NUMERIC(18,2) | N |  |  |  |  |
| tds_rate | NUMERIC(5,2) | N |  |  |  |  |
| tds_amount | NUMERIC(18,2) | N |  |  |  |  |
| payment_date | DATE | Y |  |  |  |  |
| challan_number | VARCHAR(100) | Y |  |  |  |  |
| filing_status | VARCHAR(30) | N |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |


## core_schema

### core_schema.tenants  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| tenant_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_code | VARCHAR(50) | N |  |  |  |  |
| company_name | VARCHAR(255) | N |  |  |  |  |
| company_email | VARCHAR(255) | N |  |  |  |  |
| company_mobile | VARCHAR(20) | N |  |  |  |  |
| gstin | VARCHAR(15) | Y |  |  |  |  |
| pan_number | VARCHAR(10) | Y |  |  |  |  |
| subscription_plan | VARCHAR(50) | N |  |  |  |  |
| max_users | INTEGER | N |  |  |  |  |
| storage_limit_gb | INTEGER | N |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  |  |  |
| updated_by | UUID | Y |  |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_tenants_tenant_code UNIQUE (tenant_code)`; `CONSTRAINT uq_tenants_company_email UNIQUE (company_email)`; `CONSTRAINT uq_tenants_gstin UNIQUE (gstin)`; `CONSTRAINT uq_tenants_pan_number UNIQUE (pan_number)`

### core_schema.roles  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| role_id | UUID | N | gen_random_uuid() | PK |  |  |
| role_name | VARCHAR(100) | N |  |  |  |  |
| role_code | VARCHAR(50) | N |  |  |  |  |
| permissions | JSONB | N |  |  |  |  |
| description | TEXT | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  |  |  |
| updated_by | UUID | Y |  |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_roles_role_name UNIQUE (role_name)`; `CONSTRAINT uq_roles_role_code UNIQUE (role_code)`

### core_schema.users  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| user_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| role_id | UUID | N |  |  | core_schema.roles.role_id |  |
| employee_code | VARCHAR(50) | Y |  |  |  |  |
| first_name | VARCHAR(100) | N |  |  |  |  |
| last_name | VARCHAR(100) | Y |  |  |  |  |
| full_name | VARCHAR(255) | N |  |  |  |  |
| email | VARCHAR(255) | N |  |  |  |  |
| mobile | VARCHAR(20) | N |  |  |  |  |
| password_hash | TEXT | N |  |  |  |  |
| designation | VARCHAR(100) | Y |  |  |  |  |
| department | VARCHAR(100) | Y |  |  |  |  |
| joining_date | DATE | Y |  |  |  |  |
| last_login_at | TIMESTAMPTZ | Y |  |  |  |  |
| password_changed_at | TIMESTAMPTZ | Y |  |  |  |  |
| failed_login_attempts | INTEGER | N |  |  |  |  |
| account_locked_until | TIMESTAMPTZ | Y |  |  |  |  |
| email_verified | BOOLEAN | N |  |  |  |  |
| mobile_verified | BOOLEAN | N |  |  |  |  |
| mfa_enabled | BOOLEAN | N |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_users_employee_code UNIQUE (employee_code)`; `CONSTRAINT uq_users_email UNIQUE (email)`; `CONSTRAINT uq_users_mobile UNIQUE (mobile)`

### core_schema.organizations  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| organization_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| display_name | VARCHAR(255) | N |  |  |  |  |
| legal_name | VARCHAR(255) | N |  |  |  |  |
| trade_name | VARCHAR(255) | Y |  |  |  |  |
| organization_type | VARCHAR(50) | N |  |  |  |  |
| pan_number | VARCHAR(10) | Y |  |  |  |  |
| aadhaar_number | VARCHAR(12) | Y |  |  |  |  |
| cin_number | VARCHAR(21) | Y |  |  |  |  |
| llpin | VARCHAR(20) | Y |  |  |  |  |
| incorporation_date | DATE | Y |  |  |  |  |
| nature_of_business | TEXT | Y |  |  |  |  |
| industry_type | VARCHAR(100) | Y |  |  |  |  |
| annual_turnover | NUMERIC(18,2) | Y |  |  |  |  |
| employee_count | INTEGER | Y |  |  |  |  |
| website_url | VARCHAR(500) | Y |  |  |  |  |
| primary_contact_name | VARCHAR(255) | N |  |  |  |  |
| primary_contact_email | VARCHAR(255) | N |  |  |  |  |
| primary_contact_mobile | VARCHAR(20) | N |  |  |  |  |
| lead_source | VARCHAR(100) | Y |  |  |  |  |
| client_category | VARCHAR(50) | Y |  |  |  |  |
| risk_category | VARCHAR(50) | Y |  |  |  |  |
| priority_level | VARCHAR(20) | Y |  |  |  |  |
| sla_classification | VARCHAR(50) | Y |  |  |  |  |
| relationship_manager_id | UUID | Y |  |  | core_schema.users.user_id |  |
| assigned_auditor_id | UUID | Y |  |  | core_schema.users.user_id |  |
| escalation_manager_id | UUID | Y |  |  | core_schema.users.user_id |  |
| compliance_configuration | JSONB | Y |  |  |  |  |
| communication_preferences | JSONB | Y |  |  |  |  |
| storage_limit_gb | INTEGER | Y |  |  |  |  |
| storage_used_gb | INTEGER | Y |  |  |  |  |
| onboarding_status | VARCHAR(30) | N |  |  |  |  |
| activation_ready | BOOLEAN | N |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_organizations_pan_number UNIQUE (pan_number)`; `CONSTRAINT uq_organizations_cin_number UNIQUE (cin_number)`; `CONSTRAINT uq_organizations_llpin UNIQUE (llpin)`

### core_schema.user_sessions  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| session_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| user_id | UUID | N |  |  | core_schema.users.user_id |  |
| refresh_token | TEXT | N |  |  |  |  |
| ip_address | INET | Y |  |  |  |  |
| device_info | TEXT | Y |  |  |  |  |
| login_at | TIMESTAMPTZ | N |  |  |  |  |
| expires_at | TIMESTAMPTZ | N |  |  |  |  |
| revoked_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_user_sessions_refresh_token UNIQUE (refresh_token)`

### core_schema.user_permissions  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| permission_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| user_id | UUID | N |  |  | core_schema.users.user_id |  |
| screen | VARCHAR(100) | N |  |  |  |  |
| can_view | BOOLEAN | N | FALSE |  |  |  |
| can_edit | BOOLEAN | N | FALSE |  |  |  |
| can_delete | BOOLEAN | N | FALSE |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### core_schema.branches  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| branch_id | UUID | N | gen_random_uuid() | PK |  |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_name | VARCHAR(255) | N |  |  |  |  |
| branch_code | VARCHAR(50) | N |  |  |  |  |
| gstin | VARCHAR(15) | Y |  |  |  |  |
| branch_manager | VARCHAR(255) | Y |  |  |  |  |
| state_code | VARCHAR(10) | N |  |  |  |  |
| branch_email | VARCHAR(255) | Y |  |  |  |  |
| branch_mobile | VARCHAR(20) | Y |  |  |  |  |
| branch_address | TEXT | Y |  |  |  |  |
| is_gst_applicable | BOOLEAN | N |  |  |  |  |
| is_tds_applicable | BOOLEAN | N |  |  |  |  |
| is_audit_applicable | BOOLEAN | N |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_branches_branch_code UNIQUE (branch_code)`; `CONSTRAINT uq_branches_gstin UNIQUE (gstin)`

### core_schema.engagements  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| engagement_id | UUID | N | gen_random_uuid() | PK |  |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | N |  |  | core_schema.branches.branch_id |  |
| engagement_code | VARCHAR(50) | N |  |  |  |  |
| engagement_name | VARCHAR(255) | N |  |  |  |  |
| engagement_type | VARCHAR(100) | N |  |  |  |  |
| engagement_category | VARCHAR(100) | Y |  |  |  |  |
| service_line | VARCHAR(100) | Y |  |  |  |  |
| financial_year | VARCHAR(20) | N |  |  |  |  |
| start_date | DATE | N |  |  |  |  |
| end_date | DATE | Y |  |  |  |  |
| billing_frequency | VARCHAR(50) | Y |  |  |  |  |
| engagement_value | NUMERIC(18,2) | Y |  |  |  |  |
| assigned_partner_id | UUID | Y |  |  | core_schema.users.user_id |  |
| engagement_status | VARCHAR(30) | N |  |  |  |  |
| priority_level | VARCHAR(20) | Y |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| is_renewable | BOOLEAN | N |  |  |  |  |
| renewal_date | DATE | Y |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_engagements_engagement_code UNIQUE (engagement_code)`

### core_schema.client_notes  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| note_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| engagement_id | UUID | Y |  |  | core_schema.engagements.engagement_id |  |
| created_by | UUID | N |  |  | core_schema.users.user_id |  |
| communication_type | VARCHAR(50) | N |  |  |  |  |
| communication_channel | VARCHAR(50) | N |  |  |  |  |
| subject | VARCHAR(255) | Y |  |  |  |  |
| summary | TEXT | Y |  |  |  |  |
| ai_summary | TEXT | Y |  |  |  |  |
| storage_provider | VARCHAR(50) | N |  |  |  |  |
| storage_container | VARCHAR(255) | Y |  |  |  |  |
| storage_file_path | TEXT | N |  |  |  |  |
| file_name | VARCHAR(255) | Y |  |  |  |  |
| file_size_bytes | BIGINT | Y |  |  |  |  |
| message_count | INTEGER | Y |  |  |  |  |
| attachment_count | INTEGER | Y |  |  |  |  |
| conversation_start_at | TIMESTAMPTZ | Y |  |  |  |  |
| conversation_end_at | TIMESTAMPTZ | Y |  |  |  |  |
| last_message_at | TIMESTAMPTZ | Y |  |  |  |  |
| follow_up_required | BOOLEAN | N |  |  |  |  |
| follow_up_date | DATE | Y |  |  |  |  |
| follow_up_status | VARCHAR(30) | Y |  |  |  |  |
| tags | JSONB | Y |  |  |  |  |
| communication_metadata | JSONB | Y |  |  |  |  |
| is_internal | BOOLEAN | N |  |  |  |  |
| is_important | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### core_schema.key_management_persons  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| kmp_id | UUID | N | gen_random_uuid() | PK |  |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| full_name | VARCHAR(255) | N |  |  |  |  |
| designation | VARCHAR(100) | N |  |  |  |  |
| din_number | VARCHAR(30) | Y |  |  |  |  |
| pan_number | VARCHAR(10) | Y |  |  |  |  |
| mobile | VARCHAR(20) | Y |  |  |  |  |
| email | VARCHAR(255) | Y |  |  |  |  |
| date_of_birth | DATE | Y |  |  |  |  |
| joining_date | DATE | Y |  |  |  |  |
| status | VARCHAR(30) | N |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_key_management_persons_din_number UNIQUE (din_number)`

### core_schema.onboarding_status  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| onboarding_status_id | UUID | N | gen_random_uuid() | PK |  |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| profile_completion_percentage | NUMERIC(5,2) | N |  |  |  |  |
| gst_setup_completed | BOOLEAN | N |  |  |  |  |
| tds_setup_completed | BOOLEAN | N |  |  |  |  |
| audit_setup_completed | BOOLEAN | N |  |  |  |  |
| document_setup_completed | BOOLEAN | N |  |  |  |  |
| user_setup_completed | BOOLEAN | N |  |  |  |  |
| branch_setup_completed | BOOLEAN | N |  |  |  |  |
| engagement_setup_completed | BOOLEAN | N |  |  |  |  |
| activation_ready | BOOLEAN | N |  |  |  |  |
| onboarding_stage | VARCHAR(50) | N |  |  |  |  |
| onboarding_owner | UUID | Y |  |  |  |  |
| last_reviewed_at | TIMESTAMPTZ | Y |  |  |  |  |
| reviewed_by | UUID | Y |  |  | core_schema.users.user_id |  |
| onboarding_notes | TEXT | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### core_schema.organization_addresses  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| address_id | UUID | N | gen_random_uuid() | PK |  |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| address_type | VARCHAR(50) | N |  |  |  |  |
| address_line_1 | TEXT | N |  |  |  |  |
| address_line_2 | TEXT | Y |  |  |  |  |
| city | VARCHAR(100) | N |  |  |  |  |
| district | VARCHAR(100) | Y |  |  |  |  |
| state | VARCHAR(100) | N |  |  |  |  |
| state_code | VARCHAR(10) | N |  |  |  |  |
| country | VARCHAR(100) | N |  |  |  |  |
| pincode | VARCHAR(10) | N |  |  |  |  |
| is_active | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### core_schema.organization_bank_accounts  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| bank_account_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| bank_name | VARCHAR(100) | N |  |  |  |  |
| account_no | VARCHAR(30) | N |  |  |  |  |
| ifsc | VARCHAR(11) | N |  |  |  |  |
| branch | VARCHAR(100) | Y |  |  |  |  |
| account_type | VARCHAR(20) | Y |  |  |  | account_type IN ('current', 'savings', 'cc', 'od') |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### core_schema.organization_contacts  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| contact_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| contact_type | VARCHAR(50) | Y |  |  |  |  |
| name | VARCHAR(255) | N |  |  |  |  |
| email | VARCHAR(255) | Y |  |  |  |  |
| phone | VARCHAR(20) | Y |  |  |  |  |
| is_primary | BOOLEAN | N | FALSE |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |


## document_schema

### document_schema.documents  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| document_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| document_code | VARCHAR(50) | N |  |  |  |  |
| document_name | VARCHAR(255) | N |  |  |  |  |
| document_type | VARCHAR(100) | N |  |  |  |  |
| document_category | VARCHAR(100) | N |  |  |  |  |
| financial_year | VARCHAR(20) | Y |  |  |  |  |
| document_source | VARCHAR(50) | Y |  |  |  |  |
| file_name | VARCHAR(255) | N |  |  |  |  |
| original_file_name | VARCHAR(255) | N |  |  |  |  |
| file_path | TEXT | N |  |  |  |  |
| file_extension | VARCHAR(20) | N |  |  |  |  |
| mime_type | VARCHAR(100) | N |  |  |  |  |
| file_size_bytes | BIGINT | N |  |  |  |  |
| uploaded_by | UUID | N |  |  | core_schema.users.user_id |  |
| uploaded_at | TIMESTAMPTZ | N |  |  |  |  |
| expiry_date | DATE | Y |  |  |  |  |
| retention_until | DATE | Y |  |  |  |  |
| document_status | VARCHAR(30) | N |  |  |  |  |
| ocr_status | VARCHAR(30) | Y |  |  |  |  |
| ocr_processed_at | TIMESTAMPTZ | Y |  |  |  |  |
| ai_classification | VARCHAR(100) | Y |  |  |  |  |
| ai_confidence_score | NUMERIC(5,2) | Y |  |  |  |  |
| extracted_data | JSONB | Y |  |  |  |  |
| tags | JSONB | Y |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| is_locked | BOOLEAN | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

**Table constraints:** `CONSTRAINT uq_documents_document_code UNIQUE (document_code)`

### document_schema.document_versions  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| version_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| document_id | UUID | N |  |  | document_schema.documents.document_id |  |
| version_number | INTEGER | N |  |  |  |  |
| version_label | VARCHAR(50) | Y |  |  |  |  |
| file_name | VARCHAR(255) | N |  |  |  |  |
| file_path | TEXT | N |  |  |  |  |
| file_size_bytes | BIGINT | N |  |  |  |  |
| change_summary | TEXT | Y |  |  |  |  |
| uploaded_by | UUID | N |  |  | core_schema.users.user_id |  |
| uploaded_at | TIMESTAMPTZ | N |  |  |  |  |
| approval_status | VARCHAR(30) | N |  |  |  |  |
| approved_by | UUID | Y |  |  | core_schema.users.user_id |  |
| approved_at | TIMESTAMPTZ | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### document_schema.file_processing_jobs  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| job_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| document_id | UUID | N |  |  | document_schema.documents.document_id |  |
| job_type | VARCHAR(50) | N |  |  |  |  |
| processing_engine | VARCHAR(100) | Y |  |  |  |  |
| job_status | VARCHAR(30) | N |  |  |  |  |
| queue_time | TIMESTAMPTZ | Y |  |  |  |  |
| started_at | TIMESTAMPTZ | Y |  |  |  |  |
| completed_at | TIMESTAMPTZ | Y |  |  |  |  |
| processing_duration_seconds | INTEGER | Y |  |  |  |  |
| records_extracted | INTEGER | Y |  |  |  |  |
| confidence_score | NUMERIC(5,2) | Y |  |  |  |  |
| output_data | JSONB | Y |  |  |  |  |
| error_message | TEXT | Y |  |  |  |  |
| retry_count | INTEGER | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### document_schema.document_folders  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| folder_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | Y |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| parent_folder_id | UUID | Y |  |  | document_schema.document_folders.folder_id |  |
| name | VARCHAR(255) | N |  |  |  |  |
| path | TEXT | N |  |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### document_schema.document_requests  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| request_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| task_id | UUID | Y |  |  | workflow_schema.tasks.task_id |  |
| requested_by | UUID | Y |  |  | core_schema.users.user_id |  |
| title | VARCHAR(255) | N |  |  |  |  |
| description | TEXT | Y |  |  |  |  |
| due_date | DATE | Y |  |  |  |  |
| status | VARCHAR(10) | N | 'pending' |  |  | status IN ('pending', 'partial', 'complete') |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### document_schema.document_request_items  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| item_id | UUID | N | gen_random_uuid() | PK |  |  |
| request_id | UUID | N |  |  | document_schema.document_requests.request_id |  |
| document_name | VARCHAR(255) | N |  |  |  |  |
| is_required | BOOLEAN | N | TRUE |  |  |  |
| is_received | BOOLEAN | N | FALSE |  |  |  |
| document_id | UUID | Y |  |  | document_schema.documents.document_id |  |
| received_at | TIMESTAMPTZ | Y |  |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |


## notice_schema

### notice_schema.notices  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| notice_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| notice_no | VARCHAR(100) | Y |  |  |  |  |
| notice_type | VARCHAR(100) | N |  |  |  |  |
| issuing_authority | VARCHAR(255) | N |  |  |  |  |
| notice_date | DATE | N |  |  |  |  |
| response_due_date | DATE | Y |  |  |  |  |
| severity | VARCHAR(10) | N | 'medium' |  |  | severity IN ('low', 'medium', 'high', 'critical') |
| status | VARCHAR(20) | N | 'open' |  |  | status IN ('open', 'in_progress', 'responded', 'closed') |
| assigned_to | UUID | Y |  |  | core_schema.users.user_id |  |
| workflow_stage | VARCHAR(50) | Y |  |  |  |  |
| description | TEXT | Y |  |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### notice_schema.notice_responses  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| response_id | UUID | N | gen_random_uuid() | PK |  |  |
| notice_id | UUID | N |  |  | notice_schema.notices.notice_id |  |
| response_date | DATE | N |  |  |  |  |
| response_text | TEXT | Y |  |  |  |  |
| filed_by | UUID | Y |  |  | core_schema.users.user_id |  |
| ack_no | VARCHAR(100) | Y |  |  |  |  |
| document_id | UUID | Y |  |  | document_schema.documents.document_id |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |

### notice_schema.notice_workflow_history  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| history_id | UUID | N | gen_random_uuid() | PK |  |  |
| notice_id | UUID | N |  |  | notice_schema.notices.notice_id |  |
| from_stage | VARCHAR(50) | Y |  |  |  |  |
| to_stage | VARCHAR(50) | N |  |  |  |  |
| changed_by | UUID | Y |  |  | core_schema.users.user_id |  |
| changed_at | TIMESTAMPTZ | N | now() |  |  |  |
| note | TEXT | Y |  |  |  |  |


## security_schema

### security_schema.audit_logs  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| audit_log_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| user_id | UUID | Y |  |  | core_schema.users.user_id |  |
| entity_name | VARCHAR(100) | N |  |  |  |  |
| entity_id | UUID | Y |  |  |  |  |
| action_type | VARCHAR(50) | N |  |  |  |  |
| old_value | JSONB | Y |  |  |  |  |
| new_value | JSONB | Y |  |  |  |  |
| ip_address | INET | Y |  |  |  |  |
| device_info | TEXT | Y |  |  |  |  |
| browser_info | TEXT | Y |  |  |  |  |
| request_id | VARCHAR(100) | Y |  |  |  |  |
| action_timestamp | TIMESTAMPTZ | N |  |  |  |  |
| status | VARCHAR(30) | N |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |

### security_schema.activity_logs  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| activity_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| user_id | UUID | Y |  |  | core_schema.users.user_id |  |
| entity_type | VARCHAR(50) | N |  |  |  |  |
| entity_id | UUID | N |  |  |  |  |
| action | VARCHAR(20) | N |  |  |  | action IN ('create', 'update', 'delete', 'view', 'status_change') |
| old_values | JSONB | Y |  |  |  |  |
| new_values | JSONB | Y |  |  |  |  |
| ip_address | INET | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |


## system_schema

### system_schema.email_templates  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| template_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | Y |  |  | core_schema.tenants.tenant_id |  |
| event_type | VARCHAR(100) | N |  |  |  |  |
| subject | VARCHAR(500) | N |  |  |  |  |
| body_html | TEXT | N |  |  |  |  |
| variables | JSONB | Y |  |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### system_schema.report_templates  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| template_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | Y |  |  | core_schema.tenants.tenant_id |  |
| name | VARCHAR(255) | N |  |  |  |  |
| report_type | VARCHAR(50) | N |  |  |  |  |
| config | JSONB | N | '{}' |  |  |  |
| is_system | BOOLEAN | N | FALSE |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |

### system_schema.report_instances  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| instance_id | UUID | N | gen_random_uuid() | PK |  |  |
| template_id | UUID | N |  |  | system_schema.report_templates.template_id |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| generated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| parameters | JSONB | Y |  |  |  |  |
| output_path | TEXT | Y |  |  |  |  |
| status | VARCHAR(15) | N | 'queued' |  |  | status IN ('queued', 'generating', 'completed', 'failed') |
| generated_at | TIMESTAMPTZ | Y |  |  |  |  |

### system_schema.scheduled_jobs  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| job_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | Y |  |  | core_schema.tenants.tenant_id |  |
| job_type | VARCHAR(100) | N |  |  |  |  |
| cron_expression | VARCHAR(50) | N |  |  |  |  |
| last_run_at | TIMESTAMPTZ | Y |  |  |  |  |
| next_run_at | TIMESTAMPTZ | Y |  |  |  |  |
| status | VARCHAR(15) | Y | 'active' |  |  | status IN ('active', 'paused', 'failed') |
| config | JSONB | Y | '{}' |  |  |  |

### system_schema.system_settings  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| setting_id | UUID | N | gen_random_uuid() | PK |  |  |
| scope | VARCHAR(10) | N |  |  |  | scope IN ('global', 'firm') |
| tenant_id | UUID | Y |  |  | core_schema.tenants.tenant_id |  |
| key | VARCHAR(200) | N |  |  |  |  |
| value | JSONB | N |  |  |  |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |


## workflow_schema

### workflow_schema.tasks  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| task_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | N |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| audit_engagement_id | UUID | Y |  |  | audit_schema.audit_engagements.audit_engagement_id |  |
| task_code | VARCHAR(50) | N |  |  |  |  |
| task_title | VARCHAR(255) | N |  |  |  |  |
| task_description | TEXT | Y |  |  |  |  |
| task_type | VARCHAR(50) | N |  |  |  |  |
| task_category | VARCHAR(50) | Y |  |  |  |  |
| task_source | VARCHAR(50) | Y |  |  |  |  |
| assignee_type | VARCHAR(30) | Y |  |  |  |  |
| priority | VARCHAR(20) | N |  |  |  |  |
| assigned_to | UUID | Y |  |  | core_schema.users.user_id |  |
| assigned_by | UUID | Y |  |  | core_schema.users.user_id |  |
| assigned_at | TIMESTAMPTZ | Y |  |  |  |  |
| start_date | DATE | Y |  |  |  |  |
| due_date | DATE | Y |  |  |  |  |
| due_time | TIMESTAMPTZ | Y |  |  |  |  |
| reminder_date | TIMESTAMPTZ | Y |  |  |  |  |
| completed_date | DATE | Y |  |  |  |  |
| completed_at | TIMESTAMPTZ | Y |  |  |  |  |
| escalation_required | BOOLEAN | N |  |  |  |  |
| escalation_level | INTEGER | Y |  |  |  |  |
| escalated_to | UUID | Y |  |  | core_schema.users.user_id |  |
| escalated_at | TIMESTAMPTZ | Y |  |  |  |  |
| workflow_data | JSONB | Y |  |  |  |  |
| status | VARCHAR(30) | N |  |  |  |  |
| completion_percentage | NUMERIC(5,2) | N |  |  |  |  |
| remarks | TEXT | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_active | BOOLEAN | N |  |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

**Table constraints:** `CONSTRAINT uq_tasks_task_code UNIQUE (task_code)`

### workflow_schema.notifications  _[V001]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| notification_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| organization_id | UUID | Y |  |  | core_schema.organizations.organization_id |  |
| branch_id | UUID | Y |  |  | core_schema.branches.branch_id |  |
| user_id | UUID | Y |  |  | core_schema.users.user_id |  |
| notification_type | VARCHAR(50) | N |  |  |  |  |
| channel | VARCHAR(20) | N |  |  |  |  |
| subject | VARCHAR(255) | Y |  |  |  |  |
| message_body | TEXT | N |  |  |  |  |
| reference_entity | VARCHAR(100) | Y |  |  |  |  |
| reference_id | UUID | Y |  |  |  |  |
| scheduled_at | TIMESTAMPTZ | Y |  |  |  |  |
| sent_at | TIMESTAMPTZ | Y |  |  |  |  |
| delivery_status | VARCHAR(30) | N |  |  |  |  |
| delivery_response | TEXT | Y |  |  |  |  |
| retry_count | INTEGER | N |  |  |  |  |
| is_read | BOOLEAN | N |  |  |  |  |
| read_at | TIMESTAMPTZ | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_by | UUID | Y |  |  | core_schema.users.user_id |  |
| updated_by | UUID | Y |  |  | core_schema.users.user_id |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### workflow_schema.notification_preferences  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| preference_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| user_id | UUID | N |  |  | core_schema.users.user_id |  |
| event_type | VARCHAR(50) | N |  |  |  |  |
| channel | VARCHAR(15) | N |  |  |  | channel IN ('in_app', 'email', 'sms', 'whatsapp') |
| is_enabled | BOOLEAN | N | TRUE |  |  |  |

### workflow_schema.comments  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| comment_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| entity_type | VARCHAR(50) | N |  |  |  |  |
| entity_id | UUID | N |  |  |  |  |
| user_id | UUID | N |  |  | core_schema.users.user_id |  |
| content | TEXT | N |  |  |  |  |
| is_resolved | BOOLEAN | N | FALSE |  |  |  |
| parent_comment_id | UUID | Y |  |  | workflow_schema.comments.comment_id |  |
| row_version | INTEGER | N | 1 |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| updated_at | TIMESTAMPTZ | N | now() |  |  |  |
| is_deleted | BOOLEAN | N | FALSE |  |  |  |
| deleted_at | TIMESTAMPTZ | Y |  |  |  |  |

### workflow_schema.pending_actions  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| action_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| action_type | VARCHAR(30) | N |  |  |  | action_type IN ('in_review', 'extension_request', 'doc_request', 'query') |
| task_id | UUID | Y |  |  | workflow_schema.tasks.task_id |  |
| requested_by | UUID | Y |  |  | core_schema.users.user_id |  |
| assigned_to | UUID | Y |  |  | core_schema.users.user_id |  |
| note | TEXT | Y |  |  |  |  |
| new_date | DATE | Y |  |  |  |  |
| created_at | TIMESTAMPTZ | N | now() |  |  |  |
| resolved_at | TIMESTAMPTZ | Y |  |  |  |  |
| resolved_by | UUID | Y |  |  | core_schema.users.user_id |  |
| row_version | INTEGER | N | 1 |  |  |  |
| is_active | BOOLEAN | N | TRUE |  |  |  |

### workflow_schema.queries  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| query_id | UUID | N | gen_random_uuid() | PK |  |  |
| tenant_id | UUID | N |  |  | core_schema.tenants.tenant_id |  |
| task_id | UUID | N |  |  | workflow_schema.tasks.task_id |  |
| raised_by | UUID | N |  |  | core_schema.users.user_id |  |
| assigned_to | UUID | Y |  |  | core_schema.users.user_id |  |
| question | TEXT | N |  |  |  |  |
| response | TEXT | Y |  |  |  |  |
| status | VARCHAR(10) | N | 'open' |  |  | status IN ('open', 'resolved') |
| raised_at | TIMESTAMPTZ | N | now() |  |  |  |
| resolved_at | TIMESTAMPTZ | Y |  |  |  |  |
| row_version | INTEGER | N | 1 |  |  |  |

### workflow_schema.task_extension_requests  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| request_id | UUID | N | gen_random_uuid() | PK |  |  |
| task_id | UUID | N |  |  | workflow_schema.tasks.task_id |  |
| requested_by | UUID | N |  |  | core_schema.users.user_id |  |
| original_due_date | DATE | N |  |  |  |  |
| proposed_due_date | DATE | N |  |  |  |  |
| reason | TEXT | N |  |  |  |  |
| status | VARCHAR(10) | N | 'pending' |  |  | status IN ('pending', 'approved', 'rejected') |
| resolved_by | UUID | Y |  |  | core_schema.users.user_id |  |
| resolved_at | TIMESTAMPTZ | Y |  |  |  |  |
| resolution_note | TEXT | Y |  |  |  |  |

### workflow_schema.task_reminders  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| reminder_id | UUID | N | gen_random_uuid() | PK |  |  |
| task_id | UUID | N |  |  | workflow_schema.tasks.task_id |  |
| user_id | UUID | N |  |  | core_schema.users.user_id |  |
| remind_at | TIMESTAMPTZ | N |  |  |  |  |
| note | TEXT | Y |  |  |  |  |
| is_sent | BOOLEAN | N | FALSE |  |  |  |

### workflow_schema.task_status_history  _[V002]_

| Column | Type | Null | Default | PK | FK → | CHECK |
|---|---|---|---|---|---|---|
| history_id | UUID | N | gen_random_uuid() | PK |  |  |
| task_id | UUID | N |  |  | workflow_schema.tasks.task_id |  |
| from_status | VARCHAR(50) | Y |  |  |  |  |
| to_status | VARCHAR(50) | N |  |  |  |  |
| changed_by | UUID | Y |  |  | core_schema.users.user_id |  |
| changed_at | TIMESTAMPTZ | N | now() |  |  |  |
| note | TEXT | Y |  |  |  |  |


## Deferred foreign keys (DO-blocks at end of file)

`tenants`, `roles`, `compliance_master`, `hsn_sac_master` — `created_by` / `updated_by` → `core_schema.users(user_id)` (8 constraints `fk_*`).

## Auto-generated PostgreSQL names that migrations will need to reference

Inline `CHECK` constraints and inline `PRIMARY KEY` get default names (`<table>_<column>_check`, `<table>_pkey`). They must be confirmed with a read-only catalog query on a test DB before any `DROP CONSTRAINT` (listed in the SQL plan as a validation step).
