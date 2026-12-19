-- Optional non-customer product configuration seed.
-- These eight public roadmap entries were compared read-only between Old Production and Staging
-- on 2026-12-19 and were identical. No customer or test records are included.
-- Review roadmap wording/statuses before applying. This file is NOT part of the schema baseline.

BEGIN;

INSERT INTO public.product_roadmap
  (title, description, category, status, release_notes, sort_order, is_published)
SELECT v.title, v.description, v.category, v.status, v.release_notes, v.sort_order, v.is_published
FROM (VALUES
  ('Prompt-based HTML App Generation',
   'Create mobile-friendly HTML apps by describing your idea in a text prompt.',
   'App Generation', 'Live',
   'Available in the current APPORA AI app generator.', 10, true),
  ('APPORA Android APK',
   'Download and use the APPORA AI Android application.',
   'Android App', 'Live',
   'The APPORA Android APK has been built and is available for download.', 20, true),
  ('My Apps: Save, Open and Download',
   'Keep generated apps in your account, reopen them, edit them and download their HTML files.',
   'Workspace', 'Live',
   'Available in the current customer dashboard.', 30, true),
  ('Generated App Login and Cloud Data',
   'Provide generated apps with account sign-in and per-user cloud data storage.',
   'Backend', 'In Development',
   'The integration and database migration are present in the codebase; deployment and end-to-end verification are still required.', 40, true),
  ('Automatic Backend and Database Setup',
   'Generate app-specific backend structures and database schemas from the customer prompt.',
   'Full-Stack Builder', 'Planned',
   'Planned capability; not currently offered as automatic per-app provisioning.', 50, true),
  ('One-Click App Publishing and Hosting',
   'Publish generated apps to a public URL and manage updates from the customer dashboard.',
   'Publishing', 'Planned',
   'Planned capability; generated HTML download is available today.', 60, true),
  ('Payment Gateway Integrations',
   'Connect payment providers so customers can accept payments inside the apps they build.',
   'Integrations', 'Planned',
   'Planned capability; payment processing is not represented as live.', 70, true),
  ('Offline-First Apps with Automatic Sync',
   'Build apps that continue working offline and securely sync data when connectivity returns.',
   'App Architecture', 'Future',
   'Future capability; offline-first generation and sync are not yet verified.', 80, true)
) AS v(title, description, category, status, release_notes, sort_order, is_published)
WHERE NOT EXISTS (
  SELECT 1 FROM public.product_roadmap p WHERE p.title = v.title
);

COMMIT;
