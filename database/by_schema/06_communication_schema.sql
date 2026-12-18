-- =====================================================================
-- 06_communication_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for communication_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: fn_participants_max_two(); Type: FUNCTION; Schema: communication_schema; Owner: -
--

CREATE FUNCTION communication_schema.fn_participants_max_two() RETURNS trigger
    LANGUAGE plpgsql
    AS $$
BEGIN
  IF EXISTS (SELECT 1 FROM communication_schema.conversations c WHERE c.conversation_id = NEW.conversation_id AND NOT c.is_group AND c.channel IN ('internal', 'portal'))
     AND (SELECT count(*) FROM communication_schema.conversation_participants WHERE conversation_id = NEW.conversation_id) >= 2 THEN
    RAISE EXCEPTION 'conversation % already has two participants (a one-to-one chat)', NEW.conversation_id;
  END IF;
  RETURN NEW;
END $$;

--
-- Name: access_log; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.access_log (
    access_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    conversation_id uuid NOT NULL,
    reason text,
    opened_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: channel_settings; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.channel_settings (
    channel_setting_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    channel character varying(10) NOT NULL,
    provider character varying(10) DEFAULT 'test'::character varying NOT NULL,
    is_enabled boolean DEFAULT false NOT NULL,
    sender_address character varying(255),
    auto_reminders boolean DEFAULT true NOT NULL,
    reminder_days integer DEFAULT 3 NOT NULL,
    updated_by uuid,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_channel_settings_channel CHECK ((channel IN ('whatsapp', 'email'))),
    CONSTRAINT ck_channel_settings_days CHECK (((reminder_days >= 0) AND (reminder_days <= 30))),
    CONSTRAINT ck_channel_settings_provider CHECK ((provider IN ('test', 'meta', 'gmail')))
);

--
-- Name: conversation_participants; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.conversation_participants (
    participant_id uuid NOT NULL,
    conversation_id uuid NOT NULL,
    user_id uuid NOT NULL,
    role character varying(10) DEFAULT 'member'::character varying NOT NULL,
    joined_at timestamp with time zone DEFAULT now() NOT NULL,
    tenant_id uuid NOT NULL,
    CONSTRAINT conversation_participants_role_check CHECK ((role IN ('owner', 'member')))
);

--
-- Name: conversations; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.conversations (
    conversation_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    task_id uuid,
    channel character varying(15) NOT NULL,
    title character varying(255),
    is_resolved boolean DEFAULT false NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    is_group boolean DEFAULT false NOT NULL,
    is_sensitive boolean DEFAULT false NOT NULL,
    status character varying(12) DEFAULT 'open'::character varying NOT NULL,
    external_address character varying(255),
    assigned_to uuid,
    audit_engagement_id uuid,
    created_by uuid,
    CONSTRAINT ck_conversations_group_internal CHECK (((NOT is_group) OR ((channel)::text = 'internal'::text))),
    CONSTRAINT ck_conversations_status CHECK ((status IN ('open', 'unassigned', 'closed'))),
    CONSTRAINT ck_conversations_unassigned CHECK ((((status)::text = 'unassigned'::text) = ((channel IN ('whatsapp', 'email')) AND (organization_id IS NULL)))),
    CONSTRAINT conversations_channel_check CHECK ((channel IN ('internal', 'whatsapp', 'email', 'sms', 'portal')))
);

--
-- Name: message_attachments; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.message_attachments (
    attachment_id uuid NOT NULL,
    message_id uuid NOT NULL,
    document_id uuid,
    file_name character varying(500),
    file_url text,
    tenant_id uuid NOT NULL,
    CONSTRAINT ck_attachment_has_target CHECK (((document_id IS NOT NULL) OR (file_name IS NOT NULL))),
    CONSTRAINT ck_attachment_url_not_presigned CHECK (((file_url IS NULL) OR (file_url !~* 'x-amz-'::text)))
);

--
-- Name: messages; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.messages (
    message_id uuid NOT NULL,
    conversation_id uuid NOT NULL,
    sender_id uuid,
    content text NOT NULL,
    message_type character varying(15) DEFAULT 'text'::character varying NOT NULL,
    source character varying(15) DEFAULT 'internal'::character varying NOT NULL,
    sent_at timestamp with time zone DEFAULT now() NOT NULL,
    is_read boolean DEFAULT false NOT NULL,
    subject character varying(500),
    external_ref character varying(255),
    read_at timestamp with time zone,
    tenant_id uuid NOT NULL,
    direction character varying(8) DEFAULT 'internal'::character varying NOT NULL,
    purpose character varying(20),
    delivery_status character varying(10),
    delivery_error text,
    delivery_updated_at timestamp with time zone,
    document_request_id uuid,
    external_address character varying(255),
    CONSTRAINT ck_messages_delivery CHECK ((delivery_status IN ('queued', 'sent', 'delivered', 'read', 'failed', 'received'))),
    CONSTRAINT ck_messages_direction CHECK ((direction IN ('internal', 'in', 'out'))),
    CONSTRAINT ck_messages_direction_source CHECK ((((direction)::text = 'internal'::text) = ((source)::text = 'internal'::text))),
    CONSTRAINT ck_messages_purpose CHECK ((purpose IN ('message', 'document_request', 'reminder', 'overdue', 'query', 'query_reply', 'update'))),
    CONSTRAINT ck_messages_read_at_needs_read CHECK (((read_at IS NULL) OR is_read)),
    CONSTRAINT messages_message_type_check CHECK ((message_type IN ('text', 'document', 'system'))),
    CONSTRAINT messages_source_check CHECK ((source IN ('internal', 'whatsapp', 'email', 'portal')))
);

--
-- Name: reminder_log; Type: TABLE; Schema: communication_schema; Owner: -
--

CREATE TABLE communication_schema.reminder_log (
    request_id uuid NOT NULL,
    kind character varying(8) NOT NULL,
    sent_on date NOT NULL,
    message_id uuid,
    CONSTRAINT ck_reminder_log_kind CHECK ((kind IN ('reminder', 'overdue')))
);

--
-- Name: access_log_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.access_log_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: channel_settings_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.channel_settings_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: conversation_participants_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.conversation_participants_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: conversations_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.conversations_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: message_attachments_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.message_attachments_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: messages_number; Type: SEQUENCE; Schema: communication_schema; Owner: -
--

CREATE SEQUENCE communication_schema.messages_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: access_log_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.access_log_number OWNED BY communication_schema.access_log.access_id;

--
-- Name: channel_settings_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.channel_settings_number OWNED BY communication_schema.channel_settings.channel_setting_id;

--
-- Name: conversation_participants_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.conversation_participants_number OWNED BY communication_schema.conversation_participants.participant_id;

--
-- Name: conversations_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.conversations_number OWNED BY communication_schema.conversations.conversation_id;

--
-- Name: message_attachments_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.message_attachments_number OWNED BY communication_schema.message_attachments.attachment_id;

--
-- Name: messages_number; Type: SEQUENCE OWNED BY; Schema: communication_schema; Owner: -
--

ALTER SEQUENCE communication_schema.messages_number OWNED BY communication_schema.messages.message_id;

--
-- Name: access_log access_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.access_log ALTER COLUMN access_id SET DEFAULT core_schema.next_id('communication_schema.access_log_number'::regclass);

--
-- Name: channel_settings channel_setting_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings ALTER COLUMN channel_setting_id SET DEFAULT core_schema.next_id('communication_schema.channel_settings_number'::regclass);

--
-- Name: conversation_participants participant_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants ALTER COLUMN participant_id SET DEFAULT core_schema.next_id('communication_schema.conversation_participants_number'::regclass);

--
-- Name: conversations conversation_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations ALTER COLUMN conversation_id SET DEFAULT core_schema.next_id('communication_schema.conversations_number'::regclass);

--
-- Name: message_attachments attachment_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments ALTER COLUMN attachment_id SET DEFAULT core_schema.next_id('communication_schema.message_attachments_number'::regclass);

--
-- Name: messages message_id; Type: DEFAULT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages ALTER COLUMN message_id SET DEFAULT core_schema.next_id('communication_schema.messages_number'::regclass);

--
-- Name: access_log access_log_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.access_log
    ADD CONSTRAINT access_log_pkey PRIMARY KEY (access_id);

--
-- Name: channel_settings channel_settings_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings
    ADD CONSTRAINT channel_settings_pkey PRIMARY KEY (channel_setting_id);

--
-- Name: conversation_participants conversation_participants_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT conversation_participants_pkey PRIMARY KEY (participant_id);

--
-- Name: conversations conversations_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT conversations_pkey PRIMARY KEY (conversation_id);

--
-- Name: message_attachments message_attachments_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT message_attachments_pkey PRIMARY KEY (attachment_id);

--
-- Name: messages messages_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT messages_pkey PRIMARY KEY (message_id);

--
-- Name: reminder_log reminder_log_pkey; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.reminder_log
    ADD CONSTRAINT reminder_log_pkey PRIMARY KEY (request_id, kind, sent_on);

--
-- Name: channel_settings uq_channel_settings; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.channel_settings
    ADD CONSTRAINT uq_channel_settings UNIQUE (tenant_id, channel);

--
-- Name: conversation_participants uq_conversation_participants; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT uq_conversation_participants UNIQUE (conversation_id, user_id);

--
-- Name: conversations uq_conversations_id_tenant; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversations
    ADD CONSTRAINT uq_conversations_id_tenant UNIQUE (conversation_id, tenant_id);

--
-- Name: messages uq_messages_id_tenant; Type: CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT uq_messages_id_tenant UNIQUE (message_id, tenant_id);

--
-- Name: ix_access_log_tenant; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_access_log_tenant ON communication_schema.access_log USING btree (tenant_id, opened_at DESC);

--
-- Name: ix_attachments_document; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_attachments_document ON communication_schema.message_attachments USING btree (document_id) WHERE (document_id IS NOT NULL);

--
-- Name: ix_attachments_message; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_attachments_message ON communication_schema.message_attachments USING btree (message_id);

--
-- Name: ix_conv_participants_user; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_conv_participants_user ON communication_schema.conversation_participants USING btree (user_id);

--
-- Name: ix_conversations_org; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_conversations_org ON communication_schema.conversations USING btree (tenant_id, organization_id);

--
-- Name: ix_conversations_task; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_conversations_task ON communication_schema.conversations USING btree (task_id);

--
-- Name: ix_messages_content_search; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_messages_content_search ON communication_schema.messages USING gin (to_tsvector('simple'::regconfig, content));

--
-- Name: ix_messages_conv_sent; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_messages_conv_sent ON communication_schema.messages USING btree (conversation_id, sent_at);

--
-- Name: ix_messages_document_request; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_messages_document_request ON communication_schema.messages USING btree (document_request_id) WHERE (document_request_id IS NOT NULL);

--
-- Name: ix_messages_unread; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE INDEX ix_messages_unread ON communication_schema.messages USING btree (conversation_id, sender_id) WHERE (is_read = false);

--
-- Name: uq_attachment_message_document; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_attachment_message_document ON communication_schema.message_attachments USING btree (message_id, document_id) WHERE (document_id IS NOT NULL);

--
-- Name: uq_conv_participants; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_conv_participants ON communication_schema.conversation_participants USING btree (conversation_id, user_id);

--
-- Name: uq_conversations_client_channel; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_conversations_client_channel ON communication_schema.conversations USING btree (tenant_id, organization_id, channel) WHERE ((channel IN ('whatsapp', 'email')) AND (organization_id IS NOT NULL));

--
-- Name: uq_conversations_unknown_sender; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_conversations_unknown_sender ON communication_schema.conversations USING btree (tenant_id, channel, lower((external_address)::text)) WHERE ((status)::text = 'unassigned'::text);

--
-- Name: uq_messages_external_ref; Type: INDEX; Schema: communication_schema; Owner: -
--

CREATE UNIQUE INDEX uq_messages_external_ref ON communication_schema.messages USING btree (tenant_id, source, external_ref) WHERE (external_ref IS NOT NULL);

--
-- Name: access_log access_log_conversation_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.access_log
    ADD CONSTRAINT access_log_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id);

