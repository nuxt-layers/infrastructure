-- Only after backup, restore rehearsal, reviewed image and explicit operator approval.
-- Never apply to the Temporal, control-plane or unrelated database.
\set ON_ERROR_STOP on
BEGIN;
DO $$
BEGIN
 IF current_setting('server_version_num')::integer / 10000 <> 18
    OR NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'vector' AND extversion IN ('0.8.2','0.8.7'))
    OR NOT EXISTS (SELECT 1 FROM pg_available_extension_versions WHERE name = 'vector' AND version = '0.8.7')
 THEN RAISE EXCEPTION 'Unsupported vector upgrade baseline or missing candidate'; END IF;
 IF EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'vector' AND extversion = '0.8.2')
 THEN ALTER EXTENSION vector UPDATE TO '0.8.7'; END IF;
END $$;
COMMIT;
