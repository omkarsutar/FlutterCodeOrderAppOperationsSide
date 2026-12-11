BEGIN;

CREATE TABLE IF NOT EXISTS public.retailer_notification_events (
    event_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    delivery_id uuid NOT NULL
        REFERENCES public.notification_campaign_deliveries(delivery_id)
        ON DELETE CASCADE,
    user_id uuid NOT NULL
        REFERENCES public.users(user_id)
        ON DELETE CASCADE,
    changed_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS retailer_notification_events_user_idx
    ON public.retailer_notification_events(user_id, changed_at DESC);

ALTER TABLE public.retailer_notification_events ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Retailers can read their notification events"
    ON public.retailer_notification_events;
CREATE POLICY "Retailers can read their notification events"
    ON public.retailer_notification_events
    FOR SELECT
    TO authenticated
    USING (user_id = auth.uid());

REVOKE ALL ON TABLE public.retailer_notification_events
    FROM anon, authenticated;
GRANT SELECT ON TABLE public.retailer_notification_events
    TO authenticated;
GRANT ALL ON TABLE public.retailer_notification_events
    TO service_role;

CREATE OR REPLACE FUNCTION public.record_retailer_notification_event()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    INSERT INTO public.retailer_notification_events (
        delivery_id,
        user_id
    )
    VALUES (
        NEW.delivery_id,
        NEW.user_id
    );

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS notification_delivery_realtime_event
    ON public.notification_campaign_deliveries;
CREATE TRIGGER notification_delivery_realtime_event
AFTER INSERT OR UPDATE OF status, delivered_at, read_at
ON public.notification_campaign_deliveries
FOR EACH ROW
EXECUTE FUNCTION public.record_retailer_notification_event();

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = 'retailer_notification_events'
    ) THEN
        ALTER PUBLICATION supabase_realtime
            ADD TABLE public.retailer_notification_events;
    END IF;
END;
$$;

COMMIT;
