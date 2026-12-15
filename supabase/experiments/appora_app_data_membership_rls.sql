-- EXPERIMENT / REVIEW TEMPLATE ONLY — NOT A MIGRATION.
-- Do not run this file in the production Supabase project.
--
-- Preconditions that are NOT implemented here:
--   1. public.appora_app_memberships exists.
--   2. Membership rows are created only by a trusted server-side flow.
--   3. provider_subject -> internal user UUID mapping is verified server-side.
--   4. authenticated clients have no INSERT/UPDATE/DELETE grants on memberships.
--
-- This template demonstrates the RLS predicate needed in addition to auth.uid().
-- It does NOT solve duplicate email identities in a single Supabase Auth project.

-- Expected trusted membership shape:
--   app_id uuid not null
--   user_id uuid not null
--   unique (app_id, user_id)

-- Replace the current user-only policies only AFTER the prerequisites above
-- are implemented and tested in a disposable project.

drop policy if exists "End users can read their own app data" on public.appora_app_data;
create policy "App members can read their own app data"
    on public.appora_app_data
    for select
    to authenticated
    using (
        auth.uid() = user_id
        and exists (
            select 1
            from public.appora_app_memberships m
            where m.app_id = appora_app_data.app_id
              and m.user_id = auth.uid()
        )
    );

drop policy if exists "End users can insert their own app data" on public.appora_app_data;
create policy "App members can insert their own app data"
    on public.appora_app_data
    for insert
    to authenticated
    with check (
        auth.uid() = user_id
        and exists (
            select 1
            from public.appora_app_memberships m
            where m.app_id = appora_app_data.app_id
              and m.user_id = auth.uid()
        )
    );

drop policy if exists "End users can update their own app data" on public.appora_app_data;
create policy "App members can update their own app data"
    on public.appora_app_data
    for update
    to authenticated
    using (
        auth.uid() = user_id
        and exists (
            select 1
            from public.appora_app_memberships m
            where m.app_id = appora_app_data.app_id
              and m.user_id = auth.uid()
        )
    )
    with check (
        auth.uid() = user_id
        and exists (
            select 1
            from public.appora_app_memberships m
            where m.app_id = appora_app_data.app_id
              and m.user_id = auth.uid()
        )
    );

drop policy if exists "End users can delete their own app data" on public.appora_app_data;
create policy "App members can delete their own app data"
    on public.appora_app_data
    for delete
    to authenticated
    using (
        auth.uid() = user_id
        and exists (
            select 1
            from public.appora_app_memberships m
            where m.app_id = appora_app_data.app_id
              and m.user_id = auth.uid()
        )
    );

-- Before considering rollout, verify:
-- - membership table has RLS enabled and no client write policy;
-- - authenticated users cannot enumerate membership rows;
-- - trusted server can create only validated memberships;
-- - App A tokens cannot access App B data for every CRUD operation;
-- - builder accounts and existing data remain compatible.
