-- =====================================================================
-- 02_workflow_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for workflow_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: approval_requests; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.approval_requests (
    approval_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    approval_type character varying(40) NOT NULL,
    entity_type character varying(50),
    entity_id uuid,
    target_user_id uuid,
    requested_by uuid NOT NULL,
    payload jsonb DEFAULT '{}'::jsonb NOT NULL,
    status character varying(15) DEFAULT 'pending'::character varying NOT NULL,
    reject_reason text,
    resolved_by uuid,
    resolved_at timestamp with time zone,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT approval_requests_status_check CHECK ((status IN ('pending', 'approved', 'rejected', 'cancelled')))
);

--
-- Name: calendar_event_shares; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.calendar_event_shares (
    share_id uuid NOT NULL,
    event_id uuid NOT NULL,
    user_id uuid NOT NULL
);

--
-- Name: calendar_events; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.calendar_events (
    event_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    owner_user_id uuid NOT NULL,
    title character varying(255) NOT NULL,
    description text,
    event_date date NOT NULL,
    start_time time without time zone,
    end_time time without time zone,
    event_type character varying(30) NOT NULL,
    remind_minutes integer DEFAULT 30 NOT NULL,
    is_completed boolean DEFAULT false NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: checklist_assignees; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.checklist_assignees (
    checklist_id uuid NOT NULL,
    user_id uuid NOT NULL
);

--
-- Name: checklist_items; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.checklist_items (
    item_id uuid NOT NULL,
    sub_head_id uuid NOT NULL,
    label character varying(500) NOT NULL,
    sort_order smallint DEFAULT 0 NOT NULL,
    is_done boolean DEFAULT false NOT NULL,
    done_by uuid,
    done_at timestamp with time zone
);

--
-- Name: checklist_sub_heads; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.checklist_sub_heads (
    sub_head_id uuid NOT NULL,
    checklist_id uuid NOT NULL,
    title character varying(255) NOT NULL,
    sort_order smallint DEFAULT 0 NOT NULL
);

--
-- Name: checklists; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.checklists (
    checklist_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    task_id uuid,
    scope character varying(15) NOT NULL,
    title character varying(255) NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT checklists_scope_check CHECK ((scope IN ('custom', 'work_item')))
);

--
-- Name: comments; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.comments (
    comment_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    entity_type character varying(50) NOT NULL,
    entity_id uuid NOT NULL,
    user_id uuid NOT NULL,
    content text NOT NULL,
    is_resolved boolean DEFAULT false NOT NULL,
    parent_comment_id uuid,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: notification_preferences; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.notification_preferences (
    preference_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    user_id uuid NOT NULL,
    event_type character varying(50) NOT NULL,
    channel character varying(15) NOT NULL,
    is_enabled boolean DEFAULT true NOT NULL,
    CONSTRAINT notification_preferences_channel_check CHECK ((channel IN ('in_app', 'email', 'sms', 'whatsapp')))
);

--
-- Name: notifications; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.notifications (
    notification_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    user_id uuid,
    notification_type character varying(50) NOT NULL,
    channel character varying(20) NOT NULL,
    subject character varying(255),
    message_body text NOT NULL,
    reference_entity character varying(100),
    reference_id uuid,
    scheduled_at timestamp with time zone,
    sent_at timestamp with time zone,
    delivery_status character varying(30) NOT NULL,
    delivery_response text,
    retry_count integer NOT NULL,
    is_read boolean NOT NULL,
    read_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    severity character varying(10) DEFAULT 'info'::character varying NOT NULL,
    CONSTRAINT ck_notifications_severity CHECK ((severity IN ('info', 'warning', 'danger')))
);

--
-- Name: pending_actions; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.pending_actions (
    action_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    action_type character varying(30) NOT NULL,
    task_id uuid,
    requested_by uuid,
    assigned_to uuid,
    note text,
    new_date date,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    resolved_by uuid,
    row_version integer DEFAULT 1 NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    CONSTRAINT pending_actions_action_type_check CHECK ((action_type IN ('in_review', 'extension_request', 'doc_request', 'query')))
);

--
-- Name: personal_items; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.personal_items (
    personal_item_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    owner_user_id uuid NOT NULL,
    item_kind character varying(20) NOT NULL,
    title character varying(255) NOT NULL,
    detail text,
    item_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    CONSTRAINT personal_items_item_kind_check CHECK ((item_kind IN ('task', 'reminder', 'meeting', 'communication', 'document', 'alert')))
);

--
-- Name: queries; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.queries (
    query_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    task_id uuid NOT NULL,
    raised_by uuid NOT NULL,
    assigned_to uuid,
    question text NOT NULL,
    response text,
    status character varying(10) DEFAULT 'open'::character varying NOT NULL,
    raised_at timestamp with time zone DEFAULT now() NOT NULL,
    resolved_at timestamp with time zone,
    row_version integer DEFAULT 1 NOT NULL,
    CONSTRAINT queries_status_check CHECK ((status IN ('open', 'resolved')))
);

--
-- Name: task_assignees; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.task_assignees (
    task_assignee_id uuid NOT NULL,
    task_id uuid NOT NULL,
    user_id uuid NOT NULL,
    is_lead boolean DEFAULT false NOT NULL,
    assigned_by uuid,
    assigned_at timestamp with time zone DEFAULT now() NOT NULL,
    removed_at timestamp with time zone
);

--
-- Name: task_extension_requests; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.task_extension_requests (
    request_id uuid NOT NULL,
    task_id uuid NOT NULL,
    requested_by uuid NOT NULL,
    original_due_date date NOT NULL,
    proposed_due_date date NOT NULL,
    reason text NOT NULL,
    status character varying(10) DEFAULT 'pending'::character varying NOT NULL,
    resolved_by uuid,
    resolved_at timestamp with time zone,
    resolution_note text,
    CONSTRAINT task_extension_requests_status_check CHECK ((status IN ('pending', 'approved', 'rejected')))
);

--
-- Name: task_reminders; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.task_reminders (
    reminder_id uuid NOT NULL,
    task_id uuid NOT NULL,
    user_id uuid NOT NULL,
    remind_at timestamp with time zone NOT NULL,
    note text,
    is_sent boolean DEFAULT false NOT NULL
);

--
-- Name: task_status_history; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.task_status_history (
    history_id uuid NOT NULL,
    task_id uuid NOT NULL,
    from_status character varying(50),
    to_status character varying(50) NOT NULL,
    changed_by uuid,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    note text
);

--
-- Name: tasks; Type: TABLE; Schema: workflow_schema; Owner: -
--

CREATE TABLE workflow_schema.tasks (
    task_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    audit_engagement_id uuid,
    task_code character varying(50) NOT NULL,
    task_title character varying(255) NOT NULL,
    task_description text,
    task_type character varying(50) NOT NULL,
    task_category character varying(50),
    task_source character varying(50),
    assignee_type character varying(30),
    priority character varying(20) NOT NULL,
    assigned_to uuid,
    assigned_by uuid,
    assigned_at timestamp with time zone,
    start_date date,
    due_date date,
    due_time timestamp with time zone,
    reminder_date timestamp with time zone,
    completed_date date,
    completed_at timestamp with time zone,
    escalation_required boolean NOT NULL,
    escalation_level integer,
    escalated_to uuid,
    escalated_at timestamp with time zone,
    workflow_data jsonb,
    status character varying(30) NOT NULL,
    completion_percentage numeric(5,2) NOT NULL,
    remarks text,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_active boolean NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: approval_requests_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.approval_requests_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: calendar_event_shares_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.calendar_event_shares_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: calendar_events_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.calendar_events_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: checklist_items_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.checklist_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: checklist_sub_heads_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.checklist_sub_heads_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: checklists_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.checklists_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: comments_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.comments_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notification_preferences_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.notification_preferences_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notifications_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.notifications_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: pending_actions_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.pending_actions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: personal_items_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.personal_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: queries_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.queries_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: task_assignees_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.task_assignees_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: task_extension_requests_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.task_extension_requests_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: task_reminders_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.task_reminders_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: task_status_history_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.task_status_history_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: tasks_number; Type: SEQUENCE; Schema: workflow_schema; Owner: -
--

CREATE SEQUENCE workflow_schema.tasks_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: approval_requests_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.approval_requests_number OWNED BY workflow_schema.approval_requests.approval_id;

--
-- Name: calendar_event_shares_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.calendar_event_shares_number OWNED BY workflow_schema.calendar_event_shares.share_id;

--
-- Name: calendar_events_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.calendar_events_number OWNED BY workflow_schema.calendar_events.event_id;

--
-- Name: checklist_items_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.checklist_items_number OWNED BY workflow_schema.checklist_items.item_id;

--
-- Name: checklist_sub_heads_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.checklist_sub_heads_number OWNED BY workflow_schema.checklist_sub_heads.sub_head_id;

--
-- Name: checklists_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.checklists_number OWNED BY workflow_schema.checklists.checklist_id;

--
-- Name: comments_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.comments_number OWNED BY workflow_schema.comments.comment_id;

--
-- Name: notification_preferences_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.notification_preferences_number OWNED BY workflow_schema.notification_preferences.preference_id;

--
-- Name: notifications_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.notifications_number OWNED BY workflow_schema.notifications.notification_id;

--
-- Name: pending_actions_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.pending_actions_number OWNED BY workflow_schema.pending_actions.action_id;

--
-- Name: personal_items_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.personal_items_number OWNED BY workflow_schema.personal_items.personal_item_id;

--
-- Name: queries_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.queries_number OWNED BY workflow_schema.queries.query_id;

--
-- Name: task_assignees_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.task_assignees_number OWNED BY workflow_schema.task_assignees.task_assignee_id;

--
-- Name: task_extension_requests_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.task_extension_requests_number OWNED BY workflow_schema.task_extension_requests.request_id;

--
-- Name: task_reminders_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.task_reminders_number OWNED BY workflow_schema.task_reminders.reminder_id;

--
-- Name: task_status_history_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.task_status_history_number OWNED BY workflow_schema.task_status_history.history_id;

--
-- Name: tasks_number; Type: SEQUENCE OWNED BY; Schema: workflow_schema; Owner: -
--

ALTER SEQUENCE workflow_schema.tasks_number OWNED BY workflow_schema.tasks.task_id;

--
-- Name: approval_requests approval_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests ALTER COLUMN approval_id SET DEFAULT core_schema.next_id('workflow_schema.approval_requests_number'::regclass);

--
-- Name: calendar_event_shares share_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares ALTER COLUMN share_id SET DEFAULT core_schema.next_id('workflow_schema.calendar_event_shares_number'::regclass);

--
-- Name: calendar_events event_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_events ALTER COLUMN event_id SET DEFAULT core_schema.next_id('workflow_schema.calendar_events_number'::regclass);

--
-- Name: checklist_items item_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_items ALTER COLUMN item_id SET DEFAULT core_schema.next_id('workflow_schema.checklist_items_number'::regclass);

--
-- Name: checklist_sub_heads sub_head_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_sub_heads ALTER COLUMN sub_head_id SET DEFAULT core_schema.next_id('workflow_schema.checklist_sub_heads_number'::regclass);

--
-- Name: checklists checklist_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists ALTER COLUMN checklist_id SET DEFAULT core_schema.next_id('workflow_schema.checklists_number'::regclass);

--
-- Name: comments comment_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments ALTER COLUMN comment_id SET DEFAULT core_schema.next_id('workflow_schema.comments_number'::regclass);

--
-- Name: notification_preferences preference_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notification_preferences ALTER COLUMN preference_id SET DEFAULT core_schema.next_id('workflow_schema.notification_preferences_number'::regclass);

--
-- Name: notifications notification_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications ALTER COLUMN notification_id SET DEFAULT core_schema.next_id('workflow_schema.notifications_number'::regclass);

--
-- Name: pending_actions action_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions ALTER COLUMN action_id SET DEFAULT core_schema.next_id('workflow_schema.pending_actions_number'::regclass);

--
-- Name: personal_items personal_item_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.personal_items ALTER COLUMN personal_item_id SET DEFAULT core_schema.next_id('workflow_schema.personal_items_number'::regclass);

--
-- Name: queries query_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries ALTER COLUMN query_id SET DEFAULT core_schema.next_id('workflow_schema.queries_number'::regclass);

--
-- Name: task_assignees task_assignee_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees ALTER COLUMN task_assignee_id SET DEFAULT core_schema.next_id('workflow_schema.task_assignees_number'::regclass);

--
-- Name: task_extension_requests request_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests ALTER COLUMN request_id SET DEFAULT core_schema.next_id('workflow_schema.task_extension_requests_number'::regclass);

--
-- Name: task_reminders reminder_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_reminders ALTER COLUMN reminder_id SET DEFAULT core_schema.next_id('workflow_schema.task_reminders_number'::regclass);

--
-- Name: task_status_history history_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_status_history ALTER COLUMN history_id SET DEFAULT core_schema.next_id('workflow_schema.task_status_history_number'::regclass);

--
-- Name: tasks task_id; Type: DEFAULT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks ALTER COLUMN task_id SET DEFAULT core_schema.next_id('workflow_schema.tasks_number'::regclass);

--
-- Name: approval_requests approval_requests_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.approval_requests
    ADD CONSTRAINT approval_requests_pkey PRIMARY KEY (approval_id);

--
-- Name: calendar_event_shares calendar_event_shares_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares
    ADD CONSTRAINT calendar_event_shares_pkey PRIMARY KEY (share_id);

--
-- Name: calendar_events calendar_events_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_events
    ADD CONSTRAINT calendar_events_pkey PRIMARY KEY (event_id);

--
-- Name: checklist_assignees checklist_assignees_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_assignees
    ADD CONSTRAINT checklist_assignees_pkey PRIMARY KEY (checklist_id, user_id);

--
-- Name: checklist_items checklist_items_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_items
    ADD CONSTRAINT checklist_items_pkey PRIMARY KEY (item_id);

--
-- Name: checklist_sub_heads checklist_sub_heads_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_sub_heads
    ADD CONSTRAINT checklist_sub_heads_pkey PRIMARY KEY (sub_head_id);

--
-- Name: checklists checklists_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_pkey PRIMARY KEY (checklist_id);

--
-- Name: comments comments_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments
    ADD CONSTRAINT comments_pkey PRIMARY KEY (comment_id);

--
-- Name: notification_preferences notification_preferences_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notification_preferences
    ADD CONSTRAINT notification_preferences_pkey PRIMARY KEY (preference_id);

--
-- Name: notifications notifications_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.notifications
    ADD CONSTRAINT notifications_pkey PRIMARY KEY (notification_id);

--
-- Name: pending_actions pending_actions_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_pkey PRIMARY KEY (action_id);

--
-- Name: personal_items personal_items_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.personal_items
    ADD CONSTRAINT personal_items_pkey PRIMARY KEY (personal_item_id);

--
-- Name: queries queries_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_pkey PRIMARY KEY (query_id);

--
-- Name: task_assignees task_assignees_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees
    ADD CONSTRAINT task_assignees_pkey PRIMARY KEY (task_assignee_id);

--
-- Name: task_extension_requests task_extension_requests_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests
    ADD CONSTRAINT task_extension_requests_pkey PRIMARY KEY (request_id);

--
-- Name: task_reminders task_reminders_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_reminders
    ADD CONSTRAINT task_reminders_pkey PRIMARY KEY (reminder_id);

--
-- Name: task_status_history task_status_history_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_status_history
    ADD CONSTRAINT task_status_history_pkey PRIMARY KEY (history_id);

--
-- Name: tasks tasks_pkey; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT tasks_pkey PRIMARY KEY (task_id);

--
-- Name: calendar_event_shares uq_calendar_event_shares; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares
    ADD CONSTRAINT uq_calendar_event_shares UNIQUE (event_id, user_id);

--
-- Name: tasks uq_tasks_task_code; Type: CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.tasks
    ADD CONSTRAINT uq_tasks_task_code UNIQUE (task_code);

--
-- Name: ix_calendar_owner_date; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_calendar_owner_date ON workflow_schema.calendar_events USING btree (owner_user_id, event_date) WHERE (is_deleted = false);

--
-- Name: ix_calendar_shares_user; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_calendar_shares_user ON workflow_schema.calendar_event_shares USING btree (user_id);

--
-- Name: ix_checklist_items_sub_head; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_checklist_items_sub_head ON workflow_schema.checklist_items USING btree (sub_head_id);

--
-- Name: ix_checklist_sub_heads_checklist; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_checklist_sub_heads_checklist ON workflow_schema.checklist_sub_heads USING btree (checklist_id);

--
-- Name: ix_checklists_organization; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_checklists_organization ON workflow_schema.checklists USING btree (organization_id);

--
-- Name: ix_checklists_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_checklists_task ON workflow_schema.checklists USING btree (task_id);

--
-- Name: ix_comments_parent_comment; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_comments_parent_comment ON workflow_schema.comments USING btree (parent_comment_id);

--
-- Name: ix_notifications_organization; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_notifications_organization ON workflow_schema.notifications USING btree (organization_id);

--
-- Name: ix_notifications_user_read; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_notifications_user_read ON workflow_schema.notifications USING btree (user_id, is_read, created_at DESC) WHERE (is_deleted = false);

--
-- Name: ix_pending_actions_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_pending_actions_task ON workflow_schema.pending_actions USING btree (task_id);

--
-- Name: ix_queries_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_queries_task ON workflow_schema.queries USING btree (task_id);

--
-- Name: ix_task_assignees_user; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_task_assignees_user ON workflow_schema.task_assignees USING btree (user_id) WHERE (removed_at IS NULL);

--
-- Name: ix_task_extension_requests_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_task_extension_requests_task ON workflow_schema.task_extension_requests USING btree (task_id);

--
-- Name: ix_task_reminders_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_task_reminders_task ON workflow_schema.task_reminders USING btree (task_id);

--
-- Name: ix_task_status_history_task; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_task_status_history_task ON workflow_schema.task_status_history USING btree (task_id);

--
-- Name: ix_tasks_assigned_status; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_tasks_assigned_status ON workflow_schema.tasks USING btree (assigned_to, status) WHERE (is_deleted = false);

--
-- Name: ix_tasks_audit_engagement; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_tasks_audit_engagement ON workflow_schema.tasks USING btree (audit_engagement_id);

--
-- Name: ix_tasks_organization; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_tasks_organization ON workflow_schema.tasks USING btree (organization_id) WHERE (is_deleted = false);

--
-- Name: ix_tasks_tenant_status_due; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE INDEX ix_tasks_tenant_status_due ON workflow_schema.tasks USING btree (tenant_id, status, due_date) WHERE (is_deleted = false);

--
-- Name: uq_notification_prefs; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE UNIQUE INDEX uq_notification_prefs ON workflow_schema.notification_preferences USING btree (user_id, event_type, channel);

--
-- Name: uq_task_assignees_active; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE UNIQUE INDEX uq_task_assignees_active ON workflow_schema.task_assignees USING btree (task_id, user_id) WHERE (removed_at IS NULL);

--
-- Name: uq_task_assignees_one_lead; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE UNIQUE INDEX uq_task_assignees_one_lead ON workflow_schema.task_assignees USING btree (task_id) WHERE (is_lead AND (removed_at IS NULL));

--
-- Name: uq_tasks_tenant_code; Type: INDEX; Schema: workflow_schema; Owner: -
--

CREATE UNIQUE INDEX uq_tasks_tenant_code ON workflow_schema.tasks USING btree (tenant_id, task_code) WHERE (is_deleted = false);

--
-- Name: calendar_event_shares calendar_event_shares_event_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.calendar_event_shares
    ADD CONSTRAINT calendar_event_shares_event_id_fkey FOREIGN KEY (event_id) REFERENCES workflow_schema.calendar_events(event_id);

--
-- Name: checklist_assignees checklist_assignees_checklist_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_assignees
    ADD CONSTRAINT checklist_assignees_checklist_id_fkey FOREIGN KEY (checklist_id) REFERENCES workflow_schema.checklists(checklist_id);

--
-- Name: checklist_items checklist_items_sub_head_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_items
    ADD CONSTRAINT checklist_items_sub_head_id_fkey FOREIGN KEY (sub_head_id) REFERENCES workflow_schema.checklist_sub_heads(sub_head_id);

--
-- Name: checklist_sub_heads checklist_sub_heads_checklist_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklist_sub_heads
    ADD CONSTRAINT checklist_sub_heads_checklist_id_fkey FOREIGN KEY (checklist_id) REFERENCES workflow_schema.checklists(checklist_id);

--
-- Name: checklists checklists_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.checklists
    ADD CONSTRAINT checklists_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: comments comments_parent_comment_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.comments
    ADD CONSTRAINT comments_parent_comment_id_fkey FOREIGN KEY (parent_comment_id) REFERENCES workflow_schema.comments(comment_id);

--
-- Name: pending_actions pending_actions_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.pending_actions
    ADD CONSTRAINT pending_actions_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: queries queries_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.queries
    ADD CONSTRAINT queries_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: task_assignees task_assignees_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_assignees
    ADD CONSTRAINT task_assignees_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: task_extension_requests task_extension_requests_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_extension_requests
    ADD CONSTRAINT task_extension_requests_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: task_reminders task_reminders_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_reminders
    ADD CONSTRAINT task_reminders_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

--
-- Name: task_status_history task_status_history_task_id_fkey; Type: FK CONSTRAINT; Schema: workflow_schema; Owner: -
--

ALTER TABLE ONLY workflow_schema.task_status_history
    ADD CONSTRAINT task_status_history_task_id_fkey FOREIGN KEY (task_id) REFERENCES workflow_schema.tasks(task_id);

COMMIT;
