-- =====================================================================
-- 05_document_schema.sql
-- All functions, tables, sequences, defaults, PK/UNIQUE/CHECK constraints, indexes, intra-schema FKs, and triggers for document_schema.
-- Generated schema-wise split of AuditLens_Create_All.sql (M001-M026)
-- =====================================================================
BEGIN;
SET LOCAL standard_conforming_strings = on;
SET LOCAL check_function_bodies = false;

--
-- Name: document_folders; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.document_folders (
    folder_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    parent_folder_id uuid,
    name character varying(255) NOT NULL,
    path text NOT NULL,
    created_by uuid,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone
);

--
-- Name: document_request_items; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.document_request_items (
    item_id uuid NOT NULL,
    request_id uuid NOT NULL,
    document_name character varying(255) NOT NULL,
    is_required boolean DEFAULT true NOT NULL,
    is_received boolean DEFAULT false NOT NULL,
    document_id uuid,
    received_at timestamp with time zone,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    description text
);

--
-- Name: document_requests; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.document_requests (
    request_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid NOT NULL,
    branch_id uuid,
    task_id uuid,
    requested_by uuid,
    title character varying(255) NOT NULL,
    description text,
    due_date date,
    status character varying(10) DEFAULT 'pending'::character varying NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    audit_engagement_id uuid,
    CONSTRAINT document_requests_status_check CHECK ((status IN ('pending', 'partial', 'complete')))
);

--
-- Name: document_versions; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.document_versions (
    version_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    document_id uuid NOT NULL,
    version_number integer NOT NULL,
    version_label character varying(50),
    file_name character varying(255) NOT NULL,
    file_path text NOT NULL,
    file_size_bytes bigint NOT NULL,
    change_summary text,
    uploaded_by uuid NOT NULL,
    uploaded_at timestamp with time zone NOT NULL,
    approval_status character varying(30) NOT NULL,
    approved_by uuid,
    approved_at timestamp with time zone,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL,
    storage_provider character varying(10),
    storage_region character varying(30),
    storage_bucket character varying(63),
    storage_version_id character varying(255),
    checksum_sha256 character(64),
    storage_uri text GENERATED ALWAYS AS (
CASE
    WHEN (storage_bucket IS NOT NULL) THEN ((('s3://'::text || (storage_bucket)::text) || '/'::text) || file_path)
    ELSE NULL::text
END) STORED,
    upload_status character varying(10) DEFAULT 'available'::character varying NOT NULL,
    purged_at timestamp with time zone,
    CONSTRAINT ck_docversions_bucket_when_provider CHECK (((storage_provider IS NULL) = (storage_bucket IS NULL))),
    CONSTRAINT ck_docversions_key_not_url CHECK (((storage_bucket IS NULL) OR ((file_path <> ''::text) AND (file_path !~ '^/'::text) AND (file_path !~ '://'::text) AND (file_path !~* 'x-amz-'::text)))),
    CONSTRAINT ck_docversions_storage_provider CHECK (((storage_provider IS NULL) OR ((storage_provider)::text = 's3'::text))),
    CONSTRAINT ck_docversions_upload_status CHECK ((upload_status IN ('pending', 'scanning', 'available', 'rejected', 'failed')))
);

