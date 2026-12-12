BEGIN;

CREATE OR REPLACE FUNCTION public.is_active_app_user()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
    SELECT EXISTS (
        SELECT 1
        FROM public.users AS u
        WHERE u.user_id = auth.uid()
          AND u.is_active IS TRUE
    );
$function$;

CREATE OR REPLACE FUNCTION public.is_active_app_admin_manager()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
    SELECT EXISTS (
        SELECT 1
        FROM public.users AS u
        JOIN public.rbac_roles AS r ON r.role_id = u.role_id
        WHERE u.user_id = auth.uid()
          AND u.is_active IS TRUE
          AND r.is_active IS TRUE
          AND lower(r.role_name) IN ('admin', 'manager')
    );
$function$;

CREATE OR REPLACE FUNCTION public.is_active_app_admin()
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
    SELECT EXISTS (
        SELECT 1
        FROM public.users AS u
        JOIN public.rbac_roles AS r ON r.role_id = u.role_id
        WHERE u.user_id = auth.uid()
          AND u.is_active IS TRUE
          AND r.is_active IS TRUE
          AND lower(r.role_name) = 'admin'
    );
$function$;

CREATE OR REPLACE FUNCTION public.guard_user_access_changes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
DECLARE
    v_is_admin BOOLEAN;
    v_active_admin_count INTEGER;
BEGIN
    IF auth.role() = 'service_role' OR session_user = 'postgres' THEN
        RETURN NEW;
    END IF;

    v_is_admin := public.is_active_app_admin();
    IF NOT v_is_admin THEN
        RAISE EXCEPTION 'Only an active admin can change account status or role';
    END IF;

    IF NEW.user_id = auth.uid() THEN
        RAISE EXCEPTION 'Admins cannot change their own account status or role';
    END IF;

    IF OLD.is_active IS TRUE
       AND NEW.is_active IS FALSE
       AND lower(COALESCE((
           SELECT r.role_name
           FROM public.rbac_roles AS r
           WHERE r.role_id = OLD.role_id
       ), '')) = 'admin' THEN
        SELECT count(*)
        INTO v_active_admin_count
        FROM public.users AS u
        JOIN public.rbac_roles AS r ON r.role_id = u.role_id
        WHERE u.is_active IS TRUE
          AND r.is_active IS TRUE
          AND lower(r.role_name) = 'admin';

        IF v_active_admin_count <= 1 THEN
            RAISE EXCEPTION 'The last active admin account cannot be deactivated';
        END IF;
    END IF;

    RETURN NEW;
END;
$function$;

CREATE OR REPLACE FUNCTION public.cleanup_deactivated_user_access()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    DELETE FROM public.user_device_tokens
    WHERE user_id = NEW.user_id;

    DELETE FROM auth.sessions
    WHERE user_id = NEW.user_id;

    RETURN NEW;
END;
$function$;

DROP TRIGGER IF EXISTS users_guard_access_changes ON public.users;
CREATE TRIGGER users_guard_access_changes
BEFORE UPDATE OF is_active, role_id
ON public.users
FOR EACH ROW
WHEN (
    OLD.is_active IS DISTINCT FROM NEW.is_active
    OR OLD.role_id IS DISTINCT FROM NEW.role_id
)
EXECUTE FUNCTION public.guard_user_access_changes();

DROP TRIGGER IF EXISTS users_cleanup_deactivated_access ON public.users;
CREATE TRIGGER users_cleanup_deactivated_access
AFTER UPDATE OF is_active
ON public.users
FOR EACH ROW
WHEN (OLD.is_active IS TRUE AND NEW.is_active IS FALSE)
EXECUTE FUNCTION public.cleanup_deactivated_user_access();

