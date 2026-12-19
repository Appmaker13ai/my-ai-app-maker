alter table public.user_apps
  add column if not exists icon_storage_path text;