--
-- Name: documents; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.documents (
    document_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    organization_id uuid,
    branch_id uuid,
    document_code character varying(50) NOT NULL,
    document_name character varying(255) NOT NULL,
    document_type character varying(100) NOT NULL,
    document_category character varying(100) NOT NULL,
    financial_year character varying(20),
    document_source character varying(50),
    file_name character varying(255) NOT NULL,
    original_file_name character varying(255) NOT NULL,
    file_path text NOT NULL,
    file_extension character varying(20) NOT NULL,
    mime_type character varying(100) NOT NULL,
    file_size_bytes bigint NOT NULL,
    uploaded_by uuid NOT NULL,
    uploaded_at timestamp with time zone NOT NULL,
    expiry_date date,
    retention_until date,
    document_status character varying(30) NOT NULL,
    ocr_status character varying(30),
    ocr_processed_at timestamp with time zone,
    ai_classification character varying(100),
    ai_confidence_score numeric(5,2),
    extracted_data jsonb,
    tags jsonb,
    remarks text,
    is_locked boolean NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    is_active boolean DEFAULT true NOT NULL,
    storage_provider character varying(10),
    storage_region character varying(30),
    storage_bucket character varying(63),
    storage_version_id character varying(255),
    checksum_sha256 character(64),
    storage_uri text GENERATED ALWAYS AS (
CASE
    WHEN (storage_bucket IS NOT NULL) THEN ((('s3://'::text || (storage_bucket)::text) || '/'::text) || file_path)
    ELSE NULL::text
END) STORED,
    owner_scope character varying(10) DEFAULT 'client'::character varying NOT NULL,
    owner_user_id uuid,
    module character varying(30) DEFAULT 'general'::character varying NOT NULL,
    upload_status character varying(10) DEFAULT 'available'::character varying NOT NULL,
    upload_error text,
    purged_at timestamp with time zone,
    CONSTRAINT ck_documents_bucket_when_provider CHECK (((storage_provider IS NULL) = (storage_bucket IS NULL))),
    CONSTRAINT ck_documents_key_not_url CHECK (((storage_bucket IS NULL) OR ((file_path <> ''::text) AND (file_path !~ '^/'::text) AND (file_path !~ '://'::text) AND (file_path !~* 'x-amz-'::text)))),
    CONSTRAINT ck_documents_module CHECK (((module)::text ~ '^[a-z][a-z0-9_]*$'::text)),
    CONSTRAINT ck_documents_owner CHECK (((((owner_scope)::text = 'client'::text) AND (organization_id IS NOT NULL) AND (owner_user_id IS NULL)) OR (((owner_scope)::text = 'staff'::text) AND (organization_id IS NULL) AND (owner_user_id IS NOT NULL)) OR (((owner_scope)::text = 'firm'::text) AND (organization_id IS NULL) AND (owner_user_id IS NULL)))),
    CONSTRAINT ck_documents_purged CHECK (((purged_at IS NULL) OR is_deleted OR (upload_status IN ('rejected', 'failed')))),
    CONSTRAINT ck_documents_size CHECK ((file_size_bytes >= 0)),
    CONSTRAINT ck_documents_storage_provider CHECK (((storage_provider IS NULL) OR ((storage_provider)::text = 's3'::text))),
    CONSTRAINT ck_documents_upload_status CHECK ((upload_status IN ('pending', 'scanning', 'available', 'rejected', 'failed')))
);

--
-- Name: file_processing_jobs; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.file_processing_jobs (
    job_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    document_id uuid NOT NULL,
    job_type character varying(50) NOT NULL,
    processing_engine character varying(100),
    job_status character varying(30) NOT NULL,
    queue_time timestamp with time zone,
    started_at timestamp with time zone,
    completed_at timestamp with time zone,
    processing_duration_seconds integer,
    records_extracted integer,
    confidence_score numeric(5,2),
    output_data jsonb,
    error_message text,
    retry_count integer NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_by uuid,
    updated_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    is_active boolean DEFAULT true NOT NULL
);

