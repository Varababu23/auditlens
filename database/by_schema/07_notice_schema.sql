-- =====================================================================
-- 07_notice_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for notice_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: notice_responses; Type: TABLE; Schema: notice_schema; Owner: -
--

CREATE TABLE notice_schema.notice_responses (
    response_id uuid NOT NULL,
    notice_id uuid NOT NULL,
    response_date date NOT NULL,
    response_text text,
    filed_by uuid,
    ack_no character varying(100),
    document_id uuid,
    created_at timestamp with time zone DEFAULT now() NOT NULL
);

--
-- Name: notice_workflow_history; Type: TABLE; Schema: notice_schema; Owner: -
--

CREATE TABLE notice_schema.notice_workflow_history (
    history_id uuid NOT NULL,
    notice_id uuid NOT NULL,
    from_stage character varying(50),
    to_stage character varying(50) NOT NULL,
    changed_by uuid,
    changed_at timestamp with time zone DEFAULT now() NOT NULL,
    note text
);

--
-- Name: notices; Type: TABLE; Schema: notice_schema; Owner: -
--

CREATE TABLE notice_schema.notices (
    notice_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    notice_no character varying(100),
    notice_type character varying(100) NOT NULL,
    issuing_authority character varying(255) NOT NULL,
    notice_date date NOT NULL,
    response_due_date date,
    severity character varying(10) DEFAULT 'medium'::character varying NOT NULL,
    status character varying(20) DEFAULT 'open'::character varying NOT NULL,
    assigned_to uuid,
    workflow_stage character varying(50),
    description text,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    subject character varying(500),
    notice_sub_type character varying(100),
    CONSTRAINT notices_severity_check CHECK ((severity IN ('low', 'medium', 'high', 'critical'))),
    CONSTRAINT notices_status_check CHECK ((status IN ('open', 'in_progress', 'responded', 'closed')))
);

--
-- Name: notice_responses_number; Type: SEQUENCE; Schema: notice_schema; Owner: -
--

CREATE SEQUENCE notice_schema.notice_responses_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notice_workflow_history_number; Type: SEQUENCE; Schema: notice_schema; Owner: -
--

CREATE SEQUENCE notice_schema.notice_workflow_history_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notices_number; Type: SEQUENCE; Schema: notice_schema; Owner: -
--

CREATE SEQUENCE notice_schema.notices_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: notice_responses_number; Type: SEQUENCE OWNED BY; Schema: notice_schema; Owner: -
--

ALTER SEQUENCE notice_schema.notice_responses_number OWNED BY notice_schema.notice_responses.response_id;

--
-- Name: notice_workflow_history_number; Type: SEQUENCE OWNED BY; Schema: notice_schema; Owner: -
--

ALTER SEQUENCE notice_schema.notice_workflow_history_number OWNED BY notice_schema.notice_workflow_history.history_id;

--
-- Name: notices_number; Type: SEQUENCE OWNED BY; Schema: notice_schema; Owner: -
--

ALTER SEQUENCE notice_schema.notices_number OWNED BY notice_schema.notices.notice_id;

--
-- Name: notice_responses response_id; Type: DEFAULT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses ALTER COLUMN response_id SET DEFAULT core_schema.next_id('notice_schema.notice_responses_number'::regclass);

--
-- Name: notice_workflow_history history_id; Type: DEFAULT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_workflow_history ALTER COLUMN history_id SET DEFAULT core_schema.next_id('notice_schema.notice_workflow_history_number'::regclass);

--
-- Name: notices notice_id; Type: DEFAULT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices ALTER COLUMN notice_id SET DEFAULT core_schema.next_id('notice_schema.notices_number'::regclass);

--
-- Name: notice_responses notice_responses_pkey; Type: CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses
    ADD CONSTRAINT notice_responses_pkey PRIMARY KEY (response_id);

--
-- Name: notice_workflow_history notice_workflow_history_pkey; Type: CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_workflow_history
    ADD CONSTRAINT notice_workflow_history_pkey PRIMARY KEY (history_id);

--
-- Name: notices notices_pkey; Type: CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notices
    ADD CONSTRAINT notices_pkey PRIMARY KEY (notice_id);

--
-- Name: ix_notice_responses_document; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notice_responses_document ON notice_schema.notice_responses USING btree (document_id);

--
-- Name: ix_notice_responses_notice; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notice_responses_notice ON notice_schema.notice_responses USING btree (notice_id);

--
-- Name: ix_notice_workflow_history_notice; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notice_workflow_history_notice ON notice_schema.notice_workflow_history USING btree (notice_id);

--
-- Name: ix_notices_organization; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notices_organization ON notice_schema.notices USING btree (organization_id);

--
-- Name: ix_notices_status_due; Type: INDEX; Schema: notice_schema; Owner: -
--

CREATE INDEX ix_notices_status_due ON notice_schema.notices USING btree (tenant_id, status, response_due_date) WHERE (is_deleted = false);

--
-- Name: notice_responses notice_responses_notice_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_responses
    ADD CONSTRAINT notice_responses_notice_id_fkey FOREIGN KEY (notice_id) REFERENCES notice_schema.notices(notice_id);

--
-- Name: notice_workflow_history notice_workflow_history_notice_id_fkey; Type: FK CONSTRAINT; Schema: notice_schema; Owner: -
--

ALTER TABLE ONLY notice_schema.notice_workflow_history
    ADD CONSTRAINT notice_workflow_history_notice_id_fkey FOREIGN KEY (notice_id) REFERENCES notice_schema.notices(notice_id);

COMMIT;
