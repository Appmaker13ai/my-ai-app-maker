-- APPORA AI: public product roadmap with admin-managed publishing
-- Apply this migration in the Supabase SQL Editor for the APPORA project.

create table if not exists public.product_roadmap (
    id uuid primary key default gen_random_uuid(),
    title text not null,
    description text not null,
    category text not null default 'General',
    status text not null default 'Planned'
        check (status in ('Live', 'In Development', 'Planned', 'Future')),
    release_notes text not null default '',
    sort_order integer not null default 100,
    is_published boolean not null default false,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
);

create index if not exists product_roadmap_public_order_idx
    on public.product_roadmap (is_published, sort_order, updated_at desc);

alter table public.product_roadmap enable row level security;

drop policy if exists "Public can view published roadmap items" on public.product_roadmap;
create policy "Public can view published roadmap items"
    on public.product_roadmap
    for select
    to anon, authenticated
    using (is_published = true or public.is_appora_admin());

drop policy if exists "APPORA admins can insert roadmap items" on public.product_roadmap;
create policy "APPORA admins can insert roadmap items"
    on public.product_roadmap
    for insert
    to authenticated
    with check (public.is_appora_admin());

drop policy if exists "APPORA admins can update roadmap items" on public.product_roadmap;
create policy "APPORA admins can update roadmap items"
    on public.product_roadmap
    for update
    to authenticated
    using (public.is_appora_admin())
    with check (public.is_appora_admin());

drop policy if exists "APPORA admins can delete roadmap items" on public.product_roadmap;
create policy "APPORA admins can delete roadmap items"
    on public.product_roadmap
    for delete
    to authenticated
    using (public.is_appora_admin());

grant select on public.product_roadmap to anon, authenticated;
grant insert, update, delete on public.product_roadmap to authenticated;