--
-- Name: parquet_files; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.parquet_files (
    parquet_file_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    dataset_type character varying(30) NOT NULL,
    conversation_id uuid,
    storage_provider character varying(10) DEFAULT 's3'::character varying NOT NULL,
    storage_region character varying(30),
    storage_bucket character varying(63) NOT NULL,
    storage_key text NOT NULL,
    storage_version_id character varying(255),
    storage_uri text GENERATED ALWAYS AS (((('s3://'::text || (storage_bucket)::text) || '/'::text) || storage_key)) STORED,
    file_name character varying(255) NOT NULL,
    file_size_bytes bigint,
    checksum_sha256 character(64),
    schema_version character varying(20),
    record_count integer,
    period_from timestamp with time zone,
    period_to timestamp with time zone,
    partition_info jsonb,
    storage_status character varying(15) DEFAULT 'available'::character varying NOT NULL,
    row_version integer DEFAULT 1 NOT NULL,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    updated_at timestamp with time zone DEFAULT now() NOT NULL,
    created_by uuid,
    is_deleted boolean DEFAULT false NOT NULL,
    deleted_at timestamp with time zone,
    financial_year character varying(7),
    organization_id uuid,
    owner_user_id uuid,
    CONSTRAINT ck_parquet_key_not_url CHECK (((storage_key <> ''::text) AND (storage_key !~ '^/'::text) AND (storage_key !~ '://'::text) AND (storage_key !~* 'x-amz-'::text))),
    CONSTRAINT ck_parquet_one_owner CHECK (((organization_id IS NULL) OR (owner_user_id IS NULL))),
    CONSTRAINT ck_parquet_period CHECK (((period_from IS NULL) OR (period_to IS NULL) OR (period_from <= period_to))),
    CONSTRAINT parquet_files_dataset_type_check CHECK ((dataset_type IN ('communication', 'document_metadata', 'other'))),
    CONSTRAINT parquet_files_storage_provider_check CHECK (((storage_provider)::text = 's3'::text)),
    CONSTRAINT parquet_files_storage_status_check CHECK ((storage_status IN ('pending', 'available', 'failed', 'archived')))
);

--
-- Name: parquet_record_refs; Type: TABLE; Schema: document_schema; Owner: -
--

CREATE TABLE document_schema.parquet_record_refs (
    ref_id uuid NOT NULL,
    tenant_id uuid NOT NULL,
    parquet_file_id uuid NOT NULL,
    message_id uuid,
    document_id uuid,
    row_number integer,
    created_at timestamp with time zone DEFAULT now() NOT NULL,
    CONSTRAINT ck_parquet_ref_target CHECK (((message_id IS NOT NULL) OR (document_id IS NOT NULL)))
);

--
-- Name: document_folders_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.document_folders_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: document_request_items_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.document_request_items_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: document_requests_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.document_requests_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: document_versions_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.document_versions_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: documents_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.documents_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: file_processing_jobs_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.file_processing_jobs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: parquet_files_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.parquet_files_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: parquet_record_refs_number; Type: SEQUENCE; Schema: document_schema; Owner: -
--

CREATE SEQUENCE document_schema.parquet_record_refs_number
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;

--
-- Name: document_folders_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.document_folders_number OWNED BY document_schema.document_folders.folder_id;

--
-- Name: document_request_items_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.document_request_items_number OWNED BY document_schema.document_request_items.item_id;

--
-- Name: document_requests_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.document_requests_number OWNED BY document_schema.document_requests.request_id;

--
-- Name: document_versions_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.document_versions_number OWNED BY document_schema.document_versions.version_id;

--
-- Name: documents_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.documents_number OWNED BY document_schema.documents.document_id;

--
-- Name: file_processing_jobs_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.file_processing_jobs_number OWNED BY document_schema.file_processing_jobs.job_id;

--
-- Name: parquet_files_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.parquet_files_number OWNED BY document_schema.parquet_files.parquet_file_id;

--
-- Name: parquet_record_refs_number; Type: SEQUENCE OWNED BY; Schema: document_schema; Owner: -
--

ALTER SEQUENCE document_schema.parquet_record_refs_number OWNED BY document_schema.parquet_record_refs.ref_id;

--
-- Name: document_folders folder_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders ALTER COLUMN folder_id SET DEFAULT core_schema.next_id('document_schema.document_folders_number'::regclass);

--
-- Name: document_request_items item_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_request_items ALTER COLUMN item_id SET DEFAULT core_schema.next_id('document_schema.document_request_items_number'::regclass);

--
-- Name: document_requests request_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests ALTER COLUMN request_id SET DEFAULT core_schema.next_id('document_schema.document_requests_number'::regclass);

--
-- Name: document_versions version_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions ALTER COLUMN version_id SET DEFAULT core_schema.next_id('document_schema.document_versions_number'::regclass);

--
-- Name: documents document_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents ALTER COLUMN document_id SET DEFAULT core_schema.next_id('document_schema.documents_number'::regclass);

--
-- Name: file_processing_jobs job_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs ALTER COLUMN job_id SET DEFAULT core_schema.next_id('document_schema.file_processing_jobs_number'::regclass);

