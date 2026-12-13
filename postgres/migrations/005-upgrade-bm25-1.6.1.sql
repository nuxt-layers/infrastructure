-- Application database only; explicitly approved maintenance window, restored backup.
\set ON_ERROR_STOP on
BEGIN;
DO $$
BEGIN
 IF current_setting('server_version_num')::int / 10000 <> 18
    OR NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='pg_textsearch' AND extversion IN ('1.5.1','1.6.0','1.6.1'))
    OR NOT EXISTS (SELECT 1 FROM pg_available_extension_versions WHERE name='pg_textsearch' AND version='1.6.1')
 THEN RAISE EXCEPTION 'Unsupported BM25 baseline or missing candidate'; END IF;
 IF EXISTS (SELECT 1 FROM pg_extension WHERE extname='pg_textsearch' AND extversion <> '1.6.1')
 THEN ALTER EXTENSION pg_textsearch UPDATE TO '1.6.1'; END IF;
END $$;
COMMIT;
-- Conservatively rebuild all physical BM25 indexes because earlier releases
-- could leave incorrect index results. Partition children are physical indexes.
SELECT format('REINDEX INDEX %I.%I;', n.nspname, c.relname)
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
JOIN pg_am a ON a.oid=c.relam
WHERE a.amname='bm25' AND c.relkind='i'
ORDER BY n.nspname,c.relname
\gexec
