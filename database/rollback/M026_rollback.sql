-- =====================================================================
-- Undo M026. One transaction. Everyone's two-step login is switched off (they log in with the password only again).
-- =====================================================================
BEGIN;
UPDATE core_schema.users SET mfa_enabled = false WHERE mfa_enabled AND user_id IN (SELECT user_id FROM core_schema.user_mfa);
DROP TABLE core_schema.user_mfa;
COMMIT;
