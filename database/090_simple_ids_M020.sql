-- =====================================================================
-- M020  Simple ids: every table counts 1, 2, 3 ... (the columns stay of type uuid)
--       1 is stored as 00000000-0000-0000-0000-000000000001
-- Run after 080. One transaction: existing rows are renumbered (oldest first) together with everything that points to them.
-- Stop the application first, and take a backup. Everyone has to log in again afterwards.
-- =====================================================================
BEGIN;

CREATE FUNCTION core_schema.next_id(counter regclass) RETURNS uuid LANGUAGE sql VOLATILE AS
$$ SELECT ('00000000-0000-0000-0000-' || lpad(nextval(counter)::text, 12, '0'))::uuid $$;
COMMENT ON FUNCTION core_schema.next_id(regclass) IS 'Next simple id of a table: 1, 2, 3 ... written as a uuid';

DO $number$
DECLARE t record; f record; cols text; seq text; n bigint; has_data boolean := EXISTS (SELECT 1 FROM core_schema.roles UNION ALL SELECT 1 FROM core_schema.tenants);
BEGIN
  CREATE TEMP TABLE our_tables ON COMMIT DROP AS
    SELECT r.oid, n.nspname::text AS s, r.relname::text AS tn,
           (SELECT a.attname::text FROM pg_constraint p JOIN pg_attribute a ON a.attrelid = r.oid AND a.attnum = p.conkey[1]
             WHERE p.conrelid = r.oid AND p.contype = 'p' AND cardinality(p.conkey) = 1) AS id,
           EXISTS (SELECT 1 FROM pg_attribute a WHERE a.attrelid = r.oid AND a.attname = 'created_at' AND NOT a.attisdropped) AS dated
      FROM pg_class r JOIN pg_namespace n ON n.oid = r.relnamespace
     WHERE r.relkind = 'r' AND n.nspname IN ('core_schema','compliance_schema','audit_schema','document_schema','workflow_schema',
           'security_schema','billing_schema','notice_schema','communication_schema','system_schema');

  IF has_data THEN
    -- old id -> new number, per table, oldest row first
    CREATE TEMP TABLE id_map (old uuid PRIMARY KEY, new uuid NOT NULL) ON COMMIT DROP;
    FOR t IN SELECT * FROM our_tables WHERE id IS NOT NULL LOOP
      EXECUTE format($q$INSERT INTO id_map SELECT %1$I, ('00000000-0000-0000-0000-' || lpad(row_number() OVER (ORDER BY %2$s ctid)::text, 12, '0'))::uuid FROM %3$I.%4$I$q$,
                     t.id, CASE WHEN t.dated THEN 'created_at,' ELSE '' END, t.s, t.tn);
    END LOOP;
    ANALYZE id_map;
    -- the links are taken off while ids change and put back below; putting them back makes PostgreSQL check every row again
    CREATE TEMP TABLE links ON COMMIT DROP AS
      SELECT o.s, o.tn, c.conname::text AS name, pg_get_constraintdef(c.oid) AS def FROM pg_constraint c JOIN our_tables o ON o.oid = c.conrelid WHERE c.contype = 'f';
    FOR f IN SELECT * FROM links LOOP EXECUTE format('ALTER TABLE %I.%I DROP CONSTRAINT %I', f.s, f.tn, f.name); END LOOP;
    FOR t IN SELECT * FROM our_tables LOOP
      SELECT string_agg(format('%1$I = COALESCE((SELECT new FROM id_map WHERE old = x.%1$I), x.%1$I)', attname), ', ') INTO cols
        FROM pg_attribute WHERE attrelid = t.oid AND atttypid = 'uuid'::regtype AND attnum > 0 AND NOT attisdropped;
      IF cols IS NOT NULL THEN EXECUTE format('UPDATE %I.%I x SET %s', t.s, t.tn, cols); END IF;
    END LOOP;
    -- sample records without a stored file carry the document id in their path; real S3 paths are never touched
    UPDATE document_schema.documents SET file_path = regexp_replace(file_path, '^sample/[^/]+', 'sample/' || document_id) WHERE storage_bucket IS NULL;
    UPDATE document_schema.document_versions SET file_path = regexp_replace(file_path, '^sample/[^/]+', 'sample/' || document_id) WHERE storage_bucket IS NULL;
    FOR f IN SELECT * FROM links LOOP EXECUTE format('ALTER TABLE %I.%I ADD CONSTRAINT %I %s', f.s, f.tn, f.name, f.def); END LOOP;
  END IF;

  -- new rows continue the count of their own table
  FOR t IN SELECT * FROM our_tables WHERE id IS NOT NULL ORDER BY s, tn LOOP
    seq := format('%I.%I', t.s, t.tn || '_number');
    IF to_regclass(seq) IS NULL THEN EXECUTE format('CREATE SEQUENCE %s OWNED BY %I.%I.%I', seq, t.s, t.tn, t.id); END IF;
    EXECUTE format('SELECT count(*) FROM %I.%I', t.s, t.tn) INTO n;
    PERFORM setval(seq::regclass, GREATEST(n, 1), n > 0);
    EXECUTE format('ALTER TABLE %I.%I ALTER COLUMN %I SET DEFAULT core_schema.next_id(%L::regclass)', t.s, t.tn, t.id, seq);
  END LOOP;
END
$number$;

COMMIT;
