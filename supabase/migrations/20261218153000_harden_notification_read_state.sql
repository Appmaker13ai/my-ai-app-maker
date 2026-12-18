-- Keep notification acknowledgements row-scoped without exposing a SECURITY DEFINER RPC.
drop function if exists public.mark_app_notification_read(uuid);

drop policy if exists "Users can update their own notification read state" on public.app_notifications;
grant update (read_at) on public.app_notifications to authenticated;

create policy "Users can update their own notification read state"
  on public.app_notifications
  for update
  to authenticated
  using ((select auth.uid()) = user_id)
  with check ((select auth.uid()) = user_id);
