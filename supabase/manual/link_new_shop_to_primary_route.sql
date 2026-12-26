-- Run in Supabase SQL Editor after the Guest route trigger was installed.
-- New shops with a primary route are linked to that route.
BEGIN;

CREATE OR REPLACE FUNCTION public.link_new_shop_to_primary_route()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
BEGIN
  IF NEW.shops_primary_route IS NULL THEN
    RETURN NEW;
  END IF;

  INSERT INTO public.route_shop_links (route_id, shop_id)
  VALUES (NEW.shops_primary_route, NEW.shop_id)
  ON CONFLICT (route_id, shop_id) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.link_new_shop_to_primary_route() FROM PUBLIC;

DROP TRIGGER IF EXISTS link_new_shop_to_guest_route ON public.shops;
DROP TRIGGER IF EXISTS link_new_shop_to_primary_route ON public.shops;
CREATE TRIGGER link_new_shop_to_primary_route
AFTER INSERT ON public.shops
FOR EACH ROW
EXECUTE FUNCTION public.link_new_shop_to_primary_route();

COMMIT;
