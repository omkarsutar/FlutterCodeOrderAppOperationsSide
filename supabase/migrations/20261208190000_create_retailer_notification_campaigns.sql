BEGIN;

CREATE TABLE IF NOT EXISTS public.notification_campaigns (
    campaign_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    created_by uuid NOT NULL
        REFERENCES public.users(user_id)
        ON DELETE RESTRICT,
    campaign_type text NOT NULL
        CHECK (campaign_type IN ('delivery_reminder', 'offer')),
    title text NOT NULL
        CHECK (length(btrim(title)) BETWEEN 1 AND 120),
    body text NOT NULL
        CHECK (length(btrim(body)) BETWEEN 1 AND 1000),
    route_id uuid NOT NULL
        REFERENCES public.routes(route_id)
        ON DELETE RESTRICT,
    scheduled_at timestamptz NOT NULL,
    status text NOT NULL DEFAULT 'scheduled'
        CHECK (
            status IN (
                'scheduled',
                'processing',
                'sent',
                'partially_sent',
                'failed',
                'cancelled'
            )
        ),
    attempt_count integer NOT NULL DEFAULT 0
        CHECK (attempt_count >= 0),
    last_error text,
    created_at timestamptz NOT NULL DEFAULT now(),
    started_at timestamptz,
    completed_at timestamptz,
    locked_at timestamptz
);

CREATE INDEX IF NOT EXISTS notification_campaigns_due_idx
    ON public.notification_campaigns (scheduled_at)
    WHERE status = 'scheduled';

CREATE INDEX IF NOT EXISTS notification_campaigns_processing_idx
    ON public.notification_campaigns (locked_at)
    WHERE status = 'processing';

CREATE TABLE IF NOT EXISTS public.notification_campaign_shops (
    campaign_id uuid NOT NULL
        REFERENCES public.notification_campaigns(campaign_id)
        ON DELETE CASCADE,
    shop_id uuid NOT NULL
        REFERENCES public.shops(shop_id)
        ON DELETE RESTRICT,
    PRIMARY KEY (campaign_id, shop_id)
);

CREATE TABLE IF NOT EXISTS public.notification_campaign_deliveries (
    delivery_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    campaign_id uuid NOT NULL
        REFERENCES public.notification_campaigns(campaign_id)
        ON DELETE CASCADE,
    user_id uuid NOT NULL
        REFERENCES public.users(user_id)
        ON DELETE CASCADE,
    fcm_token text NOT NULL,
    status text NOT NULL DEFAULT 'pending'
        CHECK (status IN ('pending', 'sent', 'failed')),
    attempt_count integer NOT NULL DEFAULT 0
        CHECK (attempt_count >= 0),
    last_error text,
    delivered_at timestamptz,
    CONSTRAINT notification_campaign_deliveries_campaign_token_key
        UNIQUE (campaign_id, fcm_token)
);

CREATE INDEX IF NOT EXISTS notification_campaign_deliveries_pending_idx
    ON public.notification_campaign_deliveries (campaign_id, status)
    WHERE status = 'pending';

ALTER TABLE public.notification_campaigns ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_campaign_shops ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.notification_campaign_deliveries ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Campaign managers can read notification campaigns"
    ON public.notification_campaigns;
CREATE POLICY "Campaign managers can read notification campaigns"
    ON public.notification_campaigns
    FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.users AS u
            JOIN public.rbac_roles AS r ON r.role_id = u.role_id
            WHERE u.user_id = auth.uid()
              AND u.is_active
              AND r.role_name IN ('admin', 'manager')
        )
    );

DROP POLICY IF EXISTS "Campaign managers can read campaign shops"
    ON public.notification_campaign_shops;
CREATE POLICY "Campaign managers can read campaign shops"
    ON public.notification_campaign_shops
    FOR SELECT
    TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.users AS u
            JOIN public.rbac_roles AS r ON r.role_id = u.role_id
            WHERE u.user_id = auth.uid()
              AND u.is_active
              AND r.role_name IN ('admin', 'manager')
        )
    );

REVOKE ALL ON TABLE public.notification_campaigns
    FROM anon, authenticated;
REVOKE ALL ON TABLE public.notification_campaign_shops
    FROM anon, authenticated;
REVOKE ALL ON TABLE public.notification_campaign_deliveries
    FROM anon, authenticated;

GRANT SELECT ON TABLE public.notification_campaigns,
    public.notification_campaign_shops TO authenticated;
GRANT ALL ON TABLE public.notification_campaigns,
    public.notification_campaign_shops,
    public.notification_campaign_deliveries TO service_role;