--
-- Name: conversation_participants conversation_participants_conversation_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT conversation_participants_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id);

--
-- Name: message_attachments fk_attachments_msg_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT fk_attachments_msg_tenant FOREIGN KEY (message_id, tenant_id) REFERENCES communication_schema.messages(message_id, tenant_id);

--
-- Name: messages fk_messages_conv_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT fk_messages_conv_tenant FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id);

--
-- Name: conversation_participants fk_participants_conv_tenant; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.conversation_participants
    ADD CONSTRAINT fk_participants_conv_tenant FOREIGN KEY (conversation_id, tenant_id) REFERENCES communication_schema.conversations(conversation_id, tenant_id);

--
-- Name: message_attachments message_attachments_message_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.message_attachments
    ADD CONSTRAINT message_attachments_message_id_fkey FOREIGN KEY (message_id) REFERENCES communication_schema.messages(message_id);

--
-- Name: messages messages_conversation_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.messages
    ADD CONSTRAINT messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES communication_schema.conversations(conversation_id);

--
-- Name: reminder_log reminder_log_message_id_fkey; Type: FK CONSTRAINT; Schema: communication_schema; Owner: -
--

ALTER TABLE ONLY communication_schema.reminder_log
    ADD CONSTRAINT reminder_log_message_id_fkey FOREIGN KEY (message_id) REFERENCES communication_schema.messages(message_id);

--
-- Name: conversation_participants trg_participants_max_two; Type: TRIGGER; Schema: communication_schema; Owner: -
--

CREATE TRIGGER trg_participants_max_two BEFORE INSERT ON communication_schema.conversation_participants FOR EACH ROW EXECUTE FUNCTION communication_schema.fn_participants_max_two();

COMMIT;
