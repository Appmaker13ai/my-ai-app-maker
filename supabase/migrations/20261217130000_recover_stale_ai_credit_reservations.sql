-- Safely recover AI credit reservations left behind by an interrupted customer session.
-- Only reservations older than 10 minutes, still reserved, and not attached to a saved app qualify.
-- The function is callable only by the trusted service-role Edge Function.

create or replace function appora_private.recover_stale_ai_credit_reservations(p_user_id uuid)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_res record;
  v_result jsonb;
  v_recovered jsonb := '[]'::jsonb;
  v_count integer := 0;
begin
  if coalesce(auth.jwt() ->> 'role', '') <> 'service_role' then
    raise exception 'not_authorized';
  end if;
  if p_user_id is null then
    raise exception 'invalid_user';
  end if;

  for v_res in
    select r.request_id
      from appora_private.ai_credit_reservations r
     where r.user_id = p_user_id
       and r.status = 'reserved'
       and r.saved_app_id is null
       and r.created_at < now() - interval '10 minutes'
     order by r.created_at
     for update skip locked
  loop
    v_result := appora_private.release_ai_credits(
      p_user_id,
      v_res.request_id,
      'stale_interrupted_request'
    );
    if coalesce(v_result ->> 'status', '') = 'released' then
      v_count := v_count + 1;
      v_recovered := v_recovered || jsonb_build_array(jsonb_build_object(
        'request_id', v_res.request_id,
        'restored_credits', coalesce((v_result ->> 'restored_credits')::bigint, 0)
      ));
    end if;
  end loop;

  return jsonb_build_object(
    'ok', true,
    'recovered_count', v_count,
    'recovered', v_recovered
  );
end;
$function$;

create or replace function public.appora_recover_stale_ai_credit_reservations(p_user_id uuid)
returns jsonb
language sql
security definer
set search_path = ''
as $function$
  select appora_private.recover_stale_ai_credit_reservations(p_user_id);
$function$;

revoke all on function public.appora_recover_stale_ai_credit_reservations(uuid) from public, anon, authenticated;
grant execute on function public.appora_recover_stale_ai_credit_reservations(uuid) to service_role;
