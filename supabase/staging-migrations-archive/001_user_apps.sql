-- APPORA AI: persistent My Apps
-- Run this script in Supabase SQL Editor for the project used by APPORA AI.

create table if not exists public.user_apps (
    id uuid primary key default gen_random_uuid(),
    user_id uuid not null references auth.users(id) on delete cascade,
    app_name text not null,
    app_idea text not null default '',
    html_content text not null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists user_apps_user_updated_idx
    on public.user_apps (user_id, updated_at desc);

alter table public.user_apps enable row level security;

drop policy if exists "Users can view their own apps" on public.user_apps;
create policy "Users can view their own apps"
    on public.user_apps for select
    to authenticated
    using (auth.uid() = user_id);

drop policy if exists "Users can create their own apps" on public.user_apps;
create policy "Users can create their own apps"
    on public.user_apps for insert
    to authenticated
    with check (auth.uid() = user_id);

drop policy if exists "Users can update their own apps" on public.user_apps;
create policy "Users can update their own apps"
    on public.user_apps for update
    to authenticated
    using (auth.uid() = user_id)
    with check (auth.uid() = user_id);

drop policy if exists "Users can delete their own apps" on public.user_apps;
create policy "Users can delete their own apps"
    on public.user_apps for delete
    to authenticated
    using (auth.uid() = user_id);

grant select, insert, update, delete on public.user_apps to authenticated;