DO $$
DECLARE
    v_table TEXT;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'po_collections',
        'po_item',
        'product',
        'purchase_order',
        'retailer_shop_link',
        'route_shop_links',
        'routes',
        'shops',
        'tbl_notes'
    ]
    LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', v_table);
        EXECUTE format(
            'DROP POLICY IF EXISTS "Active account access gate" ON public.%I',
            v_table
        );
        EXECUTE format(
            'CREATE POLICY "Active account access gate" ON public.%I '
            'AS RESTRICTIVE FOR ALL TO authenticated '
            'USING (public.is_active_app_user()) '
            'WITH CHECK (public.is_active_app_user())',
            v_table
        );
        EXECUTE format(
            'DROP POLICY IF EXISTS "Active users access app data" ON public.%I',
            v_table
        );
        IF NOT EXISTS (
            SELECT 1
            FROM pg_policies
            WHERE schemaname = 'public'
              AND tablename = v_table
              AND permissive = 'PERMISSIVE'
              AND (
                  'authenticated' = ANY (roles)
                  OR 'public' = ANY (roles)
              )
        ) THEN
            EXECUTE format(
                'CREATE POLICY "Active users access app data" ON public.%I '
                'FOR ALL TO authenticated '
                'USING (public.is_active_app_user()) '
                'WITH CHECK (public.is_active_app_user())',
                v_table
            );
        END IF;
        EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon', v_table);
    END LOOP;
END;
$$;

ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.users FROM PUBLIC, anon;
GRANT SELECT, INSERT, UPDATE, DELETE ON TABLE public.users TO authenticated;

DO $$
DECLARE
    v_policy TEXT;
BEGIN
    FOR v_policy IN
        SELECT policyname
        FROM pg_policies
        WHERE schemaname = 'public'
          AND tablename = 'users'
    LOOP
        EXECUTE format('DROP POLICY %I ON public.users', v_policy);
    END LOOP;
END;
$$;

CREATE POLICY "Users read own or admins read all users"
    ON public.users
    FOR SELECT
    TO authenticated
    USING (
        user_id = auth.uid()
        OR public.is_active_app_admin_manager()
    );

CREATE POLICY "Active users update own or admins update users"
    ON public.users
    FOR UPDATE
    TO authenticated
    USING (
        (user_id = auth.uid() AND public.is_active_app_user())
        OR public.is_active_app_admin()
    )
    WITH CHECK (
        user_id = auth.uid()
        OR public.is_active_app_admin()
    );

CREATE POLICY "Admins insert users"
    ON public.users
    FOR INSERT
    TO authenticated
    WITH CHECK (public.is_active_app_admin());

CREATE POLICY "Admins delete other users"
    ON public.users
    FOR DELETE
    TO authenticated
    USING (
        public.is_active_app_admin()
        AND user_id <> auth.uid()
    );

DO $$
DECLARE
    v_table TEXT;
BEGIN
    FOREACH v_table IN ARRAY ARRAY[
        'rbac_modules',
        'rbac_permissions',
        'rbac_roles'
    ]
    LOOP
        EXECUTE format('ALTER TABLE public.%I ENABLE ROW LEVEL SECURITY', v_table);
        EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon', v_table);
        EXECUTE format(
            'DROP POLICY IF EXISTS "Active users read RBAC" ON public.%I',
            v_table
        );
        EXECUTE format(
            'CREATE POLICY "Active users read RBAC" ON public.%I '
            'FOR SELECT TO authenticated '
            'USING (public.is_active_app_user())',
            v_table
        );
        EXECUTE format(
            'DROP POLICY IF EXISTS "Admins manage RBAC" ON public.%I',
            v_table
        );
        EXECUTE format(
            'DROP POLICY IF EXISTS "Active account access gate" ON public.%I',
            v_table
        );
        EXECUTE format(
            'CREATE POLICY "Active account access gate" ON public.%I '
            'AS RESTRICTIVE FOR ALL TO authenticated '
            'USING (public.is_active_app_user()) '
            'WITH CHECK (public.is_active_app_user())',
            v_table
        );
        EXECUTE format(
            'CREATE POLICY "Admins manage RBAC" ON public.%I '
            'FOR ALL TO authenticated '
            'USING (public.is_active_app_admin()) '
            'WITH CHECK (public.is_active_app_admin())',
            v_table
        );
    END LOOP;
