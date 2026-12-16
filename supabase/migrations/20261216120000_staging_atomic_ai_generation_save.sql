-- Atomic AI generation: save the generated app and settle its reserved Credits
-- in one PostgreSQL transaction. Applied to Staging only.

create or replace function appora_private.save_ai_generated_app(
  p_user_id uuid,
  p_app_name text,
  p_app_idea text,
  p_html_content text,
  p_appora_app_id uuid,
  p_request_id uuid,
  p_actual_credits bigint,
  p_usage_metadata jsonb default '{}'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_res appora_private.ai_credit_reservations%rowtype;
  v_saved_id uuid;
  v_settlement jsonb;
begin
  if coalesce(auth.jwt()->>'role','') <> 'service_role' then
    raise exception 'not_authorized';
  end if;

  if p_user_id is null or p_request_id is null or p_appora_app_id is null
     or p_app_name is null or length(btrim(p_app_name))=0 or length(p_app_name)>160
     or p_app_idea is null or length(btrim(p_app_idea))=0 or length(p_app_idea)>20000
     or p_html_content is null or length(p_html_content)<20 or length(p_html_content)>2000000
     or position('<!doctype html' in lower(p_html_content))=0
     or position('</html>' in lower(p_html_content))=0
     or p_actual_credits is null or p_actual_credits<0 or p_actual_credits>1000000 then
    raise exception 'invalid_ai_generation_save';
  end if;

  select * into v_res
    from appora_private.ai_credit_reservations
   where request_id=p_request_id and user_id=p_user_id
   for update;

  if not found or v_res.operation_type<>'generate' then
    raise exception 'ai_generation_reservation_not_found';
  end if;

  if v_res.status='settled' then
    if v_res.saved_app_id is null then
      raise exception 'settled_generation_missing_saved_app';
    end if;
    return jsonb_build_object(
      'ok',true,'duplicate',true,'app_id',v_res.saved_app_id,
      'settlement',jsonb_build_object(
        'ok',true,'duplicate',true,'status','settled',
        'charged_credits',v_res.charged_credits
      )
    );
  end if;

  if v_res.status<>'reserved' then
    raise exception 'ai_generation_reservation_not_active';
  end if;

  insert into public.user_apps
    (user_id,app_name,app_idea,html_content,appora_app_id)
  values
    (p_user_id,btrim(p_app_name),p_app_idea,p_html_content,p_appora_app_id)
  returning id into v_saved_id;

  v_settlement := appora_private.settle_ai_credits(
    p_user_id,p_request_id,p_actual_credits,coalesce(p_usage_metadata,'{}'::jsonb)
  );

  update appora_private.ai_credit_reservations
     set saved_app_id=v_saved_id,updated_at=now()
   where request_id=p_request_id and user_id=p_user_id;

  return jsonb_build_object(
    'ok',true,'duplicate',false,'app_id',v_saved_id,'settlement',v_settlement
  );
end;
$function$;

revoke all on function appora_private.save_ai_generated_app(uuid,text,text,text,uuid,uuid,bigint,jsonb) from public, anon, authenticated;
grant execute on function appora_private.save_ai_generated_app(uuid,text,text,text,uuid,uuid,bigint,jsonb) to service_role;

create or replace function public.appora_save_ai_generated_app(
  p_user_id uuid,
  p_app_name text,
  p_app_idea text,
  p_html_content text,
  p_appora_app_id uuid,
  p_request_id uuid,
  p_actual_credits bigint,
  p_usage_metadata jsonb default '{}'::jsonb
)
returns jsonb
language sql
security definer
set search_path = ''
as $function$
  select appora_private.save_ai_generated_app(
    p_user_id,p_app_name,p_app_idea,p_html_content,p_appora_app_id,
    p_request_id,p_actual_credits,p_usage_metadata
  );
$function$;

revoke all on function public.appora_save_ai_generated_app(uuid,text,text,text,uuid,uuid,bigint,jsonb) from public, anon, authenticated;
grant execute on function public.appora_save_ai_generated_app(uuid,text,text,text,uuid,uuid,bigint,jsonb) to service_role;
