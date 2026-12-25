-- Apply in the Supabase SQL Editor before deploying the updated PO Edge Function.
-- Existing retailer inbox tables, functions, policies and triggers are unchanged.
BEGIN;

ALTER TABLE public.purchase_order_notification_outbox
  ADD COLUMN IF NOT EXISTS push_snapshot_at timestamptz;

CREATE TABLE IF NOT EXISTS public.purchase_order_push_deliveries (
  delivery_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_id uuid NOT NULL REFERENCES public.purchase_order_notification_outbox(event_id) ON DELETE CASCADE,
  user_id uuid REFERENCES public.users(user_id) ON DELETE SET NULL,
  fcm_token text NOT NULL,
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'sent', 'failed')),
  attempt_count integer NOT NULL DEFAULT 0 CHECK (attempt_count >= 0),
  last_error text,
  fcm_message_name text,
  accepted_at timestamptz,
  created_at timestamptz NOT NULL DEFAULT now(),
  UNIQUE (event_id, fcm_token)
);
CREATE INDEX IF NOT EXISTS purchase_order_push_deliveries_event_status_idx
  ON public.purchase_order_push_deliveries(event_id, status);
ALTER TABLE public.purchase_order_push_deliveries ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.purchase_order_push_deliveries FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE public.purchase_order_push_deliveries TO service_role;

-- Snapshot eligible devices once there are tokens to send to. An empty snapshot
-- can be retried later when a user registers a device.
CREATE OR REPLACE FUNCTION public.initialize_purchase_order_push_deliveries(p_event_id uuid)
RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
DECLARE
  v_po_id uuid;
  v_snapshot_at timestamptz;
BEGIN
  SELECT o.po_id, o.push_snapshot_at INTO v_po_id, v_snapshot_at
  FROM public.purchase_order_notification_outbox o
  WHERE o.event_id = p_event_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Notification event not found'; END IF;
  IF v_snapshot_at IS NOT NULL THEN RETURN; END IF;

  INSERT INTO public.purchase_order_push_deliveries(event_id, user_id, fcm_token)
  SELECT p_event_id, u.user_id, d.fcm_token
  FROM public.purchase_order po
  JOIN public.users u ON u.is_active IS TRUE
  JOIN public.rbac_roles r ON r.role_id = u.role_id
  JOIN public.user_device_tokens d ON d.user_id = u.user_id
  WHERE po.po_id = v_po_id
    AND r.role_name IN ('admin', 'salesperson')
    AND u.user_id IS DISTINCT FROM po.created_by
  ON CONFLICT (event_id, fcm_token) DO NOTHING;

  IF EXISTS (SELECT 1 FROM public.purchase_order_push_deliveries WHERE event_id = p_event_id) THEN
    UPDATE public.purchase_order_notification_outbox SET push_snapshot_at = now()
    WHERE event_id = p_event_id;
  END IF;
END;
$$;
REVOKE ALL ON FUNCTION public.initialize_purchase_order_push_deliveries(uuid) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.initialize_purchase_order_push_deliveries(uuid) TO service_role;

