BEGIN;

CREATE TABLE IF NOT EXISTS public.user_notifications (
    notification_id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
    user_id uuid NOT NULL
        REFERENCES public.users(user_id)
        ON DELETE CASCADE,
    event_id uuid
        REFERENCES public.purchase_order_notification_outbox(event_id)
        ON DELETE SET NULL,
    po_id uuid
        REFERENCES public.purchase_order(po_id)
        ON DELETE SET NULL,
    event_type text NOT NULL
        CHECK (event_type = 'purchase_order_confirmed'),
    title text NOT NULL,
    body text NOT NULL,
    created_at timestamptz NOT NULL DEFAULT now(),
    read_at timestamptz,
    CONSTRAINT user_notifications_user_event_key UNIQUE (user_id, event_id)
);

CREATE INDEX IF NOT EXISTS user_notifications_user_created_at_idx
    ON public.user_notifications (user_id, created_at DESC);

CREATE INDEX IF NOT EXISTS user_notifications_unread_user_idx
    ON public.user_notifications (user_id)
    WHERE read_at IS NULL;

ALTER TABLE public.user_notifications ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Users can read their own notifications"
    ON public.user_notifications;
CREATE POLICY "Users can read their own notifications"
    ON public.user_notifications
    FOR SELECT
    TO authenticated
    USING (auth.uid() = user_id);

DROP POLICY IF EXISTS "Users can mark their own notifications as read"
    ON public.user_notifications;
CREATE POLICY "Users can mark their own notifications as read"
    ON public.user_notifications
    FOR UPDATE
    TO authenticated
    USING (auth.uid() = user_id)
    WITH CHECK (auth.uid() = user_id);

REVOKE ALL ON TABLE public.user_notifications FROM anon, authenticated;
GRANT SELECT ON TABLE public.user_notifications TO authenticated;
GRANT UPDATE (read_at) ON TABLE public.user_notifications TO authenticated;
GRANT ALL ON TABLE public.user_notifications TO service_role;

INSERT INTO public.user_notifications (
    user_id,
    event_id,
    po_id,
    event_type,
    title,
    body,
    created_at
)
SELECT
    u.user_id,
    o.event_id,
    o.po_id,
    o.event_type,
    'New purchase order',
    'A new purchase order is ready to review.',
    o.created_at
FROM public.purchase_order_notification_outbox AS o
JOIN public.users AS u ON true
JOIN public.rbac_roles AS r ON r.role_id = u.role_id
WHERE r.role_name IN ('admin', 'salesperson')
ON CONFLICT (user_id, event_id) DO NOTHING;

COMMIT;
