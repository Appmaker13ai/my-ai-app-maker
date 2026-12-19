create policy ai_generation_jobs_service_role_only
on public.ai_generation_jobs
for all
to service_role
using (true)
with check (true);