--
-- Name: parquet_files parquet_file_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files ALTER COLUMN parquet_file_id SET DEFAULT core_schema.next_id('document_schema.parquet_files_number'::regclass);

--
-- Name: parquet_record_refs ref_id; Type: DEFAULT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs ALTER COLUMN ref_id SET DEFAULT core_schema.next_id('document_schema.parquet_record_refs_number'::regclass);

--
-- Name: COLUMN documents.file_path; Type: COMMENT; Schema: document_schema; Owner: -
--

COMMENT ON COLUMN document_schema.documents.file_path IS 'S3 object key when storage_bucket is set. Never a URL.';

--
-- Name: COLUMN documents.upload_status; Type: COMMENT; Schema: document_schema; Owner: -
--

COMMENT ON COLUMN document_schema.documents.upload_status IS 'pending -> scanning -> available; or rejected / failed. Only available files may be downloaded.';

--
-- Name: COLUMN documents.purged_at; Type: COMMENT; Schema: document_schema; Owner: -
--

COMMENT ON COLUMN document_schema.documents.purged_at IS 'When the S3 object was physically removed; the row is kept for history.';

--
-- Name: COLUMN parquet_files.financial_year; Type: COMMENT; Schema: document_schema; Owner: -
--

COMMENT ON COLUMN document_schema.parquet_files.financial_year IS 'Year of the chat messages in this file';

--
-- Name: document_folders document_folders_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_pkey PRIMARY KEY (folder_id);

--
-- Name: document_request_items document_request_items_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_request_items
    ADD CONSTRAINT document_request_items_pkey PRIMARY KEY (item_id);

--
-- Name: document_requests document_requests_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_requests
    ADD CONSTRAINT document_requests_pkey PRIMARY KEY (request_id);

--
-- Name: document_versions document_versions_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_pkey PRIMARY KEY (version_id);

--
-- Name: documents documents_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT documents_pkey PRIMARY KEY (document_id);

--
-- Name: file_processing_jobs file_processing_jobs_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_pkey PRIMARY KEY (job_id);

--
-- Name: parquet_files parquet_files_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT parquet_files_pkey PRIMARY KEY (parquet_file_id);

--
-- Name: parquet_record_refs parquet_record_refs_pkey; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT parquet_record_refs_pkey PRIMARY KEY (ref_id);

--
-- Name: documents uq_documents_document_code; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT uq_documents_document_code UNIQUE (document_code);

--
-- Name: documents uq_documents_id_tenant; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.documents
    ADD CONSTRAINT uq_documents_id_tenant UNIQUE (document_id, tenant_id);

--
-- Name: parquet_files uq_parquet_files_id_tenant; Type: CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_files
    ADD CONSTRAINT uq_parquet_files_id_tenant UNIQUE (parquet_file_id, tenant_id);

--
-- Name: ix_doc_request_items_req; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_doc_request_items_req ON document_schema.document_request_items USING btree (request_id);

--
-- Name: ix_document_folders_organization; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_folders_organization ON document_schema.document_folders USING btree (organization_id);

--
-- Name: ix_document_folders_parent_folder; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_folders_parent_folder ON document_schema.document_folders USING btree (parent_folder_id);

--
-- Name: ix_document_request_items_document; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_request_items_document ON document_schema.document_request_items USING btree (document_id);

--
-- Name: ix_document_requests_engagement; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_requests_engagement ON document_schema.document_requests USING btree (audit_engagement_id) WHERE (audit_engagement_id IS NOT NULL);

--
-- Name: ix_document_requests_organization; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_requests_organization ON document_schema.document_requests USING btree (organization_id);

--
-- Name: ix_document_requests_task; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_document_requests_task ON document_schema.document_requests USING btree (task_id);

--
-- Name: ix_documents_checksum; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_documents_checksum ON document_schema.documents USING btree (tenant_id, checksum_sha256) WHERE ((checksum_sha256 IS NOT NULL) AND (is_deleted = false));

--
-- Name: ix_documents_filters; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_documents_filters ON document_schema.documents USING btree (tenant_id, organization_id, document_category, financial_year) WHERE (is_deleted = false);

