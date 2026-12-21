-- Run this manually in the Supabase SQL Editor before using the updated app.
-- Saves the complete shop sequence for a route in one transaction.
CREATE OR REPLACE FUNCTION public.save_route_shop_link_order(
  p_route_id uuid,
  p_link_ids uuid[]
)
RETURNS void
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_submitted_count integer;
BEGIN
  IF p_route_id IS NULL OR p_link_ids IS NULL THEN
    RAISE EXCEPTION 'Route ID and ordered link IDs are required';
  END IF;

  -- Serialize saves for this route, including when two users reorder at once.
  PERFORM pg_catalog.pg_advisory_xact_lock(
    pg_catalog.hashtextextended(p_route_id::text, 0)
  );

  -- Lock the route's links before applying the submitted visible sequence.
  PERFORM rsl.link_id
  FROM public.route_shop_links AS rsl
  WHERE rsl.route_id = p_route_id
  ORDER BY rsl.link_id
  FOR UPDATE;

  v_submitted_count := pg_catalog.cardinality(p_link_ids);
  IF v_submitted_count = 0 THEN
    RAISE EXCEPTION 'No shop links found for route %', p_route_id;
  END IF;

  IF EXISTS (
       SELECT 1
       FROM pg_catalog.unnest(p_link_ids) AS supplied(link_id)
       WHERE supplied.link_id IS NULL
     )
     OR (SELECT count(DISTINCT supplied.link_id)
         FROM pg_catalog.unnest(p_link_ids) AS supplied(link_id))
        <> v_submitted_count
     OR EXISTS (
       SELECT 1
       FROM pg_catalog.unnest(p_link_ids) AS supplied(link_id)
       LEFT JOIN public.route_shop_links AS rsl
         ON rsl.link_id = supplied.link_id
        AND rsl.route_id = p_route_id
       WHERE rsl.link_id IS NULL
     ) THEN
    RAISE EXCEPTION 'Submitted order must contain distinct links from route % only',
      p_route_id;
  END IF;

  -- The view used by the app hides inactive shops. Keep those links after the
  -- submitted active links, preserving their existing relative order.
  WITH submitted AS (
    SELECT ordered.link_id, ordered.ordinality AS position_no
    FROM pg_catalog.unnest(p_link_ids) WITH ORDINALITY
         AS ordered(link_id, ordinality)
  ), hidden AS (
    SELECT rsl.link_id,
           v_submitted_count + row_number() OVER (
             ORDER BY rsl.visit_order NULLS LAST, rsl.link_id
           ) AS position_no
    FROM public.route_shop_links AS rsl
    WHERE rsl.route_id = p_route_id
      AND NOT EXISTS (
        SELECT 1 FROM submitted WHERE submitted.link_id = rsl.link_id
      )
  ), complete_order AS (
    SELECT link_id, position_no FROM submitted
    UNION ALL
    SELECT link_id, position_no FROM hidden
  )
  UPDATE public.route_shop_links AS rsl
  SET visit_order = complete_order.position_no::integer
  FROM complete_order
  WHERE rsl.route_id = p_route_id
    AND rsl.link_id = complete_order.link_id;
END;
$$;

REVOKE ALL ON FUNCTION public.save_route_shop_link_order(uuid, uuid[]) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.save_route_shop_link_order(uuid, uuid[]) TO authenticated;
GRANT EXECUTE ON FUNCTION public.save_route_shop_link_order(uuid, uuid[]) TO service_role;
