-- Optional performance index. Run this statement by itself in the SQL Editor.
CREATE INDEX CONCURRENTLY IF NOT EXISTS user_notifications_event_analytics_idx
  ON public.user_notifications(event_id, user_id);
