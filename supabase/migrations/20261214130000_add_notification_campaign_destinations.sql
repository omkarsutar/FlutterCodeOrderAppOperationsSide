BEGIN;

ALTER TABLE public.notification_campaigns
    ADD COLUMN IF NOT EXISTS destination_type text NOT NULL DEFAULT 'default',
    ADD COLUMN IF NOT EXISTS destination_value text;

DO $migration$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'notification_campaigns_destination_type_check'
          AND conrelid = 'public.notification_campaigns'::regclass
    ) THEN
        ALTER TABLE public.notification_campaigns
            ADD CONSTRAINT notification_campaigns_destination_type_check
            CHECK (
                destination_type IN (
                    'default',
                    'products',
                    'category',
                    'product',
                    'notification_history'
                )
            );
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM pg_constraint
        WHERE conname = 'notification_campaigns_destination_value_check'
          AND conrelid = 'public.notification_campaigns'::regclass
    ) THEN
        ALTER TABLE public.notification_campaigns
            ADD CONSTRAINT notification_campaigns_destination_value_check
            CHECK (
                (
                    destination_type IN ('category', 'product')
                    AND NULLIF(btrim(destination_value), '') IS NOT NULL
                )
                OR (
                    destination_type IN (
                        'default',
                        'products',
                        'notification_history'
                    )
                    AND destination_value IS NULL
                )
            );
    END IF;
END;
$migration$;

DROP FUNCTION public.create_notification_campaign(
    text,
    text,
    text,
    uuid,
    uuid[],
    timestamptz
);

CREATE FUNCTION public.create_notification_campaign(
    p_campaign_type text,
    p_title text,
    p_body text,
    p_route_id uuid,
    p_shop_ids uuid[],
    p_scheduled_at timestamptz,
    p_destination_type text,
    p_destination_value text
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

    IF p_scheduled_at IS NULL OR p_scheduled_at <= now() THEN
        RAISE EXCEPTION 'The send date and time must be in the future';
    END IF;

    IF p_destination_type IS NULL OR p_destination_type NOT IN (
        'default',
        'products',
        'category',
        'product',
        'notification_history'
    ) THEN
        RAISE EXCEPTION 'Unsupported notification destination';
    END IF;

    IF p_destination_type IN ('category', 'product')
       AND NULLIF(btrim(p_destination_value), '') IS NULL THEN
        RAISE EXCEPTION 'Select a category or product destination';
    END IF;

    IF p_destination_type = 'category'
       AND NOT EXISTS (
           SELECT 1
           FROM public.product AS product
           WHERE product.product_type = btrim(p_destination_value)
             AND product.is_active IS TRUE
             AND product.is_available IS TRUE
       ) THEN
        RAISE EXCEPTION 'Select a category with available products';
    END IF;

    IF p_destination_type = 'product'
       AND NOT EXISTS (
           SELECT 1
           FROM public.product AS product
           WHERE product.product_id::text = btrim(p_destination_value)
             AND product.is_active IS TRUE
             AND product.is_available IS TRUE
       ) THEN
        RAISE EXCEPTION 'Select an active, available product';
    END IF;

    IF p_destination_type IN (
        'default',
        'products',
        'notification_history'
    ) AND p_destination_value IS NOT NULL THEN
        RAISE EXCEPTION 'This notification destination does not accept a value';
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
        scheduled_at,
        destination_type,
        destination_value
    )
    VALUES (
        auth.uid(),
        p_campaign_type,
        btrim(p_title),
        btrim(p_body),
        p_route_id,
        p_scheduled_at,
        p_destination_type,
        CASE
            WHEN p_destination_type IN ('category', 'product')
            THEN btrim(p_destination_value)
            ELSE NULL
        END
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
    text,
    text,
    text,
    uuid,
    uuid[],
    timestamptz,
    text,
    text
) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_notification_campaign(
    text,
    text,
    text,
    uuid,
    uuid[],
    timestamptz,
    text,
    text
) TO authenticated;

DROP FUNCTION public.claim_due_notification_campaigns(integer);

CREATE FUNCTION public.claim_due_notification_campaigns(
    p_limit integer DEFAULT 10
)
RETURNS TABLE (
    campaign_id uuid,
    title text,
    body text,
    campaign_type text,
    route_id uuid,
    destination_type text,
    destination_value text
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
        campaign.route_id,
        campaign.destination_type,
        campaign.destination_value;
END;
$function$;

REVOKE ALL ON FUNCTION public.claim_due_notification_campaigns(integer)
    FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_due_notification_campaigns(integer)
    TO service_role;

COMMIT;
