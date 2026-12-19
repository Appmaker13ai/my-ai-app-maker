-- Keep internal APPORA database routines callable only through the intended service-role boundary.
-- The appora_private schema is not exposed to anon/authenticated; this also removes inherited PUBLIC EXECUTE.
REVOKE EXECUTE ON ALL FUNCTIONS IN SCHEMA appora_private FROM PUBLIC, anon, authenticated;
ALTER DEFAULT PRIVILEGES IN SCHEMA appora_private REVOKE EXECUTE ON FUNCTIONS FROM PUBLIC;
