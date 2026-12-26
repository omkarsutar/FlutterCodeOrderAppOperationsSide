-- Run in the Supabase SQL Editor.
-- Links each newly inserted shop to the route named Guest route.
BEGIN;

CREATE OR REPLACE FUNCTION public.link_new_shop_to_guest_route()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = pg_catalog, public
AS $$
DECLARE
  v_route_id uuid;
BEGIN
  BEGIN
    SELECT r.route_id INTO STRICT v_route_id
    FROM public.routes AS r
    WHERE lower(btrim(r.route_name)) = 'guest route';
  EXCEPTION
    WHEN NO_DATA_FOUND THEN
      RAISE EXCEPTION 'Guest route was not found. Create it before adding shops.';
    WHEN TOO_MANY_ROWS THEN
      RAISE EXCEPTION 'Multiple routes are named Guest route. Keep one matching route.';
  END;

  INSERT INTO public.route_shop_links (route_id, shop_id)
  VALUES (v_route_id, NEW.shop_id)
  ON CONFLICT (route_id, shop_id) DO NOTHING;

  RETURN NEW;
END;
$$;

REVOKE ALL ON FUNCTION public.link_new_shop_to_guest_route() FROM PUBLIC;

DROP TRIGGER IF EXISTS link_new_shop_to_guest_route ON public.shops;
CREATE TRIGGER link_new_shop_to_guest_route
AFTER INSERT ON public.shops
FOR EACH ROW
EXECUTE FUNCTION public.link_new_shop_to_guest_route();

COMMIT;