CREATE OR REPLACE FUNCTION public.create_notification_campaign(
    p_campaign_type text,
    p_title text,
    p_body text,
    p_route_id uuid,
    p_shop_ids uuid[],
    p_scheduled_at timestamptz
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_campaign_id uuid;
    v_requested_shop_count integer;
    v_eligible_shop_count integer;
BEGIN
    IF auth.uid() IS NULL THEN
        RAISE EXCEPTION 'Authentication is required';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM public.users AS u
        JOIN public.rbac_roles AS r ON r.role_id = u.role_id
        WHERE u.user_id = auth.uid()
          AND u.is_active
          AND r.role_name IN ('admin', 'manager')
    ) THEN
        RAISE EXCEPTION 'Only active admins and managers can create campaigns';
    END IF;

    IF p_campaign_type NOT IN ('delivery_reminder', 'offer') THEN
        RAISE EXCEPTION 'Unsupported notification campaign type';
    END IF;

    IF p_title IS NULL OR length(btrim(p_title)) NOT BETWEEN 1 AND 120 THEN
        RAISE EXCEPTION 'Title must contain between 1 and 120 characters';
    END IF;

    IF p_body IS NULL OR length(btrim(p_body)) NOT BETWEEN 1 AND 1000 THEN
        RAISE EXCEPTION 'Message must contain between 1 and 1000 characters';
    END IF;

    IF p_scheduled_at IS NULL THEN
        RAISE EXCEPTION 'A send date and time are required';
    END IF;

    IF p_scheduled_at <= now() THEN
        RAISE EXCEPTION 'The send date and time must be in the future';
    END IF;

    IF p_route_id IS NULL OR NOT EXISTS (
        SELECT 1
        FROM public.routes AS route
        WHERE route.route_id = p_route_id
          AND route.is_active IS TRUE
    ) THEN
        RAISE EXCEPTION 'Select an active route';
    END IF;

    IF p_shop_ids IS NULL OR cardinality(p_shop_ids) = 0 THEN
        RAISE EXCEPTION 'Select at least one active shop';
    END IF;

    SELECT count(DISTINCT requested.shop_id)
    INTO v_requested_shop_count
    FROM unnest(p_shop_ids) AS requested(shop_id);

    SELECT count(DISTINCT requested.shop_id)
    INTO v_eligible_shop_count
    FROM unnest(p_shop_ids) AS requested(shop_id)
    JOIN public.route_shop_links AS link
      ON link.route_id = p_route_id
     AND link.shop_id = requested.shop_id
    JOIN public.shops AS shop
      ON shop.shop_id = link.shop_id
     AND shop.is_active IS TRUE;

    IF v_requested_shop_count <> cardinality(p_shop_ids)
       OR v_eligible_shop_count <> v_requested_shop_count THEN
        RAISE EXCEPTION
            'Every selected shop must be active and linked to the selected route';
    END IF;

    INSERT INTO public.notification_campaigns (
        created_by,
        campaign_type,
        title,
        body,
        route_id,
        scheduled_at
    )
    VALUES (
        auth.uid(),
        p_campaign_type,
        btrim(p_title),
        btrim(p_body),
        p_route_id,
        p_scheduled_at
    )
    RETURNING campaign_id INTO v_campaign_id;

    INSERT INTO public.notification_campaign_shops (campaign_id, shop_id)
    SELECT v_campaign_id, requested.shop_id
    FROM (
        SELECT DISTINCT unnest(p_shop_ids) AS shop_id
    ) AS requested;

    RETURN v_campaign_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.create_notification_campaign(
    text, text, text, uuid, uuid[], timestamptz
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_notification_campaign(
    text, text, text, uuid, uuid[], timestamptz
) TO authenticated;

CREATE OR REPLACE FUNCTION public.claim_due_notification_campaigns(
    p_limit integer DEFAULT 10
)
RETURNS TABLE (
    campaign_id uuid,
    title text,
    body text,
    campaign_type text,
    route_id uuid
)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    RETURN QUERY
    WITH candidates AS (
        SELECT campaign.campaign_id
        FROM public.notification_campaigns AS campaign
        WHERE (
            campaign.status = 'scheduled'
            AND campaign.scheduled_at <= now()
        ) OR (
            campaign.status = 'processing'
            AND (
                campaign.locked_at IS NULL
                OR campaign.locked_at < now() - interval '5 minutes'
            )
        )
        ORDER BY campaign.scheduled_at
        FOR UPDATE SKIP LOCKED
        LIMIT LEAST(GREATEST(COALESCE(p_limit, 10), 1), 50)
    )
    UPDATE public.notification_campaigns AS campaign
    SET status = 'processing',
        attempt_count = campaign.attempt_count + 1,
        started_at = COALESCE(campaign.started_at, now()),
        locked_at = now(),
        last_error = NULL
    FROM candidates
    WHERE campaign.campaign_id = candidates.campaign_id
    RETURNING
        campaign.campaign_id,
        campaign.title,
        campaign.body,
        campaign.campaign_type,
        campaign.route_id;
END;
$function$;

REVOKE ALL ON FUNCTION public.claim_due_notification_campaigns(integer)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_due_notification_campaigns(integer)
    TO service_role;

CREATE OR REPLACE FUNCTION public.cancel_notification_campaign(
    p_campaign_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM public.users AS u
        JOIN public.rbac_roles AS r ON r.role_id = u.role_id
        WHERE u.user_id = auth.uid()
          AND u.is_active
          AND r.role_name IN ('admin', 'manager')
    ) THEN
        RAISE EXCEPTION 'Only active admins and managers can cancel campaigns';
    END IF;

    UPDATE public.notification_campaigns
    SET status = 'cancelled',
        completed_at = now(),
        locked_at = NULL
    WHERE campaign_id = p_campaign_id
      AND status = 'scheduled';

    RETURN FOUND;
END;
$function$;

REVOKE ALL ON FUNCTION public.cancel_notification_campaign(uuid)
    FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_notification_campaign(uuid)
    TO authenticated;

COMMIT;
