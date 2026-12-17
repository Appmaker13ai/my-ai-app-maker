
create or replace function public.appora_check_ai_edit_limit(p_user_id uuid,p_app_id uuid)
returns jsonb language sql security definer
set search_path = pg_catalog, appora_private, public
as $$ select appora_private.check_ai_edit_limit(p_user_id,p_app_id); $$;

create or replace function public.appora_record_ai_edit_failure(p_user_id uuid,p_app_id uuid)
returns jsonb language sql security definer
set search_path = pg_catalog, appora_private, public
as $$ select appora_private.record_ai_edit_failure(p_user_id,p_app_id); $$;

create or replace function public.appora_reset_ai_edit_failures(p_user_id uuid,p_app_id uuid)
returns jsonb language sql security definer
set search_path = pg_catalog, appora_private, public
as $$ select appora_private.reset_ai_edit_failures(p_user_id,p_app_id); $$;

revoke all on function public.appora_check_ai_edit_limit(uuid,uuid) from public,anon,authenticated;
revoke all on function public.appora_record_ai_edit_failure(uuid,uuid) from public,anon,authenticated;
revoke all on function public.appora_reset_ai_edit_failures(uuid,uuid) from public,anon,authenticated;
grant execute on function public.appora_check_ai_edit_limit(uuid,uuid) to service_role;
grant execute on function public.appora_record_ai_edit_failure(uuid,uuid) to service_role;
grant execute on function public.appora_reset_ai_edit_failures(uuid,uuid) to service_role;