--
-- Name: ix_documents_owner_user; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_documents_owner_user ON document_schema.documents USING btree (tenant_id, owner_user_id) WHERE ((owner_user_id IS NOT NULL) AND (is_deleted = false));

--
-- Name: ix_documents_unfinished; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_documents_unfinished ON document_schema.documents USING btree (created_at) WHERE (upload_status IN ('pending', 'scanning'));

--
-- Name: ix_file_processing_jobs_document; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_file_processing_jobs_document ON document_schema.file_processing_jobs USING btree (document_id);

--
-- Name: ix_parquet_files_conv; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_parquet_files_conv ON document_schema.parquet_files USING btree (tenant_id, conversation_id, dataset_type) WHERE (is_deleted = false);

--
-- Name: ix_parquet_refs_document; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_parquet_refs_document ON document_schema.parquet_record_refs USING btree (document_id) WHERE (document_id IS NOT NULL);

--
-- Name: ix_parquet_refs_file; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_parquet_refs_file ON document_schema.parquet_record_refs USING btree (parquet_file_id);

--
-- Name: ix_parquet_refs_message; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE INDEX ix_parquet_refs_message ON document_schema.parquet_record_refs USING btree (message_id) WHERE (message_id IS NOT NULL);

--
-- Name: uq_doc_versions; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_doc_versions ON document_schema.document_versions USING btree (document_id, version_number);

--
-- Name: uq_documents_bucket_key; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_documents_bucket_key ON document_schema.documents USING btree (storage_bucket, file_path) WHERE (storage_bucket IS NOT NULL);

--
-- Name: uq_documents_tenant_code; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_documents_tenant_code ON document_schema.documents USING btree (tenant_id, document_code) WHERE (is_deleted = false);

--
-- Name: uq_docversions_bucket_key; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_docversions_bucket_key ON document_schema.document_versions USING btree (storage_bucket, file_path) WHERE (storage_bucket IS NOT NULL);

--
-- Name: uq_parquet_files_bucket_key; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_parquet_files_bucket_key ON document_schema.parquet_files USING btree (storage_bucket, storage_key) WHERE (is_deleted = false);

--
-- Name: uq_parquet_ref; Type: INDEX; Schema: document_schema; Owner: -
--

CREATE UNIQUE INDEX uq_parquet_ref ON document_schema.parquet_record_refs USING btree (parquet_file_id, COALESCE(message_id, '00000000-0000-0000-0000-000000000000'::uuid), COALESCE(document_id, '00000000-0000-0000-0000-000000000000'::uuid));

--
-- Name: document_folders document_folders_parent_folder_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_folders
    ADD CONSTRAINT document_folders_parent_folder_id_fkey FOREIGN KEY (parent_folder_id) REFERENCES document_schema.document_folders(folder_id);

--
-- Name: document_request_items document_request_items_document_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_request_items
    ADD CONSTRAINT document_request_items_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: document_request_items document_request_items_request_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_request_items
    ADD CONSTRAINT document_request_items_request_id_fkey FOREIGN KEY (request_id) REFERENCES document_schema.document_requests(request_id);

--
-- Name: document_versions document_versions_document_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.document_versions
    ADD CONSTRAINT document_versions_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: file_processing_jobs file_processing_jobs_document_id_fkey; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.file_processing_jobs
    ADD CONSTRAINT file_processing_jobs_document_id_fkey FOREIGN KEY (document_id) REFERENCES document_schema.documents(document_id);

--
-- Name: parquet_record_refs fk_parquet_ref_doc_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT fk_parquet_ref_doc_tenant FOREIGN KEY (document_id, tenant_id) REFERENCES document_schema.documents(document_id, tenant_id);

--
-- Name: parquet_record_refs fk_parquet_ref_file_tenant; Type: FK CONSTRAINT; Schema: document_schema; Owner: -
--

ALTER TABLE ONLY document_schema.parquet_record_refs
    ADD CONSTRAINT fk_parquet_ref_file_tenant FOREIGN KEY (parquet_file_id, tenant_id) REFERENCES document_schema.parquet_files(parquet_file_id, tenant_id);

COMMIT;
