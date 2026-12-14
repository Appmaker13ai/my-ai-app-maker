-- APPORA AI: per-generated-app cloud data with per-login isolation
-- Run this script in the same Supabase project used by APPORA AI.

-- Give every saved APPORA app a stable ID that is embedded in its generated HTML.
alter table public.user_apps
    add column if not exists appora_app_id uuid;

update public.user_apps
set appora_app_id = gen_random_uuid()
where appora_app_id is null;

alter table public.user_apps
    alter column appora_app_id set default gen_random_uuid(),
    alter column appora_app_id set not null;

create unique index if not exists user_apps_appora_app_id_uidx
    on public.user_apps (appora_app_id);

-- Each signed-in end-user gets their own records within each generated app.
create table if not exists public.appora_app_data (
    id uuid primary key default gen_random_uuid(),
    app_id uuid not null references public.user_apps(appora_app_id) on delete cascade,
    user_id uuid not null references auth.users(id) on delete cascade,
    record_key text not null,
    record_data jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    constraint appora_app_data_user_record_unique unique (app_id, user_id, record_key)
);

create index if not exists appora_app_data_user_app_idx
    on public.appora_app_data (user_id, app_id);

alter table public.appora_app_data enable row level security;

drop policy if exists "End users can read their own app data" on public.appora_app_data;
create policy "End users can read their own app data"
    on public.appora_app_data
    for select
    to authenticated
    using (auth.uid() = user_id);

drop policy if exists "End users can insert their own app data" on public.appora_app_data;
create policy "End users can insert their own app data"
    on public.appora_app_data
    for insert
    to authenticated
    with check (auth.uid() = user_id);

drop policy if exists "End users can update their own app data" on public.appora_app_data;
create policy "End users can update their own app data"
    on public.appora_app_data
    for update
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

drop policy if exists "End users can delete their own app data" on public.appora_app_data;
create policy "End users can delete their own app data"
    on public.appora_app_data
    for delete
    to authenticated
    using (auth.uid() = user_id);

grant select, insert, update, delete on public.appora_app_data to authenticated;

-- Important: there is intentionally no admin-wide read policy on appora_app_data.
-- APPORA admins do not automatically get access to end-users' private business records.
