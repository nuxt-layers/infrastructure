-- Read-only capability probe, run as operator in the actual application database.
\set ON_ERROR_STOP on
BEGIN READ ONLY;
DO $$
BEGIN
 IF current_setting('server_version_num')::int / 10000 <> 18 OR getdatabaseencoding() <> 'UTF8'
    OR NOT EXISTS (SELECT 1 FROM pg_collation WHERE collprovider='i' AND collversion IS NOT NULL)
    OR NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='vector' AND extversion='0.8.7')
    OR current_setting('pg_textsearch.library_version',true) IS DISTINCT FROM '1.6.1'
    OR NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='pg_textsearch' AND extversion='1.6.1')
    OR (SELECT count(*) FROM pg_extension WHERE extname IN ('pg_trgm','unaccent')) <> 2
    OR NOT ('pg_textsearch' = ANY(regexp_split_to_array(current_setting('shared_preload_libraries'), '\s*,\s*')))
 THEN RAISE EXCEPTION 'Search provider prerequisites missing'; END IF;
 IF NOT (to_tsvector('pg_catalog.english','searching') @@ plainto_tsquery('pg_catalog.english','search'))
    OR unaccent('café') <> 'cafe'
    OR similarity('search','serch') <= 0
    OR ('[1,0]'::vector <-> '[1,0]'::vector) <> 0
    OR NOT ('a' COLLATE pg_catalog."und-x-icu" < 'b' COLLATE pg_catalog."und-x-icu")
 THEN RAISE EXCEPTION 'Search capability probe failed'; END IF;
END $$;
SELECT current_setting('server_version') AS postgres_version, getdatabaseencoding() AS encoding;
SELECT extname, extversion FROM pg_extension WHERE extname IN ('pg_textsearch','vector','pg_trgm','unaccent') ORDER BY extname;
SELECT collname, collversion, pg_collation_actual_version(oid) AS actual_version
FROM pg_collation WHERE collname='und-x-icu' AND collprovider='i';
COMMIT;
