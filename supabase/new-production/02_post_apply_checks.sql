-- Read-only verification queries for supabase/new-production/01_schema_baseline.sql.
-- Run only after the baseline has been explicitly approved and applied to New Production.

SELECT count(*) AS app_table_count
FROM pg_tables
WHERE schemaname IN ('public','appora_private');

SELECT count(*) AS app_function_count
FROM pg_proc p
JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname IN ('public','appora_private');

SELECT count(*) AS rls_enabled_app_tables
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public','appora_private')
  AND c.relkind = 'r'
  AND c.relrowsecurity;

SELECT count(*) AS app_and_storage_policy_count
FROM pg_policies
WHERE schemaname IN ('public','appora_private','storage');

SELECT count(*) AS custom_app_trigger_count
FROM pg_trigger t
JOIN pg_class c ON c.oid = t.tgrelid
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE NOT t.tgisinternal
  AND n.nspname IN ('public','appora_private','auth');

SELECT id, name, public, file_size_limit, allowed_mime_types
FROM storage.buckets
WHERE id = 'customer-apps';

SELECT
  has_schema_privilege('anon','appora_private','USAGE') AS anon_private_schema_usage,
  has_schema_privilege('authenticated','appora_private','USAGE') AS authenticated_private_schema_usage,
  has_schema_privilege('service_role','appora_private','USAGE') AS service_role_private_schema_usage;

-- Expected application baseline counts: 19 tables, 49 functions, 19 RLS-enabled
-- tables, 26 policies, 5 custom app/auth triggers, and one private customer-apps bucket.
-- This script does not modify data or schema.
