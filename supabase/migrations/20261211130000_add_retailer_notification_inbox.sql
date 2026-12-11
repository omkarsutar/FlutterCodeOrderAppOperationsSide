BEGIN;

ALTER TABLE public.notification_campaign_deliveries
    ADD COLUMN IF NOT EXISTS read_at timestamptz;

CREATE INDEX IF NOT EXISTS notification_campaign_deliveries_user_unread_idx
    ON public.notification_campaign_deliveries(user_id, delivered_at DESC)
    WHERE read_at IS NULL;

CREATE OR REPLACE FUNCTION public.get_retailer_notifications(
    p_limit integer DEFAULT 100
)
RETURNS TABLE (
    delivery_id uuid,
    campaign_id uuid,
    campaign_type text,
    title text,
    body text,
    delivered_at timestamptz,
    read_at timestamptz
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
    SELECT
        delivery.delivery_id,
        delivery.campaign_id,
        campaign.campaign_type,
        campaign.title,
        campaign.body,
        delivery.delivered_at,
        delivery.read_at
    FROM public.notification_campaign_deliveries AS delivery
    JOIN public.notification_campaigns AS campaign
      ON campaign.campaign_id = delivery.campaign_id
    WHERE delivery.user_id = auth.uid()
      AND delivery.status = 'sent'
    ORDER BY delivery.delivered_at DESC NULLS LAST
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 100), 1), 100);
$function$;

CREATE OR REPLACE FUNCTION public.get_retailer_unread_notification_count()
RETURNS integer
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
    SELECT count(*)::integer
    FROM public.notification_campaign_deliveries AS delivery
    WHERE delivery.user_id = auth.uid()
      AND delivery.status = 'sent'
      AND delivery.read_at IS NULL;
$function$;

CREATE OR REPLACE FUNCTION public.mark_retailer_notification_read(
    p_delivery_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication is required';
    END IF;

    UPDATE public.notification_campaign_deliveries
    SET read_at = COALESCE(read_at, now())
    WHERE delivery_id = p_delivery_id
      AND user_id = auth.uid()
      AND status = 'sent';

    RETURN FOUND;
END;
$function$;

REVOKE ALL ON FUNCTION public.get_retailer_notifications(integer)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_retailer_notifications(integer)
    TO authenticated;

REVOKE ALL ON FUNCTION public.get_retailer_unread_notification_count()
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_retailer_unread_notification_count()
    TO authenticated;

REVOKE ALL ON FUNCTION public.mark_retailer_notification_read(uuid)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_retailer_notification_read(uuid)
    TO authenticated;

COMMIT;
