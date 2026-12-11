BEGIN;

CREATE OR REPLACE FUNCTION public.mark_retailer_campaign_notification_read(
    p_campaign_id uuid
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
    WHERE campaign_id = p_campaign_id
      AND user_id = auth.uid()
      AND status = 'sent';

    RETURN FOUND;
END;
$function$;

REVOKE ALL ON FUNCTION public.mark_retailer_campaign_notification_read(uuid)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.mark_retailer_campaign_notification_read(uuid)
    TO authenticated;

COMMIT;
