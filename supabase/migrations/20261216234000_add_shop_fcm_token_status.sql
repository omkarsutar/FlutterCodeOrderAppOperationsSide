-- Security-definer helper to check whether an active retailer linked to a shop has a stored FCM token
CREATE OR REPLACE FUNCTION public.shop_has_retailer_fcm_token(p_shop_id uuid)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path TO ''
AS $$
    SELECT EXISTS (
        SELECT 1
        FROM public.retailer_shop_link AS rsl
        JOIN public.users AS u
          ON u.user_id = rsl.user_id
         AND u.is_active IS TRUE
        JOIN public.rbac_roles AS r
          ON r.role_id = u.role_id
         AND lower(r.role_name) = 'retailer'
        JOIN public.user_device_tokens AS udt
          ON udt.user_id = u.user_id
        WHERE rsl.shop_id = p_shop_id
    );
$$;

REVOKE ALL ON FUNCTION public.shop_has_retailer_fcm_token(uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.shop_has_retailer_fcm_token(uuid) TO authenticated, service_role;

-- Expose has_fcm_token on view_shops
CREATE OR REPLACE VIEW public.view_shops WITH (security_invoker='true') AS
SELECT s.shop_id,
    s.shop_name,
    s.shops_primary_route,
    s.shop_note,
    s.hidden_note,
    s.shop_mobile_1,
    s.shop_mobile_2,
    s.shop_person_name,
    s.is_active,
    s.shop_location_url,
    s.shop_landmark,
    s.shop_address,
    s.shop_photo_id,
    s.shop_photo_url,
    s.shop_lat,
    s.shop_long,
    s.created_at,
    s.updated_at,
    r.route_name AS shops_primary_route_label,
    l.visit_order,
    s.retailer_app_saved,
    public.shop_has_retailer_fcm_token(s.shop_id) AS has_fcm_token
FROM ((public.shops s
    LEFT JOIN public.routes r ON ((s.shops_primary_route = r.route_id)))
    LEFT JOIN public.route_shop_links l ON (((s.shop_id = l.shop_id) AND (s.shops_primary_route = l.route_id))))
WHERE ((s.is_active = true) AND ((r.is_active = true) OR (r.is_active IS NULL)));

-- Expose has_fcm_token on view_route_shop_links for Retailer Notifications filtering
CREATE OR REPLACE VIEW public.view_route_shop_links WITH (security_invoker='true') AS
SELECT l.link_id,
    l.route_id,
    l.shop_id,
    l.visit_order,
    l.created_at,
    l.updated_at,
    r.route_name AS route_id_label,
    s.shop_name AS shop_id_label,
    s.shops_primary_route,
    sr.route_name AS shops_primary_route_label,
    s.retailer_app_saved,
    public.shop_has_retailer_fcm_token(s.shop_id) AS has_fcm_token
FROM (((public.route_shop_links l
    LEFT JOIN public.routes r ON ((l.route_id = r.route_id)))
    LEFT JOIN public.shops s ON ((l.shop_id = s.shop_id)))
    LEFT JOIN public.routes sr ON ((s.shops_primary_route = sr.route_id)))
WHERE ((s.is_active = true) AND ((r.is_active = true) OR (r.is_active IS NULL)) AND ((sr.is_active = true) OR (sr.is_active IS NULL)));

-- Require an active retailer FCM token on the shop when creating notification campaigns
CREATE OR REPLACE FUNCTION public.create_notification_campaign(
    p_campaign_type text,
    p_title text,
    p_body text,
    p_route_id uuid,
    p_shop_ids uuid[],
    p_scheduled_at timestamp with time zone,
    p_destination_type text,
    p_destination_value text
) RETURNS uuid
    LANGUAGE plpgsql SECURITY DEFINER
    SET search_path TO ''
AS $$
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
     AND shop.is_active IS TRUE
     AND public.shop_has_retailer_fcm_token(shop.shop_id) IS TRUE;

    IF v_requested_shop_count <> cardinality(p_shop_ids)
       OR v_eligible_shop_count <> v_requested_shop_count THEN
        RAISE EXCEPTION
            'Every selected shop must be active, have an active retailer device token, and be linked to the selected route';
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
$$;
