-- Serialize all AI operations per customer across Generate and Edit.
-- A customer may have only one queued/running AI operation at a time.
CREATE OR REPLACE FUNCTION appora_private.create_ai_generation_job(
 p_job_id uuid, p_user_id uuid, p_request_id uuid, p_appora_app_id uuid,
 p_app_name text, p_app_idea text, p_prompt text, p_reserved_credits bigint
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare v_res jsonb; v_existing public.ai_generation_jobs%rowtype; v_active_generation public.ai_generation_jobs%rowtype; v_active_edit public.ai_edit_jobs%rowtype;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 if p_job_id is null or p_user_id is null or p_request_id is null or p_appora_app_id is null or p_job_id<>p_request_id
 or p_app_name is null or length(btrim(p_app_name))=0 or length(p_app_name)>160
 or p_app_idea is null or length(btrim(p_app_idea))=0 or length(p_app_idea)>20000
 or p_prompt is null or length(p_prompt)<100 or length(p_prompt)>100000
 or p_reserved_credits is null or p_reserved_credits<=0 or p_reserved_credits>1000000 then raise exception 'invalid_ai_generation_job'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user_id::text,0));
 select * into v_existing from public.ai_generation_jobs where request_id=p_request_id for update;
 if found then
  if v_existing.user_id<>p_user_id then raise exception 'ai_generation_job_conflict'; end if;
  return jsonb_build_object('ok',true,'existing',true,'job_id',v_existing.id,'status',v_existing.status);
 end if;
 select * into v_active_generation from public.ai_generation_jobs where user_id=p_user_id and status in ('queued','running') order by created_at desc limit 1 for update;
 if found then return jsonb_build_object('ok',false,'reason','ai_operation_in_progress','active_operation','generate','status',v_active_generation.status); end if;
 select * into v_active_edit from public.ai_edit_jobs where user_id=p_user_id and status in ('queued','running') order by created_at desc limit 1 for update;
 if found then return jsonb_build_object('ok',false,'reason','ai_operation_in_progress','active_operation','edit','status',v_active_edit.status); end if;
 v_res:=appora_private.reserve_ai_credits(p_user_id,p_request_id,p_reserved_credits,'generate');
 if coalesce((v_res->>'ok')::boolean,false) is not true or coalesce(v_res->>'status','')<>'reserved' then return coalesce(v_res,'{"ok":false,"reason":"credit_reservation_failed"}'::jsonb); end if;
 insert into public.ai_generation_jobs(id,request_id,user_id,appora_app_id,app_name,app_idea,prompt,reserved_credits,status)
 values(p_job_id,p_request_id,p_user_id,p_appora_app_id,btrim(p_app_name),p_app_idea,p_prompt,p_reserved_credits,'queued');
 return jsonb_build_object('ok',true,'existing',false,'job_id',p_job_id,'status','queued','reserved_credits',p_reserved_credits,'balance',v_res->'balance');
end;
$function$;

CREATE OR REPLACE FUNCTION appora_private.create_ai_edit_job(
 p_job_id uuid, p_user_id uuid, p_request_id uuid, p_app_id uuid, p_appora_app_id uuid,
 p_app_name text, p_prompt text, p_reserved_credits bigint
) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path TO ''
AS $function$
declare v_res jsonb; v_existing public.ai_edit_jobs%rowtype; v_active_edit public.ai_edit_jobs%rowtype; v_active_generation public.ai_generation_jobs%rowtype;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 if p_job_id is null or p_job_id<>p_request_id or p_user_id is null or p_app_id is null or p_appora_app_id is null
 or p_app_name is null or length(btrim(p_app_name))=0 or length(p_app_name)>160
 or p_prompt is null or length(p_prompt)<100 or length(p_prompt)>2000000
 or p_reserved_credits is null or p_reserved_credits<=0 or p_reserved_credits>1000000 then raise exception 'invalid_ai_edit_job'; end if;
 perform pg_advisory_xact_lock(hashtextextended(p_user_id::text,0));
 select * into v_existing from public.ai_edit_jobs where request_id=p_request_id for update;
 if found then
  if v_existing.user_id<>p_user_id then raise exception 'ai_edit_job_conflict'; end if;
  return jsonb_build_object('ok',true,'existing',true,'job_id',v_existing.id,'status',v_existing.status);
 end if;
 select * into v_active_edit from public.ai_edit_jobs where user_id=p_user_id and status in ('queued','running') order by created_at desc limit 1 for update;
 if found then return jsonb_build_object('ok',false,'reason','ai_operation_in_progress','active_operation','edit','status',v_active_edit.status); end if;
 select * into v_active_generation from public.ai_generation_jobs where user_id=p_user_id and status in ('queued','running') order by created_at desc limit 1 for update;
 if found then return jsonb_build_object('ok',false,'reason','ai_operation_in_progress','active_operation','generate','status',v_active_generation.status); end if;
 perform 1 from public.user_apps where id=p_app_id and user_id=p_user_id for update;
 if not found then raise exception 'app_not_found_or_not_owned'; end if;
 v_res:=appora_private.reserve_ai_credits(p_user_id,p_request_id,p_reserved_credits,'edit');
 if coalesce((v_res->>'ok')::boolean,false) is not true or coalesce(v_res->>'status','')<>'reserved' then return coalesce(v_res,'{"ok":false,"reason":"credit_reservation_failed"}'::jsonb); end if;
 insert into public.ai_edit_jobs(id,request_id,user_id,app_id,appora_app_id,app_name,prompt,reserved_credits)
 values(p_job_id,p_request_id,p_user_id,p_app_id,p_appora_app_id,btrim(p_app_name),p_prompt,p_reserved_credits);
 return jsonb_build_object('ok',true,'existing',false,'job_id',p_job_id,'status','queued','reserved_credits',p_reserved_credits);
end;
$function$;
