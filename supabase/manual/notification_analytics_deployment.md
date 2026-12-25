# Notification analytics deployment

## Supabase dashboard

1. Save the current definition of `process-purchase-order-notifications` and confirm the Dec 22 schema still matches the project. Use a staging project for the first rollout if available.
2. In SQL Editor, run `notification_analytics_and_po_delivery_tracking.sql`. It adds a private PO delivery table, an outbox timestamp, and reporting functions. It leaves retailer inbox functions, tables, policies and triggers unchanged.
3. For a large `user_notifications` table, run `notification_analytics_index.sql` separately. It creates an index concurrently. This step is optional for correctness.
4. Update the existing `process-purchase-order-notifications` Edge Function from `supabase/functions/process-purchase-order-notifications/index.ts`. Keep its existing JWT verification setting and secrets, including `PURCHASE_ORDER_WEBHOOK_SECRET` and `FIREBASE_SERVICE_ACCOUNT_JSON`. Keep the existing webhook URL and header configuration.
5. Check the existing Supabase Cron jobs for a recurring invocation of the PO function. The database insert webhook starts processing, but pending retries need another invocation. If there is no retry job, create a Cron job in the dashboard to invoke the same function periodically using the existing `x-purchase-order-secret` header and the existing secret value. Do not create a second job if one already exists.
6. Deploy the updated operations app. Open **Notification Analytics** as an active admin or manager. The overview uses creation dates in the selected range. Tap campaign, PO and coverage rows for details.

No retailer app release or campaign Edge Function deployment is required. The checked-in campaign source was aligned with the supplied live copy for future deployments. The reporting functions return no raw device tokens.

## Reading the results

FCM acceptance means the send request succeeded. Read timestamps come from the existing app inbox behavior. Campaign counts are device records, so a user with multiple devices may appear more than once. Coverage describes current registrations. Historical campaign shop membership is not recorded per device.

PO events created before the updated function may have no device snapshot. Their event and inbox history remains available. A PO with no registered devices can remain pending until a device is registered and the worker runs again. Per-device retry counts and FCM message names are recorded for new snapshots.

## Rollback

The SQL additions can remain in place if the operations app or PO function is rolled back. The previous PO function is in `process-purchase-order-notifications edge function.txt`. Before reverting the sender, inspect pending events with partial sends because the old sender can resend to devices already accepted by the new sender. Do not drop the new table while the updated function is running.
