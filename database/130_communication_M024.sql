-- =====================================================================
-- M024  Communication: internal (staff only, 1-to-1 and groups) and external (client through WhatsApp, e-mail or the
--       AuditLens portal), delivery status, channel settings, the Super Admin access log and reminders.
--       Concept: docs/AuditLens_Communication_Module_2026-12-12.md
-- Run after 120. One transaction. Stop the application first, and take a backup.
-- Undo: database/rollback/M024_rollback.sql
-- =====================================================================
BEGIN;

-- ---- conversations ---------------------------------------------------------------------------------------------
-- channel 'internal' = staff only.  'portal', 'whatsapp', 'email' = a conversation with a client (organization_id).
ALTER TABLE communication_schema.conversations
  ADD COLUMN is_group            boolean      NOT NULL DEFAULT false,
  ADD COLUMN is_sensitive        boolean      NOT NULL DEFAULT false,  -- a Super Admin must give a reason to open it
  ADD COLUMN status              varchar(12)  NOT NULL DEFAULT 'open',
  ADD COLUMN external_address    varchar(255) NULL,                    -- the phone or e-mail of a sender not yet matched to a client
  ADD COLUMN assigned_to         uuid         NULL,                    -- who answers this client conversation
  ADD COLUMN audit_engagement_id uuid         NULL,                    -- an engagement-specific discussion
  ADD COLUMN created_by          uuid         NULL,
  ADD CONSTRAINT ck_conversations_status CHECK (status IN ('open', 'unassigned', 'closed')),
  ADD CONSTRAINT ck_conversations_unassigned CHECK ((status = 'unassigned') = (channel IN ('whatsapp', 'email') AND organization_id IS NULL)),
  ADD CONSTRAINT ck_conversations_group_internal CHECK (NOT is_group OR channel = 'internal'),
  ADD CONSTRAINT fk_conversations_assigned_to FOREIGN KEY (assigned_to, tenant_id) REFERENCES core_schema.users (user_id, tenant_id),
  ADD CONSTRAINT fk_conversations_created_by  FOREIGN KEY (created_by, tenant_id)  REFERENCES core_schema.users (user_id, tenant_id),
  ADD CONSTRAINT fk_conversations_engagement  FOREIGN KEY (audit_engagement_id)    REFERENCES audit_schema.audit_engagements (audit_engagement_id);
-- one WhatsApp and one e-mail conversation per client; one per unknown sender
CREATE UNIQUE INDEX uq_conversations_client_channel ON communication_schema.conversations (tenant_id, organization_id, channel)
  WHERE channel IN ('whatsapp', 'email') AND organization_id IS NOT NULL;
CREATE UNIQUE INDEX uq_conversations_unknown_sender ON communication_schema.conversations (tenant_id, channel, lower(external_address))
  WHERE status = 'unassigned';

ALTER TABLE communication_schema.conversation_participants
  ADD CONSTRAINT uq_conversation_participants UNIQUE (conversation_id, user_id);
-- two people stays the rule for one-to-one chats; a group and a client's WhatsApp/e-mail conversation (several staff may answer) have more
CREATE OR REPLACE FUNCTION communication_schema.fn_participants_max_two() RETURNS trigger AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM communication_schema.conversations c WHERE c.conversation_id = NEW.conversation_id AND NOT c.is_group AND c.channel IN ('internal', 'portal'))
     AND (SELECT count(*) FROM communication_schema.conversation_participants WHERE conversation_id = NEW.conversation_id) >= 2 THEN
    RAISE EXCEPTION 'conversation % already has two participants (a one-to-one chat)', NEW.conversation_id;
  END IF;
  RETURN NEW;
END $$ LANGUAGE plpgsql;

-- ---- messages --------------------------------------------------------------------------------------------------
ALTER TABLE communication_schema.messages
  ADD COLUMN direction           varchar(8)   NOT NULL DEFAULT 'internal',
  ADD COLUMN purpose             varchar(20)  NULL,
  ADD COLUMN delivery_status     varchar(10)  NULL,
  ADD COLUMN delivery_error      text         NULL,
  ADD COLUMN delivery_updated_at timestamptz  NULL,
  ADD COLUMN document_request_id uuid         NULL,
  ADD COLUMN external_address    varchar(255) NULL,                    -- the number or e-mail it came from or went to
  ADD CONSTRAINT ck_messages_direction CHECK (direction IN ('internal', 'in', 'out')),
  ADD CONSTRAINT ck_messages_direction_source CHECK ((direction = 'internal') = (source = 'internal')),
  ADD CONSTRAINT ck_messages_purpose CHECK (purpose IN ('message', 'document_request', 'reminder', 'overdue', 'query', 'query_reply', 'update')),
  ADD CONSTRAINT ck_messages_delivery CHECK (delivery_status IN ('queued', 'sent', 'delivered', 'read', 'failed', 'received')),
  ADD CONSTRAINT fk_messages_document_request FOREIGN KEY (document_request_id) REFERENCES document_schema.document_requests (request_id);
-- a message the provider sends twice (webhook retry) is stored once
CREATE UNIQUE INDEX uq_messages_external_ref ON communication_schema.messages (tenant_id, source, external_ref) WHERE external_ref IS NOT NULL;
CREATE INDEX ix_messages_document_request ON communication_schema.messages (document_request_id) WHERE document_request_id IS NOT NULL;
CREATE INDEX ix_messages_content_search ON communication_schema.messages USING gin (to_tsvector('simple', content));

