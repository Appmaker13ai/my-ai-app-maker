create or replace function appora_private.create_ai_generation_job(
 p_job_id uuid,p_user_id uuid,p_request_id uuid,p_appora_app_id uuid,
 p_app_name text,p_app_idea text,p_prompt text,p_reserved_credits bigint
) returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_res jsonb; v_existing public.ai_generation_jobs%rowtype; v_active public.ai_generation_jobs%rowtype;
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
 select * into v_active from public.ai_generation_jobs where user_id=p_user_id and status in ('queued','running') order by created_at desc limit 1 for update;
 if found then return jsonb_build_object('ok',true,'existing',true,'job_id',v_active.id,'status',v_active.status); end if;
 v_res:=appora_private.reserve_ai_credits(p_user_id,p_request_id,p_reserved_credits,'generate');
 if coalesce((v_res->>'ok')::boolean,false) is not true or coalesce(v_res->>'status','')<>'reserved' then return coalesce(v_res,'{"ok":false,"reason":"credit_reservation_failed"}'::jsonb); end if;
 insert into public.ai_generation_jobs(id,request_id,user_id,appora_app_id,app_name,app_idea,prompt,reserved_credits,status)
 values(p_job_id,p_request_id,p_user_id,p_appora_app_id,btrim(p_app_name),p_app_idea,p_prompt,p_reserved_credits,'queued');
 return jsonb_build_object('ok',true,'existing',false,'job_id',p_job_id,'status','queued','reserved_credits',p_reserved_credits,'balance',v_res->'balance');
end; $function$;

create or replace function appora_private.fail_ai_generation_job(p_job_id uuid,p_github_run_id bigint,p_error_code text)
returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_job public.ai_generation_jobs%rowtype; v_res appora_private.ai_credit_reservations%rowtype; v_release jsonb;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 select * into v_job from public.ai_generation_jobs where id=p_job_id for update;
 if not found then return jsonb_build_object('ok',false,'reason','job_not_found'); end if;
 if v_job.status='queued' and v_job.github_run_id is null and p_github_run_id is not null then
  update public.ai_generation_jobs set github_run_id=p_github_run_id where id=p_job_id;
  v_job.github_run_id:=p_github_run_id;
 end if;
 if v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_generation_runner_mismatch'; end if;
 if v_job.status='succeeded' then return jsonb_build_object('ok',true,'status','succeeded','already_saved',true); end if;
 if v_job.status='failed' then return jsonb_build_object('ok',true,'status','failed','duplicate',true); end if;
 select * into v_res from appora_private.ai_credit_reservations where request_id=v_job.request_id and user_id=v_job.user_id for update;
 if found and v_res.status='reserved' then v_release:=appora_private.release_ai_credits(v_job.user_id,v_job.request_id,'generation_failed');
 elsif found and v_res.status='settled' then raise exception 'cannot_fail_settled_generation'; end if;
 update public.ai_generation_jobs set status='failed',error_code=left(coalesce(nullif(p_error_code,''),'generation_failed'),80),updated_at=now() where id=p_job_id;
 return jsonb_build_object('ok',true,'status','failed','credits_released',coalesce(v_release->>'status','not_reserved'));
end; $function$;

alter table public.ai_usage_events add column if not exists request_id uuid;
create unique index if not exists ai_usage_events_request_id_uidx on public.ai_usage_events(request_id) where request_id is not null;

create or replace function appora_private.complete_ai_generation_job(
 p_job_id uuid,p_github_run_id bigint,p_html_content text,p_actual_credits bigint,p_usage_metadata jsonb
) returns jsonb language plpgsql security definer set search_path = ''
as $function$
declare v_job public.ai_generation_jobs%rowtype; v_saved jsonb; v_app_id uuid;
 v_prompt bigint; v_output bigint; v_thinking bigint;
begin
 if coalesce(auth.jwt()->>'role','')<>'service_role' then raise exception 'not_authorized'; end if;
 select * into v_job from public.ai_generation_jobs where id=p_job_id for update;
 if not found or v_job.status not in ('running','succeeded') then raise exception 'ai_generation_job_not_claimed'; end if;
 if v_job.github_run_id is distinct from p_github_run_id then raise exception 'ai_generation_runner_mismatch'; end if;
 if v_job.status='succeeded' then return jsonb_build_object('ok',true,'duplicate',true,'app_id',v_job.saved_app_id,'status','succeeded'); end if;
 v_saved:=appora_private.save_ai_generated_app(v_job.user_id,v_job.app_name,v_job.app_idea,p_html_content,v_job.appora_app_id,v_job.request_id,p_actual_credits,coalesce(p_usage_metadata,'{}'::jsonb));
 v_app_id:=nullif(v_saved->>'app_id','')::uuid;
 if v_app_id is null then raise exception 'ai_generation_app_save_failed'; end if;
 v_prompt:=greatest(0,coalesce(nullif(p_usage_metadata->>'prompt_tokens','')::bigint,0));
 v_output:=greatest(0,coalesce(nullif(p_usage_metadata->>'candidate_tokens','')::bigint,0));
 v_thinking:=greatest(0,coalesce(nullif(p_usage_metadata->>'thinking_tokens','')::bigint,0));
 insert into public.ai_usage_events(request_id,user_id,appora_app_id,operation_type,model_id,prompt_tokens,output_tokens,thinking_tokens,total_tokens)
 values(v_job.request_id,v_job.user_id,v_job.appora_app_id,'generate','gemini-3.8-flash',
   case when coalesce((p_usage_metadata->>'usage_metadata_missing')::boolean,false) then null else v_prompt end,
   case when coalesce((p_usage_metadata->>'usage_metadata_missing')::boolean,false) then null else v_output end,
   case when coalesce((p_usage_metadata->>'usage_metadata_missing')::boolean,false) then null else v_thinking end,
   case when coalesce((p_usage_metadata->>'usage_metadata_missing')::boolean,false) then null else v_prompt+v_output+v_thinking end)
 on conflict (request_id) where request_id is not null do nothing;
 update public.ai_generation_jobs set status='succeeded',saved_app_id=v_app_id,error_code=null,usage_metadata=coalesce(p_usage_metadata,'{}'::jsonb),updated_at=now() where id=p_job_id;
 return jsonb_build_object('ok',true,'app_id',v_app_id,'status','succeeded','duplicate',coalesce((v_saved->>'duplicate')::boolean,false));
end; $function$;