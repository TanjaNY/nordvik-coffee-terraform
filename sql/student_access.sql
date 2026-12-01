-- =====================================================================
-- Student access for the Nordvik Coffee database (demo data only!)
-- Run ONCE as nordvik_admin (e.g. from CloudShell VPC environment):
--   psql "host=<rds-endpoint> dbname=nordvik_coffee user=nordvik_admin sslmode=require" -f sql/student_access.sql
--
-- Model:
--   * group role "students": read-only on the shared demo tables (public schema)
--   * every student gets their own login + own schema with full rights
--     -> practice CREATE/INSERT/UPDATE/DELETE without breaking the website
--   * limits: 3 connections per student, 30 s statement timeout
--
-- Manage students afterwards:
--   SELECT admin_create_student('anna', 'Strong-Password-123!');
--   SELECT admin_reset_student_password('anna', 'New-Password-456!');
--   SELECT admin_drop_student('anna');        -- removes login AND schema
--   SELECT * FROM admin_list_students();
-- =====================================================================

-- Group role (no login)
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'students') THEN
        CREATE ROLE students NOLOGIN;
    END IF;
END
$$;

GRANT CONNECT ON DATABASE nordvik_coffee TO students;
GRANT USAGE ON SCHEMA public TO students;
GRANT SELECT ON ALL TABLES IN SCHEMA public TO students;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO students;

-- Nobody but the owner may create objects in public (default since PG15, made explicit)
REVOKE CREATE ON SCHEMA public FROM PUBLIC;

-- Admin helper functions (SECURITY DEFINER, callable only by nordvik_admin)
CREATE OR REPLACE FUNCTION admin_create_student(p_username text, p_password text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_role   text := 'student_' || lower(p_username);
    v_schema text := v_role;
BEGIN
    IF p_username !~ '^[a-z][a-z0-9_]{1,30}$' THEN
        RAISE EXCEPTION 'Username must be lowercase letters/digits/underscore, start with a letter';
    END IF;
    IF length(p_password) < 12 THEN
        RAISE EXCEPTION 'Password must have at least 12 characters';
    END IF;

    EXECUTE format('CREATE ROLE %I LOGIN PASSWORD %L IN ROLE students CONNECTION LIMIT 3', v_role, p_password);
    -- PostgreSQL 16 on RDS: the admin is not a superuser and must be a member of the
    -- new role to create/drop its schema (CREATE SCHEMA ... AUTHORIZATION, DROP OWNED BY)
    EXECUTE format('GRANT %I TO %I WITH INHERIT TRUE, SET TRUE', v_role, current_user);
    EXECUTE format('ALTER ROLE %I SET statement_timeout = %L', v_role, '30s');
    EXECUTE format('ALTER ROLE %I SET idle_in_transaction_session_timeout = %L', v_role, '5min');
    EXECUTE format('CREATE SCHEMA %I AUTHORIZATION %I', v_schema, v_role);
    EXECUTE format('ALTER ROLE %I SET search_path = %I, public', v_role, v_schema);

    RETURN format('Created login %s with schema %s', v_role, v_schema);
END
$$;

CREATE OR REPLACE FUNCTION admin_reset_student_password(p_username text, p_password text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_role text := 'student_' || lower(p_username);
BEGIN
    IF length(p_password) < 12 THEN
        RAISE EXCEPTION 'Password must have at least 12 characters';
    END IF;
    EXECUTE format('ALTER ROLE %I PASSWORD %L', v_role, p_password);
    RETURN format('Password reset for %s', v_role);
END
$$;

CREATE OR REPLACE FUNCTION admin_drop_student(p_username text)
RETURNS text
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
    v_role text := 'student_' || lower(p_username);
BEGIN
    EXECUTE format('DROP SCHEMA IF EXISTS %I CASCADE', v_role);
    EXECUTE format('DROP OWNED BY %I', v_role);
    EXECUTE format('DROP ROLE IF EXISTS %I', v_role);
    RETURN format('Dropped %s and its schema', v_role);
END
$$;

CREATE OR REPLACE FUNCTION admin_list_students()
RETURNS TABLE (login text, schema_exists boolean, connection_limit int)
LANGUAGE sql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
    SELECT r.rolname::text,
           EXISTS (SELECT 1 FROM pg_namespace n WHERE n.nspname = r.rolname),
           r.rolconnlimit
    FROM pg_roles r
    JOIN pg_auth_members m ON m.member = r.oid
    JOIN pg_roles g ON g.oid = m.roleid AND g.rolname = 'students'
    WHERE r.rolname LIKE 'student\_%'
    ORDER BY r.rolname;
$$;

REVOKE ALL ON FUNCTION admin_create_student(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_reset_student_password(text, text) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_drop_student(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION admin_list_students() FROM PUBLIC;
