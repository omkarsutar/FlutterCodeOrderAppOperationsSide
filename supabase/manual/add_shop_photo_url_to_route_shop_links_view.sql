-- Run this in the Supabase SQL Editor so Route Shop Links can display each
-- shop's photo from the existing view.
CREATE OR REPLACE VIEW public.view_route_shop_links
WITH (security_invoker = 'true') AS
SELECT
  l.link_id,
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
  public.shop_has_retailer_fcm_token(s.shop_id) AS has_fcm_token,
  s.shop_photo_url
FROM public.route_shop_links AS l
LEFT JOIN public.routes AS r ON l.route_id = r.route_id
LEFT JOIN public.shops AS s ON l.shop_id = s.shop_id
LEFT JOIN public.routes AS sr ON s.shops_primary_route = sr.route_id
WHERE s.is_active = true
  AND (r.is_active = true OR r.is_active IS NULL)
  AND (sr.is_active = true OR sr.is_active IS NULL);
