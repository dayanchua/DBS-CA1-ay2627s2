-- ============================================================
-- ST0525 DBS CA1: Admin dashboard - get_sale_order_summary
-- Run AFTER CreateDbTable.sql and SeedData.sql
-- ============================================================

DROP FUNCTION IF EXISTS public.get_sale_order_summary;

-- ============================================================
-- FUNCTION: get_sale_order_summary
-- Joins member, sale_order, sale_order_item and product, then
-- FILTERS, GROUPS/AGGREGATES and SORTS the result - all in one call,
-- in any combination. Every parameter is optional (NULL or '' = no filter).
--
-- Filters
--   p_start_date, p_end_date  order date range (end date inclusive)
--   p_gender                  'M' | 'F'
--   p_product_type            product category, e.g. 'Sports Bottle'
--   p_status                  'COMPLETED' | 'PACKING' | 'CANCELLED'
--   p_age_group               'Under 18' | '18-24' | '25-34' | '35-44' | '45-54' | '55+'
--                             (the member's age on the order date)
--
-- Grouping (p_group_by)
--   'none'       one row per order line (default) - the detailed view
--   'order'      one row per order (order value)
--   'product'    sales volume / revenue per product (top-selling products)
--   'category'   per product category
--   'member'     spending and average order value per member
--   'gender'     per gender
--   'age_group'  total spending per age group
--   'month'      per month (sales trend)
--   'status'     per order status
--   'overall'    a single totals row (used for the dashboard stat cards)
--
-- Sorting (p_sort_by)
--   'order_date'      latest order first (default)
--   'total_amount'    highest spending / revenue first
--   'total_quantity'  most units first
--   'order_count'     most orders first
--   'avg_order_value' highest average order value first
--   'customer_name'   A-Z (grouped views: by group label)
--   'status'          A-Z (grouped views: by group label)
--   'group_label'     A-Z by the group label
--
-- p_limit   return only the first N rows (e.g. top 5 products)
--
-- In grouped views the per-line columns that don't apply are NULL;
-- columns that describe the group (e.g. category when grouping by
-- product) are filled in.
--
-- Examples
--   SELECT * FROM get_sale_order_summary();                         -- every order line, latest first
--   SELECT * FROM get_sale_order_summary('2025-01-01','2025-01-31', p_gender => 'F');
--   SELECT * FROM get_sale_order_summary(p_status => 'COMPLETED',
--            p_group_by => 'product', p_sort_by => 'total_quantity', p_limit => 5);  -- top 5 sellers
--   SELECT * FROM get_sale_order_summary(p_group_by => 'age_group', p_sort_by => 'total_amount');
-- ============================================================
CREATE OR REPLACE FUNCTION public.get_sale_order_summary(
    p_start_date    DATE    DEFAULT NULL,
    p_end_date      DATE    DEFAULT NULL,
    p_gender        TEXT    DEFAULT NULL,
    p_product_type  TEXT    DEFAULT NULL,
    p_status        TEXT    DEFAULT NULL,
    p_age_group     TEXT    DEFAULT NULL,
    p_group_by      TEXT    DEFAULT 'none',
    p_sort_by       TEXT    DEFAULT 'order_date',
    p_limit         INTEGER DEFAULT NULL
)
RETURNS TABLE (
    group_label      TEXT,       -- what the row represents
    order_id         INTEGER,
    order_date       TIMESTAMP,  -- grouped views: latest order date in the group
    customer_name    VARCHAR,
    gender           CHAR(1),
    age_group        TEXT,
    product_name     VARCHAR,
    category         VARCHAR,
    status           VARCHAR,
    quantity         NUMERIC,    -- grouped views: total units
    unit_price       NUMERIC,
    total_amount     NUMERIC,    -- grouped views: total revenue / spending
    order_count      BIGINT,     -- distinct orders
    customer_count   BIGINT,     -- distinct members
    avg_order_value  NUMERIC     -- total_amount / order_count
)
LANGUAGE plpgsql
STABLE
AS $$
DECLARE
    -- Normalise inputs: trim, treat '' as "not given", fix letter case
    v_gender        TEXT := NULLIF(upper(trim(p_gender)), '');
    v_product_type  TEXT := NULLIF(trim(p_product_type), '');
    v_status        TEXT := NULLIF(upper(trim(p_status)), '');
    v_age_group     TEXT := NULLIF(trim(p_age_group), '');
    v_group_by      TEXT := COALESCE(NULLIF(lower(trim(p_group_by)), ''), 'none');
    v_sort_by       TEXT := COALESCE(NULLIF(lower(trim(p_sort_by)), ''), 'order_date');
BEGIN
    -- ---------- Validation ----------
    IF p_start_date IS NOT NULL AND p_end_date IS NOT NULL AND p_start_date > p_end_date THEN
        RAISE EXCEPTION 'Start date (%) cannot be after end date (%).', p_start_date, p_end_date;
    END IF;
    IF v_gender IS NOT NULL AND v_gender NOT IN ('M', 'F') THEN
        RAISE EXCEPTION 'Invalid gender "%". Use M or F.', p_gender;
    END IF;
    IF v_status IS NOT NULL AND v_status NOT IN ('COMPLETED', 'PACKING', 'CANCELLED') THEN
        RAISE EXCEPTION 'Invalid order status "%". Use COMPLETED, PACKING or CANCELLED.', p_status;
    END IF;
    IF v_age_group IS NOT NULL
       AND v_age_group NOT IN ('Under 18', '18-24', '25-34', '35-44', '45-54', '55+') THEN
        RAISE EXCEPTION 'Invalid age group "%". Use Under 18, 18-24, 25-34, 35-44, 45-54 or 55+.', p_age_group;
    END IF;
    IF v_group_by NOT IN ('none', 'order', 'product', 'category', 'member', 'gender',
                          'age_group', 'month', 'status', 'overall') THEN
        RAISE EXCEPTION 'Invalid group by "%". Use none, order, product, category, member, gender, age_group, month, status or overall.', p_group_by;
    END IF;
    IF v_sort_by NOT IN ('order_date', 'total_amount', 'total_quantity', 'order_count',
                         'avg_order_value', 'customer_name', 'status', 'group_label') THEN
        RAISE EXCEPTION 'Invalid sort by "%". Use order_date, total_amount, total_quantity, order_count, avg_order_value, customer_name, status or group_label.', p_sort_by;
    END IF;
    IF p_limit IS NOT NULL AND p_limit < 1 THEN
        RAISE EXCEPTION 'Limit must be at least 1.';
    END IF;

    -- ---------- Query ----------
    RETURN QUERY
    WITH lines AS (
        -- 1. JOIN the four tables: one row per order line
        SELECT so.id                       AS l_order_id,
               so.order_datetime           AS l_order_date,
               so.status                   AS l_status,
               m.id                        AS l_member_id,
               m.username                  AS l_customer,
               m.gender                    AS l_gender,
               CASE
                   WHEN date_part('year', age(so.order_datetime, m.dob)) < 18 THEN 'Under 18'
                   WHEN date_part('year', age(so.order_datetime, m.dob)) < 25 THEN '18-24'
                   WHEN date_part('year', age(so.order_datetime, m.dob)) < 35 THEN '25-34'
                   WHEN date_part('year', age(so.order_datetime, m.dob)) < 45 THEN '35-44'
                   WHEN date_part('year', age(so.order_datetime, m.dob)) < 55 THEN '45-54'
                   ELSE '55+'
               END                         AS l_age_group,
               p.id                        AS l_product_id,
               p.name                      AS l_product,
               p.product_type              AS l_category,
               soi.quantity                AS l_qty,
               p.unit_price                AS l_price,
               soi.quantity * p.unit_price AS l_amount
          FROM public.sale_order so
          JOIN public.member          m   ON m.id = so.member_id
          JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
          JOIN public.product         p   ON p.id = soi.product_id
         -- 2. FILTER (a NULL parameter switches its filter off)
         WHERE (p_start_date   IS NULL OR so.order_datetime >= p_start_date)
           AND (p_end_date     IS NULL OR so.order_datetime <  p_end_date + 1)  -- whole end day
           AND (v_gender       IS NULL OR m.gender       = v_gender)
           AND (v_product_type IS NULL OR p.product_type = v_product_type)
           AND (v_status       IS NULL OR so.status      = v_status)
    ),
    filtered AS (
        -- Age group is calculated above, so it is filtered here.
        -- Also work out which group each line belongs to.
        SELECT l.*,
               CASE v_group_by
                   WHEN 'order'   THEN l.l_order_id::TEXT
                   WHEN 'product' THEN l.l_product_id::TEXT
                   WHEN 'member'  THEN l.l_member_id::TEXT
                   WHEN 'overall' THEN 'ALL'
                   ELSE NULL       -- other groupings use the label itself
               END AS g_key,
               CASE v_group_by
                   WHEN 'order'     THEN '#' || l.l_order_id
                   WHEN 'product'   THEN l.l_product
                   WHEN 'category'  THEN COALESCE(l.l_category, '(none)')
                   WHEN 'member'    THEN l.l_customer
                   WHEN 'gender'    THEN CASE l.l_gender WHEN 'M' THEN 'Male' WHEN 'F' THEN 'Female' ELSE l.l_gender END
                   WHEN 'age_group' THEN l.l_age_group
                   WHEN 'month'     THEN to_char(l.l_order_date, 'YYYY-MM')
                   WHEN 'status'    THEN l.l_status
                   WHEN 'overall'   THEN 'All filtered orders'
                   ELSE '#' || l.l_order_id            -- 'none'
               END AS g_label
          FROM lines l
         WHERE v_age_group IS NULL OR l.l_age_group = v_age_group
    ),
    result AS (
        -- 3a. Detailed view: one row per order line
        SELECT f.g_label        AS r_label,
               f.l_order_id     AS r_order_id,
               f.l_order_date   AS r_order_date,
               f.l_customer     AS r_customer,
               f.l_gender       AS r_gender,
               f.l_age_group    AS r_age_group,
               f.l_product      AS r_product,
               f.l_category     AS r_category,
               f.l_status       AS r_status,
               f.l_qty          AS r_qty,
               f.l_price        AS r_price,
               f.l_amount       AS r_amount,
               1::BIGINT        AS r_orders,
               1::BIGINT        AS r_customers,
               NULL::NUMERIC    AS r_avg
          FROM filtered f
         WHERE v_group_by = 'none'

        UNION ALL

        -- 3b. Grouped view: AGGREGATE each group
        SELECT f.g_label,
               CASE WHEN v_group_by = 'order' THEN MIN(f.l_order_id) END,
               MAX(f.l_order_date),
               CASE WHEN v_group_by IN ('order', 'member') THEN MIN(f.l_customer) END,
               CASE WHEN v_group_by IN ('order', 'member', 'gender') THEN MIN(f.l_gender) END,
               CASE WHEN v_group_by = 'age_group' THEN MIN(f.l_age_group) END,
               CASE WHEN v_group_by = 'product' THEN MIN(f.l_product) END,
               CASE WHEN v_group_by IN ('product', 'category') THEN MIN(f.l_category) END,
               CASE WHEN v_group_by IN ('order', 'status') THEN MIN(f.l_status) END,
               SUM(f.l_qty),
               CASE WHEN v_group_by = 'product' THEN MIN(f.l_price) END,
               SUM(f.l_amount),
               COUNT(DISTINCT f.l_order_id),
               COUNT(DISTINCT f.l_member_id),
               ROUND(SUM(f.l_amount) / COUNT(DISTINCT f.l_order_id), 2)
          FROM filtered f
         WHERE v_group_by <> 'none'
         GROUP BY f.g_key, f.g_label
    )
    SELECT r.r_label, r.r_order_id, r.r_order_date, r.r_customer, r.r_gender,
           r.r_age_group, r.r_product, r.r_category, r.r_status, r.r_qty,
           r.r_price, r.r_amount, r.r_orders, r.r_customers, r.r_avg
      FROM result r
     -- 4. SORT by the chosen column (only one CASE is non-NULL at a time)
     ORDER BY
           CASE WHEN v_sort_by = 'order_date'      THEN r.r_order_date END DESC NULLS LAST,
           CASE WHEN v_sort_by = 'total_amount'    THEN r.r_amount     END DESC NULLS LAST,
           CASE WHEN v_sort_by = 'total_quantity'  THEN r.r_qty        END DESC NULLS LAST,
           CASE WHEN v_sort_by = 'order_count'     THEN r.r_orders     END DESC NULLS LAST,
           CASE WHEN v_sort_by = 'avg_order_value' THEN r.r_avg        END DESC NULLS LAST,
           CASE WHEN v_sort_by = 'customer_name'   THEN COALESCE(r.r_customer, r.r_label) END ASC,
           CASE WHEN v_sort_by = 'status'          THEN COALESCE(r.r_status, r.r_label)   END ASC,
           CASE WHEN v_sort_by = 'group_label'     THEN r.r_label      END ASC,
           r.r_order_date DESC,  -- tie-breakers
           r.r_order_id DESC,
           r.r_label
     LIMIT p_limit;              -- LIMIT NULL = no limit
END;
$$;
