-- Operator-only opt-in settings for a dedicated search runtime role.
-- All values required (positive integer units); no roles or grants created.
-- psql -v search_role=... -v statement_ms=... -v lock_ms=... -v idle_ms=...
--      -v work_mem_kb=... -v temp_file_kb=... -v connections=...
\set ON_ERROR_STOP on
BEGIN;
SELECT set_config('infra.search_role', :'search_role', true),
       set_config('infra.statement_ms', :'statement_ms', true),
       set_config('infra.lock_ms', :'lock_ms', true),
       set_config('infra.idle_ms', :'idle_ms', true),
       set_config('infra.work_mem_kb', :'work_mem_kb', true),
       set_config('infra.temp_file_kb', :'temp_file_kb', true),
       set_config('infra.connections', :'connections', true);
DO $$
DECLARE
 r text := current_setting('infra.search_role');
 statement_ms int := current_setting('infra.statement_ms')::int;
 lock_ms int := current_setting('infra.lock_ms')::int;
 idle_ms int := current_setting('infra.idle_ms')::int;
 work_mem_kb int := current_setting('infra.work_mem_kb')::int;
 temp_file_kb int := current_setting('infra.temp_file_kb')::int;
 connections int := current_setting('infra.connections')::int;
BEGIN
 IF r !~ '^nl_[a-z][a-z0-9_]{0,44}$'
    OR NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname=r AND rolcanlogin AND NOT rolsuper
       AND NOT rolcreatedb AND NOT rolcreaterole AND NOT rolreplication AND NOT rolbypassrls AND NOT rolinherit)
    OR EXISTS (SELECT 1 FROM pg_auth_members WHERE member = (SELECT oid FROM pg_roles WHERE rolname=r))
    OR EXISTS (SELECT 1 FROM pg_namespace WHERE nspowner = (SELECT oid FROM pg_roles WHERE rolname=r))
    OR EXISTS (SELECT 1 FROM pg_class WHERE relowner = (SELECT oid FROM pg_roles WHERE rolname=r))
 THEN RAISE EXCEPTION 'Dedicated restricted non-owner search login required'; END IF;
 IF current_database() IN ('postgres','template0','template1','temporal','temporal_visibility','coolify')
    OR NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='vector' AND extversion='0.8.7')
    OR NOT EXISTS (SELECT 1 FROM pg_extension WHERE extname='pg_textsearch' AND extversion='1.5.1')
 THEN RAISE EXCEPTION 'Reviewed application search database required'; END IF;
 IF statement_ms <= 0 OR lock_ms <= 0 OR lock_ms > statement_ms OR idle_ms <= 0
    OR work_mem_kb < 64 OR temp_file_kb <= 0 OR connections <= 0
 THEN RAISE EXCEPTION 'Invalid finite search budget'; END IF;
 EXECUTE format('ALTER ROLE %I CONNECTION LIMIT %s',r,connections);
 EXECUTE format('ALTER ROLE %I IN DATABASE %I SET statement_timeout TO %L',r,current_database(),statement_ms || 'ms');
 EXECUTE format('ALTER ROLE %I IN DATABASE %I SET lock_timeout TO %L',r,current_database(),lock_ms || 'ms');
 EXECUTE format('ALTER ROLE %I IN DATABASE %I SET idle_in_transaction_session_timeout TO %L',r,current_database(),idle_ms || 'ms');
 EXECUTE format('ALTER ROLE %I IN DATABASE %I SET work_mem TO %L',r,current_database(),work_mem_kb || 'kB');
 EXECUTE format('ALTER ROLE %I IN DATABASE %I SET temp_file_limit TO %L',r,current_database(),temp_file_kb || 'kB');
END $$;
COMMIT;
-- New sessions take role/database defaults; recycle only the dedicated pool.
