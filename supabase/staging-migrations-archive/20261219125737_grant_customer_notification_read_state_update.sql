-- Allow signed-in customers to update only the read timestamp on their own notifications.
-- Row-level security remains enabled; existing SELECT/UPDATE policies continue to scope rows.
GRANT UPDATE (read_at) ON TABLE public.app_notifications TO authenticated;