END;
$$;

ALTER TABLE public.user_device_tokens ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Users manage their own device tokens"
    ON public.user_device_tokens;
DROP POLICY IF EXISTS "Active account access gate"
    ON public.user_device_tokens;
DROP POLICY IF EXISTS "Active users manage their own device tokens"
    ON public.user_device_tokens;
CREATE POLICY "Active account access gate"
    ON public.user_device_tokens
    AS RESTRICTIVE
    FOR ALL
    TO authenticated
    USING (
        user_id = auth.uid()
        AND public.is_active_app_user()
    )
    WITH CHECK (
        user_id = auth.uid()
        AND public.is_active_app_user()
    );
CREATE POLICY "Active users manage their own device tokens"
    ON public.user_device_tokens
    FOR ALL
    TO authenticated
    USING (
        user_id = auth.uid()
        AND public.is_active_app_user()
    )
    WITH CHECK (
        user_id = auth.uid()
        AND public.is_active_app_user()
    );

ALTER TABLE public.user_notifications ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Active account access gate"
    ON public.user_notifications;
CREATE POLICY "Active account access gate"
    ON public.user_notifications
    AS RESTRICTIVE
    FOR ALL
    TO authenticated
    USING (
        user_id = auth.uid()
        AND public.is_active_app_user()
    )
    WITH CHECK (
        user_id = auth.uid()
        AND public.is_active_app_user()
    );
DROP POLICY IF EXISTS "Users can read their own notifications"
    ON public.user_notifications;
DROP POLICY IF EXISTS "Active users can read their own notifications"
    ON public.user_notifications;
CREATE POLICY "Active users can read their own notifications"
    ON public.user_notifications
    FOR SELECT
    TO authenticated
    USING (
        user_id = auth.uid()
        AND public.is_active_app_user()
    );
DROP POLICY IF EXISTS "Users can mark their own notifications as read"
    ON public.user_notifications;
DROP POLICY IF EXISTS "Active users can mark their own notifications as read"
    ON public.user_notifications;
CREATE POLICY "Active users can mark their own notifications as read"
    ON public.user_notifications
    FOR UPDATE
    TO authenticated
    USING (
        user_id = auth.uid()
        AND public.is_active_app_user()
    )
    WITH CHECK (
        user_id = auth.uid()
        AND public.is_active_app_user()
    );

ALTER TABLE public.retailer_notification_events ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Active account access gate"
    ON public.retailer_notification_events;
CREATE POLICY "Active account access gate"
    ON public.retailer_notification_events
    AS RESTRICTIVE
    FOR ALL
    TO authenticated
    USING (
        user_id = auth.uid()
        AND public.is_active_app_user()
    )
    WITH CHECK (
        user_id = auth.uid()
        AND public.is_active_app_user()
    );
DROP POLICY IF EXISTS "Retailers can read their notification events"
    ON public.retailer_notification_events;
DROP POLICY IF EXISTS "Active retailers can read their notification events"
    ON public.retailer_notification_events;
CREATE POLICY "Active retailers can read their notification events"
    ON public.retailer_notification_events
    FOR SELECT
    TO authenticated
    USING (
        user_id = auth.uid()
        AND public.is_active_app_user()
    );

REVOKE ALL ON TABLE public.notification_campaigns FROM PUBLIC, anon;
REVOKE ALL ON TABLE public.notification_campaign_shops FROM PUBLIC, anon;
DROP POLICY IF EXISTS "Active account access gate"
    ON public.notification_campaigns;
CREATE POLICY "Active account access gate"
    ON public.notification_campaigns
    AS RESTRICTIVE
    FOR ALL
    TO authenticated
    USING (public.is_active_app_user())
    WITH CHECK (public.is_active_app_user());
