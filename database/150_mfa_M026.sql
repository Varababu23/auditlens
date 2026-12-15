-- =====================================================================
-- M026  Two-step login (approval A3, 12 Dec 2026): one row per person who has set up an authenticator app.
--       The secret is stored encrypted (key only in backend/.env, PORTAL_SECRET_KEY); recovery codes only as SHA-256.
--       users.mfa_enabled stays the quick on/off flag and follows this table.
-- Run after 140. One transaction. Undo: database/rollback/M026_rollback.sql
-- =====================================================================
BEGIN;

CREATE SEQUENCE core_schema.user_mfa_number;
CREATE TABLE core_schema.user_mfa (
  mfa_id           uuid PRIMARY KEY DEFAULT core_schema.next_id('core_schema.user_mfa_number'::regclass),
  tenant_id        uuid        NOT NULL,
  user_id          uuid        NOT NULL,
  secret_encrypted text        NOT NULL,            -- Fernet token of the base32 secret; never the plain secret
  enabled_at       timestamptz NULL,                -- NULL = set-up started, not yet confirmed with a code
  last_step        bigint      NULL,                -- the 30-second step of the last accepted code: a code is never accepted twice
  recovery_hashes  text[]      NOT NULL DEFAULT '{}',  -- SHA-256 of each unused one-time recovery code
  created_at       timestamptz NOT NULL DEFAULT now(),
  updated_at       timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT uq_user_mfa_user UNIQUE (user_id),
  CONSTRAINT fk_user_mfa_user FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users (user_id, tenant_id),
  CONSTRAINT ck_user_mfa_secret CHECK (secret_encrypted LIKE 'gAAAAA%'),   -- looks like a Fernet token, so a plain secret is refused
  CONSTRAINT ck_user_mfa_recovery CHECK (cardinality(recovery_hashes) <= 10));
ALTER SEQUENCE core_schema.user_mfa_number OWNED BY core_schema.user_mfa.mfa_id;

COMMIT;
