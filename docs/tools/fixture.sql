INSERT INTO core_schema.tenants (tenant_id,tenant_code,company_name,company_email,company_mobile,subscription_plan,max_users,storage_limit_gb,is_active)
VALUES ('00000000-0000-0000-0000-0000000000a1','T1','Firm A','a@x.test','9000000001','basic',10,10,true),
       ('00000000-0000-0000-0000-0000000000a2','T2','Firm B','b@x.test','9000000002','basic',10,10,true);
INSERT INTO core_schema.roles (role_id,role_name,role_code,permissions) VALUES ('00000000-0000-0000-0000-0000000000b1','Admin','admin','{}');
INSERT INTO core_schema.users (user_id,tenant_id,role_id,first_name,full_name,email,mobile,password_hash,failed_login_attempts,email_verified,mobile_verified,mfa_enabled,is_active)
VALUES ('00000000-0000-0000-0000-0000000000c1','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000b1','U','User One','u1@x.test','9111111111','h',0,true,true,false,true);
INSERT INTO core_schema.organizations (organization_id,tenant_id,display_name,legal_name,organization_type,primary_contact_name,primary_contact_email,primary_contact_mobile,onboarding_status,activation_ready,is_active)
VALUES ('00000000-0000-0000-0000-0000000000d1','00000000-0000-0000-0000-0000000000a1','Client1','Client1 Pvt','company','P','p@x.test','9222222222','draft',false,true);
INSERT INTO core_schema.branches (branch_id,organization_id,branch_name,branch_code,state_code,is_gst_applicable,is_tds_applicable,is_audit_applicable,is_active)
VALUES ('00000000-0000-0000-0000-0000000000e1','00000000-0000-0000-0000-0000000000d1','HO','BR1','27',true,false,true,true);
INSERT INTO workflow_schema.tasks (task_id,tenant_id,organization_id,task_code,task_title,task_type,priority,escalation_required,status,completion_percentage,is_active,assigned_to)
VALUES ('00000000-0000-0000-0000-0000000000f1','00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000d1','TK1','T','gst','high',false,'open',0,true,'00000000-0000-0000-0000-0000000000c1');
INSERT INTO core_schema.user_permissions (tenant_id,user_id,screen) VALUES ('00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000c1','clients');
INSERT INTO core_schema.user_sessions (tenant_id,user_id,refresh_token,login_at,expires_at,is_active)
VALUES ('00000000-0000-0000-0000-0000000000a1','00000000-0000-0000-0000-0000000000c1','tok1',now(),now()+interval '1 day',true);
