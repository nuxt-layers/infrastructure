-- Explicit application database maintenance migration.
\set ON_ERROR_STOP on
BEGIN;
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='pgmq' AND extversion IN ('1.13.0','1.13.1','1.13.2'))
    OR NOT EXISTS (SELECT 1 FROM pg_available_extension_versions WHERE name='pgmq' AND version='1.13.2')
 THEN RAISE EXCEPTION 'Unsupported PGMQ baseline or missing target'; END IF;
 IF EXISTS (SELECT 1 FROM pg_extension WHERE extname='pgmq' AND extversion <> '1.13.2')
 THEN ALTER EXTENSION pgmq UPDATE TO '1.13.2'; END IF;
END $$;
COMMIT;