DROP POLICY IF EXISTS "Active account access gate"
    ON public.notification_campaign_shops;
CREATE POLICY "Active account access gate"
    ON public.notification_campaign_shops
    AS RESTRICTIVE
    FOR ALL
    TO authenticated
    USING (public.is_active_app_user())
    WITH CHECK (public.is_active_app_user());
DROP POLICY IF EXISTS "Campaign managers can read notification campaigns"
    ON public.notification_campaigns;
DROP POLICY IF EXISTS "Active campaign managers can read notification campaigns"
    ON public.notification_campaigns;
CREATE POLICY "Active campaign managers can read notification campaigns"
    ON public.notification_campaigns
    FOR SELECT
    TO authenticated
    USING (public.is_active_app_admin_manager());
DROP POLICY IF EXISTS "Campaign managers can read campaign shops"
    ON public.notification_campaign_shops;
DROP POLICY IF EXISTS "Active campaign managers can read campaign shops"
    ON public.notification_campaign_shops;
CREATE POLICY "Active campaign managers can read campaign shops"
    ON public.notification_campaign_shops
    FOR SELECT
    TO authenticated
    USING (public.is_active_app_admin_manager());

REVOKE ALL ON TABLE public.notification_campaign_deliveries
    FROM PUBLIC, anon, authenticated;
REVOKE ALL ON TABLE public.purchase_order_notification_outbox
    FROM PUBLIC, anon, authenticated;

DO $$
DECLARE
    v_view TEXT;
BEGIN
    FOREACH v_view IN ARRAY ARRAY[
        'view_po_collections',
        'view_po_items',
        'view_purchase_orders',
        'view_rbac_permissions',
        'view_retailer_shop_link',
        'view_route_shop_links',
        'view_shop_dropdown',
        'view_shops',
        'view_users'
    ]
    LOOP
        EXECUTE format(
            'ALTER VIEW public.%I SET (security_invoker = true)',
            v_view
        );
        EXECUTE format('REVOKE ALL ON TABLE public.%I FROM PUBLIC, anon', v_view);
        EXECUTE format('GRANT SELECT ON TABLE public.%I TO authenticated', v_view);
    END LOOP;
END;
$$;

REVOKE ALL ON TABLE public.view_products FROM PUBLIC;
GRANT SELECT ON TABLE public.view_products TO anon, authenticated;

DO $$
BEGIN
    IF NOT EXISTS (
        SELECT 1
        FROM pg_publication_tables
        WHERE pubname = 'supabase_realtime'
          AND schemaname = 'public'
          AND tablename = 'users'
    ) THEN
        ALTER PUBLICATION supabase_realtime ADD TABLE public.users;
    END IF;
END;
$$;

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
      AND public.is_active_app_user()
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
      AND delivery.read_at IS NULL
      AND public.is_active_app_user();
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
    IF auth.uid() IS NULL OR NOT public.is_active_app_user() THEN
        RAISE EXCEPTION 'An active authenticated account is required';
    END IF;

    UPDATE public.notification_campaign_deliveries
    SET read_at = COALESCE(read_at, now())
    WHERE delivery_id = p_delivery_id
      AND user_id = auth.uid()
      AND status = 'sent';

    RETURN FOUND;
END;
$function$;

CREATE OR REPLACE FUNCTION public.mark_retailer_campaign_notification_read(
    p_campaign_id uuid
)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $function$
BEGIN
    IF auth.uid() IS NULL OR NOT public.is_active_app_user() THEN
        RAISE EXCEPTION 'An active authenticated account is required';
    END IF;

    UPDATE public.notification_campaign_deliveries
    SET read_at = COALESCE(read_at, now())
    WHERE campaign_id = p_campaign_id
      AND user_id = auth.uid()
      AND status = 'sent';

    RETURN FOUND;
END;
$function$;

COMMIT;
