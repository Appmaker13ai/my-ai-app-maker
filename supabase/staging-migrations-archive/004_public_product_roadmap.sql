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

-- Seed only capabilities already present in the current APPORA codebase.
-- The admin can edit statuses and publish/unpublish these entries after verification.
insert into public.product_roadmap
    (title, description, category, status, release_notes, sort_order, is_published)
select seed.title, seed.description, seed.category, seed.status, seed.release_notes,
       seed.sort_order, true
from (values
    ('Prompt-based HTML App Generation',
     'Create mobile-friendly HTML apps by describing your idea in a text prompt.',
     'App Generation', 'Live',
     'Available in the current APPORA AI app generator.', 10),
    ('APPORA Android APK',
     'Download and use the APPORA AI Android application.',
     'Android App', 'Live',
     'The APPORA Android APK has been built and is available for download.', 20),
    ('My Apps: Save, Open and Download',
     'Keep generated apps in your account, reopen them, edit them and download their HTML files.',
     'Workspace', 'Live',
     'Available in the current customer dashboard.', 30),
    ('Generated App Login and Cloud Data',
     'Provide generated apps with account sign-in and per-user cloud data storage.',
     'Backend', 'In Development',
     'The integration and database migration are present in the codebase; deployment and end-to-end verification are still required.', 40),
    ('Automatic Backend and Database Setup',
     'Generate app-specific backend structures and database schemas from the customer prompt.',
     'Full-Stack Builder', 'Planned',
     'Planned capability; not currently offered as automatic per-app provisioning.', 50),
    ('One-Click App Publishing and Hosting',
     'Publish generated apps to a public URL and manage updates from the customer dashboard.',
     'Publishing', 'Planned',
     'Planned capability; generated HTML download is available today.', 60),
    ('Payment Gateway Integrations',
     'Connect payment providers so customers can accept payments inside the apps they build.',
     'Integrations', 'Planned',
     'Planned capability; payment processing is not represented as live.', 70),
    ('Offline-First Apps with Automatic Sync',
     'Build apps that continue working offline and securely sync data when connectivity returns.',
     'App Architecture', 'Future',
     'Future capability; offline-first generation and sync are not yet verified.', 80)
) as seed(title, description, category, status, release_notes, sort_order)
where not exists (
    select 1 from public.product_roadmap existing
    where existing.title = seed.title
);
