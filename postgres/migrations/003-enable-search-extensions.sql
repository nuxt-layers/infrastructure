-- Existing application databases only; operator applies after image reconciliation.
\set ON_ERROR_STOP on
BEGIN;
DO $$
BEGIN
 IF current_setting('server_version_num')::integer / 10000 <> 18
    OR getdatabaseencoding() <> 'UTF8'
    OR NOT EXISTS (SELECT 1 FROM pg_collation WHERE collprovider = 'i' AND collversion IS NOT NULL)
 THEN RAISE EXCEPTION 'PostgreSQL 18 UTF-8 with ICU required'; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_available_extension_versions WHERE name = 'vector' AND version = '0.8.7')
    OR NOT EXISTS (SELECT 1 FROM pg_available_extension_versions WHERE name = 'pg_textsearch' AND version = '1.6.1')
 THEN RAISE EXCEPTION 'Required reviewed search image not available'; END IF;
END $$;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;
CREATE EXTENSION IF NOT EXISTS pg_textsearch VERSION '1.6.1';
CREATE EXTENSION IF NOT EXISTS vector VERSION '0.8.7';
-- An existing version is not silently upgraded.
DO $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'vector' AND extversion = '0.8.7')
    OR NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname = 'pg_textsearch' AND extversion = '1.6.1')
 THEN RAISE EXCEPTION 'Existing extension version differs; perform the approved explicit upgrade first'; END IF;
END $$;
COMMIT;