-- Reporting functions run with owner privileges and check the current app role.
-- Raw device tokens are never returned.
CREATE OR REPLACE FUNCTION public.notification_analytics(
  p_from timestamptz, p_to timestamptz, p_route_id uuid DEFAULT NULL
) RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_result jsonb;
BEGIN
  IF public.is_active_app_admin_manager() IS NOT TRUE THEN
    RAISE EXCEPTION 'Admin or manager access required' USING ERRCODE = '42501';
  END IF;
  IF p_from IS NULL OR p_to IS NULL OR p_from >= p_to THEN
    RAISE EXCEPTION 'A valid date range is required';
  END IF;
  WITH campaigns AS (
    SELECT c.campaign_id, c.title, c.campaign_type, c.route_id, r.route_name,
      c.created_by, u.full_name AS created_by_name, c.created_at, c.scheduled_at,
      c.status, c.last_error, c.destination_type,
      (SELECT count(*) FROM public.notification_campaign_shops s WHERE s.campaign_id = c.campaign_id) AS shop_count,
      d.total, d.sent, d.failed, d.pending, d.read_count, d.attempts,
      d.first_sent_at, d.last_sent_at
    FROM public.notification_campaigns c
    LEFT JOIN public.routes r ON r.route_id = c.route_id
    LEFT JOIN public.users u ON u.user_id = c.created_by
    CROSS JOIN LATERAL (
      SELECT count(*) AS total,
        count(*) FILTER (WHERE status = 'sent') AS sent,
        count(*) FILTER (WHERE status = 'failed') AS failed,
        count(*) FILTER (WHERE status = 'pending') AS pending,
        count(*) FILTER (WHERE status = 'sent' AND read_at IS NOT NULL) AS read_count,
        coalesce(sum(attempt_count), 0) AS attempts,
        min(delivered_at) AS first_sent_at, max(delivered_at) AS last_sent_at
      FROM public.notification_campaign_deliveries WHERE campaign_id = c.campaign_id
    ) d
    WHERE c.created_at >= p_from AND c.created_at < p_to
      AND (p_route_id IS NULL OR c.route_id = p_route_id)
  ), po_events AS (
    SELECT o.event_id, o.po_id, po.po_route_id AS route_id, r.route_name,
      s.shop_name, o.created_at, o.processed_at, o.delivery_status, o.attempt_count,
      o.last_error, o.push_snapshot_at,
      (SELECT count(*) FROM public.user_notifications n WHERE n.event_id = o.event_id) AS inbox_count,
      (SELECT count(*) FROM public.user_notifications n WHERE n.event_id = o.event_id AND n.read_at IS NOT NULL) AS read_count,
      d.total, d.sent, d.failed, d.pending
    FROM public.purchase_order_notification_outbox o
    JOIN public.purchase_order po ON po.po_id = o.po_id
    LEFT JOIN public.routes r ON r.route_id = po.po_route_id
    LEFT JOIN public.shops s ON s.shop_id = po.po_shop_id
    CROSS JOIN LATERAL (
      SELECT count(*) AS total, count(*) FILTER (WHERE status = 'sent') AS sent,
        count(*) FILTER (WHERE status = 'failed') AS failed,
        count(*) FILTER (WHERE status = 'pending') AS pending
      FROM public.purchase_order_push_deliveries WHERE event_id = o.event_id
    ) d
    WHERE o.created_at >= p_from AND o.created_at < p_to
      AND (p_route_id IS NULL OR po.po_route_id = p_route_id)
  ), coverage AS (
    SELECT r.route_id, r.route_name, count(DISTINCT s.shop_id) AS shops,
      count(DISTINCT s.shop_id) FILTER (WHERE public.shop_has_retailer_fcm_token(s.shop_id)) AS with_device,
      (SELECT count(*) FROM campaigns c WHERE c.route_id = r.route_id) AS campaigns,
      (SELECT coalesce(sum(c.sent), 0) FROM campaigns c WHERE c.route_id = r.route_id) AS campaign_sent,
      (SELECT coalesce(sum(c.read_count), 0) FROM campaigns c WHERE c.route_id = r.route_id) AS campaign_read
    FROM public.routes r
    LEFT JOIN public.route_shop_links l ON l.route_id = r.route_id
    LEFT JOIN public.shops s ON s.shop_id = l.shop_id AND s.is_active IS TRUE
    WHERE r.is_active IS TRUE AND (p_route_id IS NULL OR r.route_id = p_route_id)
    GROUP BY r.route_id, r.route_name
  )
  SELECT jsonb_build_object(
    'campaign_totals', (SELECT jsonb_build_object(
      'campaigns', count(*), 'sent_campaigns', count(*) FILTER (WHERE status = 'sent'),
      'partial_campaigns', count(*) FILTER (WHERE status = 'partially_sent'),
      'failed_campaigns', count(*) FILTER (WHERE status = 'failed'),
      'scheduled_campaigns', count(*) FILTER (WHERE status = 'scheduled'),
      'processing_campaigns', count(*) FILTER (WHERE status = 'processing'),
      'cancelled_campaigns', count(*) FILTER (WHERE status = 'cancelled'),
      'devices', coalesce(sum(total), 0), 'sent', coalesce(sum(sent), 0),
      'failed', coalesce(sum(failed), 0), 'pending', coalesce(sum(pending), 0),
      'read_count', coalesce(sum(read_count), 0)) FROM campaigns),
    'po_totals', (SELECT jsonb_build_object(
      'events', count(*), 'sent_events', count(*) FILTER (WHERE delivery_status = 'sent'),
      'failed_events', count(*) FILTER (WHERE delivery_status = 'failed'),
      'pending_events', count(*) FILTER (WHERE delivery_status = 'pending'),
      'processing_events', count(*) FILTER (WHERE delivery_status = 'processing'),
      'tracked_events', count(*) FILTER (WHERE push_snapshot_at IS NOT NULL),
      'devices', coalesce(sum(total), 0), 'sent', coalesce(sum(sent), 0),
      'failed', coalesce(sum(failed), 0), 'pending', coalesce(sum(pending), 0),
      'inbox_count', coalesce(sum(inbox_count), 0), 'read_count', coalesce(sum(read_count), 0)) FROM po_events),
    'po_role_reads', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.role_name) FROM (
      SELECT r.role_name, count(*) AS inbox_count,
        count(*) FILTER (WHERE n.read_at IS NOT NULL) AS read_count
      FROM public.user_notifications n
      JOIN po_events e ON e.event_id = n.event_id
      JOIN public.users u ON u.user_id = n.user_id
      JOIN public.rbac_roles r ON r.role_id = u.role_id
      GROUP BY r.role_name
    ) x), '[]'::jsonb),
    'campaigns', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC) FROM
      (SELECT * FROM campaigns ORDER BY created_at DESC LIMIT 200) x), '[]'::jsonb),
    'po_events', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.created_at DESC) FROM
      (SELECT * FROM po_events ORDER BY created_at DESC LIMIT 200) x), '[]'::jsonb),
    'coverage', coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.route_name) FROM coverage x), '[]'::jsonb)
  ) INTO v_result;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.notification_analytics(timestamptz, timestamptz, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.notification_analytics(timestamptz, timestamptz, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.notification_analytics_details(p_kind text, p_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_result jsonb;
BEGIN
  IF public.is_active_app_admin_manager() IS NOT TRUE THEN
    RAISE EXCEPTION 'Admin or manager access required' USING ERRCODE = '42501';
  END IF;
  IF p_kind = 'campaign' THEN
    SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.user_name, x.status), '[]'::jsonb)
    INTO v_result FROM (
      SELECT d.user_id, u.full_name AS user_name, r.role_name, d.status, d.attempt_count,
        replace(d.last_error, d.fcm_token, '[redacted]') AS last_error,
        d.delivered_at AS accepted_at, d.read_at
      FROM public.notification_campaign_deliveries d
      LEFT JOIN public.users u ON u.user_id = d.user_id
      LEFT JOIN public.rbac_roles r ON r.role_id = u.role_id WHERE d.campaign_id = p_id
    ) x;
  ELSIF p_kind = 'po' THEN
    SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.user_name, x.status), '[]'::jsonb)
    INTO v_result FROM (
      SELECT d.user_id, u.full_name AS user_name, r.role_name, d.status, d.attempt_count,
        replace(d.last_error, d.fcm_token, '[redacted]') AS last_error, d.accepted_at, n.read_at
      FROM public.purchase_order_push_deliveries d
      LEFT JOIN public.users u ON u.user_id = d.user_id
      LEFT JOIN public.rbac_roles r ON r.role_id = u.role_id
      LEFT JOIN public.user_notifications n ON n.event_id = d.event_id AND n.user_id = d.user_id
      WHERE d.event_id = p_id
      UNION ALL
      SELECT n.user_id, u.full_name, r.role_name, 'no device record'::text, 0, NULL::text,
        NULL::timestamptz, n.read_at
      FROM public.user_notifications n LEFT JOIN public.users u ON u.user_id = n.user_id
      LEFT JOIN public.rbac_roles r ON r.role_id = u.role_id
      WHERE n.event_id = p_id AND NOT EXISTS (
        SELECT 1 FROM public.purchase_order_push_deliveries d
        WHERE d.event_id = n.event_id AND d.user_id = n.user_id
      )
    ) x;
  ELSE
    RAISE EXCEPTION 'Unknown notification type';
  END IF;
  IF p_kind = 'campaign' THEN
    RETURN jsonb_build_object('recipients', v_result, 'shops', coalesce((
      SELECT jsonb_agg(jsonb_build_object('shop_id', s.shop_id, 'shop_name', s.shop_name)
        ORDER BY s.shop_name)
      FROM public.notification_campaign_shops cs
      JOIN public.shops s ON s.shop_id = cs.shop_id WHERE cs.campaign_id = p_id
    ), '[]'::jsonb));
  END IF;
  RETURN jsonb_build_object('recipients', v_result, 'shops', '[]'::jsonb);
END;
$$;
REVOKE ALL ON FUNCTION public.notification_analytics_details(text, uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.notification_analytics_details(text, uuid) TO authenticated;

CREATE OR REPLACE FUNCTION public.notification_analytics_route_shops(p_route_id uuid)
RETURNS jsonb LANGUAGE plpgsql STABLE SECURITY DEFINER SET search_path = '' AS $$
DECLARE v_result jsonb;
BEGIN
  IF public.is_active_app_admin_manager() IS NOT TRUE THEN
    RAISE EXCEPTION 'Admin or manager access required' USING ERRCODE = '42501';
  END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.shop_name), '[]'::jsonb)
  INTO v_result FROM (
    SELECT DISTINCT s.shop_id, s.shop_name,
      public.shop_has_retailer_fcm_token(s.shop_id) AS has_device
    FROM public.route_shop_links l JOIN public.shops s ON s.shop_id = l.shop_id
    WHERE l.route_id = p_route_id AND s.is_active IS TRUE
  ) x;
  RETURN v_result;
END;
$$;
REVOKE ALL ON FUNCTION public.notification_analytics_route_shops(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.notification_analytics_route_shops(uuid) TO authenticated;
NOTIFY pgrst, 'reload schema';
COMMIT;
