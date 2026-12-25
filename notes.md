You can delete those test campaigns from **Supabase → SQL Editor**.

The date displayed on your Retailer Notifications page is the scheduled time. The queries below use **23 Dec 2026, 9:25 AM India time** as the cutoff.

### 1. Preview the campaigns first

```sql
SELECT campaign_id, title, scheduled_at, status
FROM public.notification_campaigns
WHERE scheduled_at < TIMESTAMPTZ '2026-12-23 09:25:00+05:30'
ORDER BY scheduled_at DESC;
```

Check that every returned campaign is a test notification.

### 2. Delete the verified test campaigns

```sql
DELETE FROM public.notification_campaigns
WHERE scheduled_at < TIMESTAMPTZ '2026-12-23 09:25:00+05:30'
  AND status <> 'processing'
RETURNING campaign_id, title, scheduled_at;
```

This also automatically deletes their associated:

- Campaign shop records
- Device delivery records
- Retailer notification events

**The notifications will disappear from the retailer app’s notification history after it refreshes.** Previously delivered phone notifications cannot be recalled.

Campaigns scheduled exactly at 9:25 AM or later remain intact. Any campaign currently processing is also preserved.