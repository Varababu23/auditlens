-- M021: the audit checklist keeps three notes next to each answer: papers obtained, where they are filed, and remarks.
BEGIN;
ALTER TABLE audit_schema.audit_questionnaire_responses
    ADD COLUMN IF NOT EXISTS documentation varchar(30),
    ADD COLUMN IF NOT EXISTS location      varchar(100),
    ADD COLUMN IF NOT EXISTS remarks       text;
COMMIT;
