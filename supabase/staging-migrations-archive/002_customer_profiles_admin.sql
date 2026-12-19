-- APPORA AI: customer registration profiles and admin dashboard
-- Run this script in the Supabase SQL Editor for the same project used by APPORA AI.

create table if not exists public.customer_profiles (
    user_id uuid primary key references auth.users(id) on delete cascade,
    full_name text not null default '',
    email text not null default '',
    phone text,
    created_at timestamptz not null default now()
);

alter table public.customer_profiles enable row level security;

create or replace function public.is_appora_admin()
returns boolean
language sql
stable
security definer
set search_path = public, auth
as $$
    select coalesce((auth.jwt() ->> 'email') = 'mahenderdeshwalia@gmail.com', false);
$$;

create or replace function public.sync_customer_profile()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
    insert into public.customer_profiles (user_id, full_name, email, phone)
    values (
        new.id,
        coalesce(new.raw_user_meta_data ->> 'full_name', ''),
        coalesce(new.email, ''),
        nullif(new.raw_user_meta_data ->> 'phone', '')
    )
    on conflict (user_id) do update
    set
        email = excluded.email,
        full_name = case
            when excluded.full_name <> '' then excluded.full_name
            else public.customer_profiles.full_name
        end,
        phone = coalesce(excluded.phone, public.customer_profiles.phone);

    return new;
end;
$$;

drop trigger if exists on_auth_user_profile_sync on auth.users;
create trigger on_auth_user_profile_sync
after insert or update of email, raw_user_meta_data on auth.users
for each row execute function public.sync_customer_profile();

drop policy if exists "Customers can view own profile or admin can view all" on public.customer_profiles;
create policy "Customers can view own profile or admin can view all"
on public.customer_profiles
for select
to authenticated
using (auth.uid() = user_id or public.is_appora_admin());

drop policy if exists "Customers can update own profile" on public.customer_profiles;
create policy "Customers can update own profile"
on public.customer_profiles
for update
to authenticated
using (auth.uid() = user_id)
with check (auth.uid() = user_id);

-- Backfill profiles for accounts that already existed before this migration.
insert into public.customer_profiles (user_id, full_name, email, phone)
select
    id,
    coalesce(raw_user_meta_data ->> 'full_name', ''),
    coalesce(email, ''),
    nullif(raw_user_meta_data ->> 'phone', '')
from auth.users
on conflict (user_id) do update
set
    email = excluded.email,
    full_name = case
        when excluded.full_name <> '' then excluded.full_name
        else public.customer_profiles.full_name
    end,
    phone = coalesce(excluded.phone, public.customer_profiles.phone);

-- The admin may read app-owner IDs to calculate per-customer app totals.
drop policy if exists "APPORA admin can view all customer apps" on public.user_apps;
create policy "APPORA admin can view all customer apps"
on public.user_apps
for select
to authenticated
using (public.is_appora_admin());

grant select, update on public.customer_profiles to authenticated;
