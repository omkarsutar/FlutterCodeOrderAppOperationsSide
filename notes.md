Failed to run sql query: ERROR:  42P16: cannot change name of view column "shop_landmark" to "short_shop_location_url"
HINT:  Use ALTER VIEW ... RENAME COLUMN ... to change name of view column instead.


ALTER TABLE public.shops
ADD COLUMN IF NOT EXISTS short_shop_location_url text;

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
   s.short_shop_location_url,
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




DROP INDEX IF EXISTS public.uq_shops_name_lower;

CREATE UNIQUE INDEX IF NOT EXISTS uq_shops_route_name_lower
  ON public.shops (
    COALESCE(shops_primary_route, '00000000-0000-0000-0000-000000000000'::uuid),
    lower(btrim(shop_name))
  );

CREATE UNIQUE INDEX IF NOT EXISTS uq_rbac_roles_name_lower
  ON public.rbac_roles (lower(btrim(role_name)));

CREATE UNIQUE INDEX IF NOT EXISTS uq_rbac_modules_name_lower
  ON public.rbac_modules (lower(btrim(module_name)));

CREATE UNIQUE INDEX IF NOT EXISTS uq_routes_name_lower
  ON public.routes (lower(btrim(route_name)));

CREATE UNIQUE INDEX IF NOT EXISTS uq_product_name_lower
  ON public.product (lower(btrim(product_name)));















E:\Omkar Github projects\FlutterCodeOrderAppOperationsSide\backupSchemasOfsupaDbOrderApp01On18Dec2026 here is the latest supabase schema for your reference.  On Users page if role of user is retailer and "Retailer Shop Link" is available for the user then on the tile also show his shop name with a button after clicking it will navigate to "View Shop" page like it is working on purchase order tile just after opening provide back button such that it will navigate back to this Users page. And on "Retailer Shop Links" page provide same icons/buttons to open the "View Shop" page. and for user provide icon if clicked it should open Users page where it should scroll to and focus the tile of the user and can navigate back to this  "Retailer Shop Links" page. do this without breaking current working.





ok i built and run the retailer app. when app and screen was closed on getting notification the notification appeared in tray but no count displayed on app icon. 

when i was already in the app and notification got in notification tray, then inside app notification bell count was not appeared and in notification page also it did not appear. but when i pulled down to refresh the page data the notification page got the new notification. but by pulling and refreshing data on any page bell count did not appeared. the bell count appeared only when i closed and reopend the app.


then when i clicked the bell count it navigated to notifications page then i clicked the new notification tile. on tapping the tile the notification grayed out as expected. the bell count get vanished but from the notification tray of the mobile screen the notification did not disappeared.

also after tapping the notification tile from notification page if the notification type is "Delivery remainder" then it should navigate to products page to add items to cart.

how to solve these errors and on which tables should i enable realtime in supabase.