-- ---- channel settings per firm (no secrets here: keys stay in the server's .env) ------------------------------
CREATE SEQUENCE communication_schema.channel_settings_number;
CREATE TABLE communication_schema.channel_settings (
  channel_setting_id uuid PRIMARY KEY DEFAULT core_schema.next_id('communication_schema.channel_settings_number'::regclass),
  tenant_id      uuid         NOT NULL REFERENCES core_schema.tenants (tenant_id),
  channel        varchar(10)  NOT NULL,
  provider       varchar(10)  NOT NULL DEFAULT 'test',
  is_enabled     boolean      NOT NULL DEFAULT false,
  sender_address varchar(255) NULL,           -- the firm's WhatsApp number or Gmail address
  auto_reminders boolean      NOT NULL DEFAULT true,
  reminder_days  integer      NOT NULL DEFAULT 3,  -- remind this many days before the due date
  updated_by     uuid         NULL,
  updated_at     timestamptz  NOT NULL DEFAULT now(),
  CONSTRAINT uq_channel_settings UNIQUE (tenant_id, channel),
  CONSTRAINT ck_channel_settings_channel  CHECK (channel IN ('whatsapp', 'email')),
  CONSTRAINT ck_channel_settings_provider CHECK (provider IN ('test', 'meta', 'gmail')),
  CONSTRAINT ck_channel_settings_days     CHECK (reminder_days BETWEEN 0 AND 30),
  CONSTRAINT fk_channel_settings_updated_by FOREIGN KEY (updated_by, tenant_id) REFERENCES core_schema.users (user_id, tenant_id));
ALTER SEQUENCE communication_schema.channel_settings_number OWNED BY communication_schema.channel_settings.channel_setting_id;

-- ---- who opened which conversation without being in it (Super Admin oversight) --------------------------------
CREATE SEQUENCE communication_schema.access_log_number;
CREATE TABLE communication_schema.access_log (
  access_id       uuid PRIMARY KEY DEFAULT core_schema.next_id('communication_schema.access_log_number'::regclass),
  tenant_id       uuid        NOT NULL,
  user_id         uuid        NOT NULL,
  conversation_id uuid        NOT NULL REFERENCES communication_schema.conversations (conversation_id),
  reason          text        NULL,
  opened_at       timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT fk_access_log_user FOREIGN KEY (user_id, tenant_id) REFERENCES core_schema.users (user_id, tenant_id));
ALTER SEQUENCE communication_schema.access_log_number OWNED BY communication_schema.access_log.access_id;
CREATE INDEX ix_access_log_tenant ON communication_schema.access_log (tenant_id, opened_at DESC);

-- ---- automatic reminders: one per request, kind and day ------------------------------------------------------------
CREATE TABLE communication_schema.reminder_log (
  request_id uuid        NOT NULL REFERENCES document_schema.document_requests (request_id),
  kind       varchar(8)  NOT NULL,
  sent_on    date        NOT NULL,
  message_id uuid        NULL REFERENCES communication_schema.messages (message_id),
  PRIMARY KEY (request_id, kind, sent_on),
  CONSTRAINT ck_reminder_log_kind CHECK (kind IN ('reminder', 'overdue')));

-- ---- existing chats between staff and a client login become the client's portal conversations ------------------
WITH c AS (
  SELECT p.conversation_id, min(uo.organization_id::text)::uuid AS org
    FROM communication_schema.conversation_participants p
    JOIN core_schema.users u ON u.user_id = p.user_id
    JOIN core_schema.roles r ON r.role_id = u.role_id AND r.role_code = 'client'
    JOIN core_schema.user_organizations uo ON uo.user_id = u.user_id AND NOT uo.is_deleted AND uo.is_primary
   GROUP BY p.conversation_id)
UPDATE communication_schema.conversations x SET channel = 'portal', organization_id = COALESCE(x.organization_id, c.org)
  FROM c WHERE x.conversation_id = c.conversation_id;
UPDATE communication_schema.messages m
   SET source = 'portal', purpose = 'message',
       direction = CASE WHEN r.role_code = 'client' THEN 'in' ELSE 'out' END,
       delivery_status = CASE WHEN r.role_code = 'client' THEN 'received' WHEN m.is_read THEN 'read' ELSE 'delivered' END
  FROM communication_schema.conversations c, core_schema.users u, core_schema.roles r
 WHERE c.conversation_id = m.conversation_id AND c.channel = 'portal' AND u.user_id = m.sender_id AND r.role_id = u.role_id;
UPDATE communication_schema.conversations c SET assigned_to = o.relationship_manager_id
  FROM core_schema.organizations o WHERE c.channel = 'portal' AND o.organization_id = c.organization_id AND c.assigned_to IS NULL;

-- every firm gets its two channels, switched off, in test mode
INSERT INTO communication_schema.channel_settings (tenant_id, channel)
SELECT t.tenant_id, ch FROM core_schema.tenants t CROSS JOIN (VALUES ('whatsapp'), ('email')) v(ch) WHERE t.tenant_code <> 'PLATFORM'
ON CONFLICT DO NOTHING;

COMMIT;
