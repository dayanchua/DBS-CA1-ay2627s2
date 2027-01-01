--
-- PostgreSQL database dump
--

\restrict WqdL4YY5y55t1R3do5bvjT1fg2VJyFZBCUyOgeMbYG9S2yL7Jl9ncGzpeWJSpX9

-- Dumped from database version 18.6
-- Dumped by pg_dump version 18.6

-- Started on 2027-01-01 14:44:42

SET statement_timeout = 0;
SET lock_timeout = 0;
SET idle_in_transaction_session_timeout = 0;
SET transaction_timeout = 0;
SET client_encoding = 'UTF8';
SET standard_conforming_strings = on;
SELECT pg_catalog.set_config('search_path', '', false);
SET check_function_bodies = false;
SET xmloption = content;
SET client_min_messages = warning;
SET row_security = off;

--
-- TOC entry 250 (class 1255 OID 89722)
-- Name: create_comment(integer, integer, text, integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.create_comment(IN p_member_id integer, IN p_review_id integer, IN p_comment_text text, IN p_parent_comment_id integer DEFAULT NULL::integer, INOUT p_comment_id integer DEFAULT NULL::integer)
    LANGUAGE plpgsql
    AS $$
DECLARE
    -- btrim with E' \t\r\n' strips spaces, tabs AND line breaks
    -- (plain trim() only strips spaces)
    v_comment_text    TEXT := btrim(p_comment_text, E' \t\r\n');
    v_review_author   INTEGER;
    v_parent_review   INTEGER;
    v_parent_author   INTEGER;
    v_parent_deleted  BOOLEAN;
BEGIN
    -- 1. Required IDs
    IF p_member_id IS NULL OR p_review_id IS NULL THEN
        RAISE EXCEPTION 'Member ID and Review ID are required.';
    END IF;

    -- 2. Member must exist
    IF NOT EXISTS (SELECT 1 FROM public.member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member with ID % does not exist.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 3. Review must exist (and note who wrote it)
    SELECT member_id INTO v_review_author
      FROM public.review
     WHERE id = p_review_id;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review with ID % does not exist.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 4. Comment text must not be blank or too long
    IF v_comment_text IS NULL OR v_comment_text = '' THEN
        RAISE EXCEPTION 'Comment text cannot be empty.';
    END IF;
    IF char_length(v_comment_text) > 500 THEN
        RAISE EXCEPTION 'Comment text cannot exceed 500 characters (currently %).',
            char_length(v_comment_text);
    END IF;

    IF p_parent_comment_id IS NULL THEN
        -- 5a. Top-level comment: not allowed for the review author
        IF p_member_id = v_review_author THEN
            RAISE EXCEPTION 'You cannot post a top-level comment on your own review. You may reply to comments from other members instead.'
                USING ERRCODE = 'insufficient_privilege';
        END IF;
    ELSE
        -- 5b. Reply: the parent comment must exist ...
        SELECT review_id, member_id, is_deleted
          INTO v_parent_review, v_parent_author, v_parent_deleted
          FROM public.comment
         WHERE id = p_parent_comment_id;

        IF NOT FOUND THEN
            RAISE EXCEPTION 'The comment you are replying to (ID %) does not exist.', p_parent_comment_id
                USING ERRCODE = 'no_data_found';
        END IF;

        -- ... be on the same review (fk_comment_parent is the backstop) ...
        IF v_parent_review <> p_review_id THEN
            RAISE EXCEPTION 'Comment % belongs to a different review. A reply must be on the same review as the comment it replies to.',
                p_parent_comment_id;
        END IF;

        -- ... not be deleted ...
        IF v_parent_deleted THEN
            RAISE EXCEPTION 'You cannot reply to a comment that has been deleted.';
        END IF;

        -- ... and the review author may only reply to OTHER members' comments
        IF p_member_id = v_review_author AND v_parent_author = v_review_author THEN
            RAISE EXCEPTION 'As the author of this review, you can only reply to comments made by other members.'
                USING ERRCODE = 'insufficient_privilege';
        END IF;
    END IF;

    -- 6. All checks passed: create the comment
    INSERT INTO public.comment (review_id, member_id, parent_comment_id, comment_text)
    VALUES (p_review_id, p_member_id, p_parent_comment_id, v_comment_text)
    RETURNING id INTO p_comment_id;
END;
$$;


--
-- TOC entry 246 (class 1255 OID 89717)
-- Name: create_review(integer, integer, integer, text, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.create_review(IN p_member_id integer, IN p_product_id integer, IN p_rating integer, IN p_review_text text, INOUT p_review_id integer DEFAULT NULL::integer)
    LANGUAGE plpgsql
    AS $$
DECLARE
    -- btrim with E' \t\r\n' strips spaces, tabs AND line breaks
    -- (plain trim() only strips spaces)
    v_review_text TEXT := btrim(p_review_text, E' \t\r\n');
BEGIN
    -- 1. Required IDs
    IF p_member_id IS NULL OR p_product_id IS NULL THEN
        RAISE EXCEPTION 'Member ID and Product ID are required.';
    END IF;

    -- 2. Member must exist
    IF NOT EXISTS (SELECT 1 FROM public.member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member with ID % does not exist.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 3. Product must exist
    IF NOT EXISTS (SELECT 1 FROM public.product WHERE id = p_product_id) THEN
        RAISE EXCEPTION 'Product with ID % does not exist.', p_product_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 4. Rating must be 1 to 5
    IF p_rating IS NULL OR p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.';
    END IF;

    -- 5. Review text must not be blank or too long
    IF v_review_text IS NULL OR v_review_text = '' THEN
        RAISE EXCEPTION 'Review text cannot be empty.';
    END IF;
    IF char_length(v_review_text) > 1000 THEN
        RAISE EXCEPTION 'Review text cannot exceed 1000 characters (currently %).',
            char_length(v_review_text);
    END IF;

    -- 6. Member must have received this product in a COMPLETED order
    IF NOT EXISTS (
        SELECT 1
        FROM public.sale_order so
        JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
        WHERE so.member_id   = p_member_id
          AND soi.product_id = p_product_id
          AND so.status      = 'COMPLETED'
    ) THEN
        -- Give a more specific message if they ordered it but it isn't completed
        IF EXISTS (
            SELECT 1
            FROM public.sale_order so
            JOIN public.sale_order_item soi ON soi.sale_order_id = so.id
            WHERE so.member_id   = p_member_id
              AND soi.product_id = p_product_id
        ) THEN
            RAISE EXCEPTION 'You can only review this product after an order containing it has been completed.'
                USING ERRCODE = 'insufficient_privilege';
        ELSE
            RAISE EXCEPTION 'You can only review products you have purchased.'
                USING ERRCODE = 'insufficient_privilege';
        END IF;
    END IF;

    -- 7. Only one review per product per member
    --    (uq_review_member_product also enforces this as a backstop)
    IF EXISTS (
        SELECT 1 FROM public.review
        WHERE member_id = p_member_id AND product_id = p_product_id
    ) THEN
        RAISE EXCEPTION 'You have already reviewed this product. Please update your existing review instead.'
            USING ERRCODE = 'unique_violation';
    END IF;

    -- 8. All checks passed: create the review
    INSERT INTO public.review (member_id, product_id, rating, review_text)
    VALUES (p_member_id, p_product_id, p_rating, v_review_text)
    RETURNING id INTO p_review_id;
END;
$$;


--
-- TOC entry 252 (class 1255 OID 89724)
-- Name: delete_comment(integer, integer, text); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.delete_comment(IN p_member_id integer, IN p_comment_id integer, INOUT p_delete_type text DEFAULT NULL::text)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_owner_id    INTEGER;
    v_is_deleted  BOOLEAN;
    v_current_id  INTEGER;
    v_parent_id   INTEGER;
BEGIN
    -- 1. Required IDs
    IF p_member_id IS NULL OR p_comment_id IS NULL THEN
        RAISE EXCEPTION 'Member ID and Comment ID are required.';
    END IF;

    -- 2. Member must exist
    IF NOT EXISTS (SELECT 1 FROM public.member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member with ID % does not exist.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 3. Comment must exist and not already be deleted (lock it while we work)
    SELECT member_id, is_deleted INTO v_owner_id, v_is_deleted
      FROM public.comment
     WHERE id = p_comment_id
       FOR UPDATE;

    IF NOT FOUND OR v_is_deleted THEN
        RAISE EXCEPTION 'Comment with ID % does not exist or has already been deleted.', p_comment_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 4. Access control: only the author of the comment may delete it
    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own comments.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    IF EXISTS (SELECT 1 FROM public.comment WHERE parent_comment_id = p_comment_id) THEN
        -- 5a. Has replies: keep the row as a placeholder
        UPDATE public.comment SET is_deleted = TRUE WHERE id = p_comment_id;
        p_delete_type := 'SOFT';
    ELSE
        -- 5b. No replies: remove it, then clean up any deleted placeholders
        --     above it that no longer have any replies
        v_current_id := p_comment_id;
        LOOP
            SELECT parent_comment_id INTO v_parent_id
              FROM public.comment WHERE id = v_current_id;

            DELETE FROM public.comment WHERE id = v_current_id;

            EXIT WHEN v_parent_id IS NULL
                   OR NOT EXISTS (SELECT 1 FROM public.comment
                                   WHERE id = v_parent_id AND is_deleted)
                   OR EXISTS     (SELECT 1 FROM public.comment
                                   WHERE parent_comment_id = v_parent_id);
            v_current_id := v_parent_id;
        END LOOP;
        p_delete_type := 'HARD';
    END IF;
END;
$$;


--
-- TOC entry 248 (class 1255 OID 89720)
-- Name: delete_review(integer, integer, integer); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.delete_review(IN p_member_id integer, IN p_review_id integer, INOUT p_comments_deleted integer DEFAULT NULL::integer)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_owner_id INTEGER;
BEGIN
    -- 1. Required IDs
    IF p_member_id IS NULL OR p_review_id IS NULL THEN
        RAISE EXCEPTION 'Member ID and Review ID are required.';
    END IF;

    -- 2. Member must exist
    IF NOT EXISTS (SELECT 1 FROM public.member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member with ID % does not exist.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 3. Review must exist (lock it while we work)
    SELECT member_id INTO v_owner_id
      FROM public.review
     WHERE id = p_review_id
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review with ID % does not exist.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 4. Access control: only the author may delete
    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only delete your own reviews.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    -- 5. Delete all comments and replies on this review.
    --    (fk_comment_review ON DELETE CASCADE would also do this; deleting
    --    explicitly lets us report how many were removed.)
    DELETE FROM public.comment WHERE review_id = p_review_id;
    GET DIAGNOSTICS p_comments_deleted = ROW_COUNT;

    -- 6. Delete the review
    DELETE FROM public.review WHERE id = p_review_id;
END;
$$;


--
-- TOC entry 251 (class 1255 OID 89723)
-- Name: get_comments(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_comments(p_review_id integer) RETURNS TABLE(comment_id integer, review_id integer, parent_comment_id integer, member_id integer, member_username character varying, comment_text text, is_deleted boolean, created_at timestamp without time zone, depth integer, reply_count bigint)
    LANGUAGE plpgsql STABLE
    AS $$
BEGIN
    IF p_review_id IS NULL THEN
        RAISE EXCEPTION 'Review ID is required.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.review r WHERE r.id = p_review_id) THEN
        RAISE EXCEPTION 'Review with ID % does not exist.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    RETURN QUERY
    WITH RECURSIVE thread AS (
        -- Anchor: top-level comments on this review
        SELECT c.id, 0 AS lvl, ARRAY[c.id] AS sort_path
          FROM public.comment c
         WHERE c.review_id = p_review_id
           AND c.parent_comment_id IS NULL

        UNION ALL

        -- Recursive step: replies to the comments found so far.
        -- Stops when a level has no more replies.
        SELECT c.id, t.lvl + 1, t.sort_path || c.id
          FROM public.comment c
          JOIN thread t ON c.parent_comment_id = t.id
    )
    SELECT c.id,
           c.review_id,
           c.parent_comment_id,
           CASE WHEN c.is_deleted THEN NULL ELSE c.member_id    END,
           CASE WHEN c.is_deleted THEN NULL ELSE m.username     END,
           CASE WHEN c.is_deleted THEN NULL ELSE c.comment_text END,
           c.is_deleted,
           c.created_at,
           t.lvl,
           (SELECT COUNT(*) FROM public.comment ch WHERE ch.parent_comment_id = c.id)
      FROM thread t
      JOIN public.comment c ON c.id = t.id
      JOIN public.member  m ON m.id = c.member_id
     ORDER BY t.sort_path;   -- parent first, then its replies, oldest first
END;
$$;


--
-- TOC entry 249 (class 1255 OID 89721)
-- Name: get_product_reviews(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_product_reviews(p_product_id integer) RETURNS TABLE(review_id integer, member_id integer, member_username character varying, rating integer, review_text text, created_at timestamp without time zone, updated_at timestamp without time zone, comment_count bigint)
    LANGUAGE plpgsql STABLE
    AS $$
BEGIN
    IF p_product_id IS NULL THEN
        RAISE EXCEPTION 'Product ID is required.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.product p WHERE p.id = p_product_id) THEN
        RAISE EXCEPTION 'Product with ID % does not exist.', p_product_id
            USING ERRCODE = 'no_data_found';
    END IF;

    RETURN QUERY
    SELECT r.id, r.member_id, m.username, r.rating, r.review_text,
           r.created_at, r.updated_at,
           (SELECT COUNT(*) FROM public.comment c
             WHERE c.review_id = r.id AND NOT c.is_deleted)
      FROM public.review r
      JOIN public.member m ON m.id = r.member_id
     WHERE r.product_id = p_product_id
     ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;


--
-- TOC entry 233 (class 1255 OID 89718)
-- Name: get_reviews(integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_reviews(p_member_id integer) RETURNS TABLE(review_id integer, product_id integer, product_name character varying, rating integer, review_text text, created_at timestamp without time zone, updated_at timestamp without time zone)
    LANGUAGE plpgsql STABLE
    AS $$
BEGIN
    IF p_member_id IS NULL THEN
        RAISE EXCEPTION 'Member ID is required.';
    END IF;

    IF NOT EXISTS (SELECT 1 FROM public.member m WHERE m.id = p_member_id) THEN
        RAISE EXCEPTION 'Member with ID % does not exist.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    RETURN QUERY
    SELECT r.id, r.product_id, p.name, r.rating, r.review_text,
           r.created_at, r.updated_at
    FROM public.review r
    JOIN public.product p ON p.id = r.product_id
    WHERE r.member_id = p_member_id
    ORDER BY r.updated_at DESC, r.id DESC;
END;
$$;


--
-- TOC entry 234 (class 1255 OID 89725)
-- Name: get_sale_order_summary(date, date, text, text, text, text, text, text, integer); Type: FUNCTION; Schema: public; Owner: -
--

CREATE FUNCTION public.get_sale_order_summary(p_start_date date DEFAULT NULL::date, p_end_date date DEFAULT NULL::date, p_gender text DEFAULT NULL::text, p_product_type text DEFAULT NULL::text, p_status text DEFAULT NULL::text, p_age_group text DEFAULT NULL::text, p_group_by text DEFAULT 'none'::text, p_sort_by text DEFAULT 'order_date'::text, p_limit integer DEFAULT NULL::integer) RETURNS TABLE(group_label text, order_id integer, order_date timestamp without time zone, customer_name character varying, gender character, age_group text, product_name character varying, category character varying, status character varying, quantity numeric, unit_price numeric, total_amount numeric, order_count bigint, customer_count bigint, avg_order_value numeric)
    LANGUAGE plpgsql STABLE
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


--
-- TOC entry 247 (class 1255 OID 89719)
-- Name: update_review(integer, integer, integer, text); Type: PROCEDURE; Schema: public; Owner: -
--

CREATE PROCEDURE public.update_review(IN p_member_id integer, IN p_review_id integer, IN p_rating integer DEFAULT NULL::integer, IN p_review_text text DEFAULT NULL::text)
    LANGUAGE plpgsql
    AS $$
DECLARE
    v_owner_id    INTEGER;
    v_old_rating  INTEGER;
    v_old_text    TEXT;
    v_new_rating  INTEGER;
    v_new_text    TEXT := NULLIF(btrim(p_review_text, E' \t\r\n'), '');  -- blank counts as "not provided"
BEGIN
    -- 1. Required IDs
    IF p_member_id IS NULL OR p_review_id IS NULL THEN
        RAISE EXCEPTION 'Member ID and Review ID are required.';
    END IF;

    -- 2. Member must exist
    IF NOT EXISTS (SELECT 1 FROM public.member WHERE id = p_member_id) THEN
        RAISE EXCEPTION 'Member with ID % does not exist.', p_member_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 3. Review must exist. FOR UPDATE locks the row until the procedure
    --    finishes, so no one else can change it in the meantime.
    SELECT member_id, rating, review_text
      INTO v_owner_id, v_old_rating, v_old_text
      FROM public.review
     WHERE id = p_review_id
       FOR UPDATE;

    IF NOT FOUND THEN
        RAISE EXCEPTION 'Review with ID % does not exist.', p_review_id
            USING ERRCODE = 'no_data_found';
    END IF;

    -- 4. Access control: only the author may update
    IF v_owner_id <> p_member_id THEN
        RAISE EXCEPTION 'You can only update your own reviews.'
            USING ERRCODE = 'insufficient_privilege';
    END IF;

    -- 5. At least one field must be provided
    IF p_rating IS NULL AND v_new_text IS NULL THEN
        RAISE EXCEPTION 'Please provide a new rating and/or review text.';
    END IF;

    -- 6. Validate whichever fields were provided
    IF p_rating IS NOT NULL AND p_rating NOT BETWEEN 1 AND 5 THEN
        RAISE EXCEPTION 'Rating must be a whole number from 1 to 5.';
    END IF;
    IF v_new_text IS NOT NULL AND char_length(v_new_text) > 1000 THEN
        RAISE EXCEPTION 'Review text cannot exceed 1000 characters (currently %).',
            char_length(v_new_text);
    END IF;

    -- 7. Fill in unchanged fields with current values
    v_new_rating := COALESCE(p_rating, v_old_rating);
    v_new_text   := COALESCE(v_new_text, v_old_text);

    -- 8. Reject an update that changes nothing (so updated_at stays accurate)
    IF v_new_rating = v_old_rating AND v_new_text = v_old_text THEN
        RAISE EXCEPTION 'No changes detected. The rating and text are the same as your current review.';
    END IF;

    -- 9. Apply the update and refresh "Last Updated"
    UPDATE public.review
       SET rating      = v_new_rating,
           review_text = v_new_text,
           updated_at  = NOW()
     WHERE id = p_review_id;
END;
$$;


--
-- TOC entry 232 (class 1259 OID 89677)
-- Name: comment; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.comment (
    id integer NOT NULL,
    review_id integer NOT NULL,
    member_id integer NOT NULL,
    parent_comment_id integer,
    comment_text text NOT NULL,
    is_deleted boolean DEFAULT false NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_comment_not_self_parent CHECK (((parent_comment_id IS NULL) OR (parent_comment_id <> id))),
    CONSTRAINT chk_comment_text_length CHECK (((char_length(TRIM(BOTH FROM comment_text)) >= 1) AND (char_length(TRIM(BOTH FROM comment_text)) <= 500)))
);


--
-- TOC entry 231 (class 1259 OID 89676)
-- Name: comment_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.comment_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5100 (class 0 OID 0)
-- Dependencies: 231
-- Name: comment_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.comment_id_seq OWNED BY public.comment.id;


--
-- TOC entry 222 (class 1259 OID 89570)
-- Name: member; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.member (
    id integer NOT NULL,
    username character varying(50) NOT NULL,
    email character varying(50) NOT NULL,
    dob date NOT NULL,
    password character varying(255) NOT NULL,
    role integer NOT NULL,
    gender character(1) NOT NULL
);


--
-- TOC entry 221 (class 1259 OID 89569)
-- Name: member_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.member_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5101 (class 0 OID 0)
-- Dependencies: 221
-- Name: member_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.member_id_seq OWNED BY public.member.id;


--
-- TOC entry 220 (class 1259 OID 89562)
-- Name: member_role; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.member_role (
    id integer NOT NULL,
    name character varying(25)
);


--
-- TOC entry 219 (class 1259 OID 89561)
-- Name: member_role_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.member_role_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5102 (class 0 OID 0)
-- Dependencies: 219
-- Name: member_role_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.member_role_id_seq OWNED BY public.member_role.id;


--
-- TOC entry 224 (class 1259 OID 89593)
-- Name: product; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.product (
    id integer NOT NULL,
    name character varying(255),
    description text,
    unit_price numeric NOT NULL,
    stock_quantity numeric DEFAULT 0 NOT NULL,
    country character varying(100),
    product_type character varying(50),
    image_url character varying(255) DEFAULT '/images/product.png'::character varying,
    manufactured_on timestamp without time zone
);


--
-- TOC entry 223 (class 1259 OID 89592)
-- Name: product_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.product_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5103 (class 0 OID 0)
-- Dependencies: 223
-- Name: product_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.product_id_seq OWNED BY public.product.id;


--
-- TOC entry 230 (class 1259 OID 89644)
-- Name: review; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.review (
    id integer NOT NULL,
    member_id integer NOT NULL,
    product_id integer NOT NULL,
    rating integer NOT NULL,
    review_text text NOT NULL,
    created_at timestamp without time zone DEFAULT now() NOT NULL,
    updated_at timestamp without time zone DEFAULT now() NOT NULL,
    CONSTRAINT chk_review_rating CHECK (((rating >= 1) AND (rating <= 5))),
    CONSTRAINT chk_review_text_length CHECK (((char_length(TRIM(BOTH FROM review_text)) >= 1) AND (char_length(TRIM(BOTH FROM review_text)) <= 1000))),
    CONSTRAINT chk_review_timestamps CHECK ((updated_at >= created_at))
);


--
-- TOC entry 229 (class 1259 OID 89643)
-- Name: review_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.review_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5104 (class 0 OID 0)
-- Dependencies: 229
-- Name: review_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.review_id_seq OWNED BY public.review.id;


--
-- TOC entry 226 (class 1259 OID 89607)
-- Name: sale_order; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sale_order (
    id integer NOT NULL,
    member_id integer,
    order_datetime timestamp without time zone NOT NULL,
    status character varying(10)
);


--
-- TOC entry 225 (class 1259 OID 89606)
-- Name: sale_order_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sale_order_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5105 (class 0 OID 0)
-- Dependencies: 225
-- Name: sale_order_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sale_order_id_seq OWNED BY public.sale_order.id;


--
-- TOC entry 228 (class 1259 OID 89621)
-- Name: sale_order_item; Type: TABLE; Schema: public; Owner: -
--

CREATE TABLE public.sale_order_item (
    id integer NOT NULL,
    sale_order_id integer NOT NULL,
    product_id integer NOT NULL,
    quantity numeric NOT NULL
);


--
-- TOC entry 227 (class 1259 OID 89620)
-- Name: sale_order_item_id_seq; Type: SEQUENCE; Schema: public; Owner: -
--

CREATE SEQUENCE public.sale_order_item_id_seq
    AS integer
    START WITH 1
    INCREMENT BY 1
    NO MINVALUE
    NO MAXVALUE
    CACHE 1;


--
-- TOC entry 5106 (class 0 OID 0)
-- Dependencies: 227
-- Name: sale_order_item_id_seq; Type: SEQUENCE OWNED BY; Schema: public; Owner: -
--

ALTER SEQUENCE public.sale_order_item_id_seq OWNED BY public.sale_order_item.id;


--
-- TOC entry 4905 (class 2604 OID 89680)
-- Name: comment id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment ALTER COLUMN id SET DEFAULT nextval('public.comment_id_seq'::regclass);


--
-- TOC entry 4896 (class 2604 OID 89573)
-- Name: member id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member ALTER COLUMN id SET DEFAULT nextval('public.member_id_seq'::regclass);


--
-- TOC entry 4895 (class 2604 OID 89565)
-- Name: member_role id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_role ALTER COLUMN id SET DEFAULT nextval('public.member_role_id_seq'::regclass);


--
-- TOC entry 4897 (class 2604 OID 89596)
-- Name: product id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product ALTER COLUMN id SET DEFAULT nextval('public.product_id_seq'::regclass);


--
-- TOC entry 4902 (class 2604 OID 89647)
-- Name: review id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review ALTER COLUMN id SET DEFAULT nextval('public.review_id_seq'::regclass);


--
-- TOC entry 4900 (class 2604 OID 89610)
-- Name: sale_order id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order ALTER COLUMN id SET DEFAULT nextval('public.sale_order_id_seq'::regclass);


--
-- TOC entry 4901 (class 2604 OID 89624)
-- Name: sale_order_item id; Type: DEFAULT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item ALTER COLUMN id SET DEFAULT nextval('public.sale_order_item_id_seq'::regclass);


--
-- TOC entry 4933 (class 2606 OID 89694)
-- Name: comment comment_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT comment_pkey PRIMARY KEY (id);


--
-- TOC entry 4916 (class 2606 OID 89586)
-- Name: member member_email_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_email_key UNIQUE (email);


--
-- TOC entry 4918 (class 2606 OID 89582)
-- Name: member member_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_pkey PRIMARY KEY (id);


--
-- TOC entry 4914 (class 2606 OID 89568)
-- Name: member_role member_role_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member_role
    ADD CONSTRAINT member_role_pkey PRIMARY KEY (id);


--
-- TOC entry 4920 (class 2606 OID 89584)
-- Name: member member_username_key; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT member_username_key UNIQUE (username);


--
-- TOC entry 4922 (class 2606 OID 89605)
-- Name: product product_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.product
    ADD CONSTRAINT product_pkey PRIMARY KEY (id);


--
-- TOC entry 4929 (class 2606 OID 89663)
-- Name: review review_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT review_pkey PRIMARY KEY (id);


--
-- TOC entry 4926 (class 2606 OID 89632)
-- Name: sale_order_item sale_order_item_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT sale_order_item_pkey PRIMARY KEY (id);


--
-- TOC entry 4924 (class 2606 OID 89614)
-- Name: sale_order sale_order_pkey; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order
    ADD CONSTRAINT sale_order_pkey PRIMARY KEY (id);


--
-- TOC entry 4938 (class 2606 OID 89696)
-- Name: comment uq_comment_id_review; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT uq_comment_id_review UNIQUE (id, review_id);


--
-- TOC entry 4931 (class 2606 OID 89665)
-- Name: review uq_review_member_product; Type: CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id);


--
-- TOC entry 4934 (class 1259 OID 89715)
-- Name: idx_comment_member_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_comment_member_id ON public.comment USING btree (member_id);


--
-- TOC entry 4935 (class 1259 OID 89714)
-- Name: idx_comment_parent_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_comment_parent_id ON public.comment USING btree (parent_comment_id);


--
-- TOC entry 4936 (class 1259 OID 89713)
-- Name: idx_comment_review_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_comment_review_id ON public.comment USING btree (review_id);


--
-- TOC entry 4927 (class 1259 OID 89712)
-- Name: idx_review_product_id; Type: INDEX; Schema: public; Owner: -
--

CREATE INDEX idx_review_product_id ON public.review USING btree (product_id);


--
-- TOC entry 4945 (class 2606 OID 89702)
-- Name: comment fk_comment_member; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT fk_comment_member FOREIGN KEY (member_id) REFERENCES public.member(id) ON DELETE RESTRICT;


--
-- TOC entry 4946 (class 2606 OID 89707)
-- Name: comment fk_comment_parent; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id, review_id) REFERENCES public.comment(id, review_id) ON DELETE CASCADE;


--
-- TOC entry 4947 (class 2606 OID 89697)
-- Name: comment fk_comment_review; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.comment
    ADD CONSTRAINT fk_comment_review FOREIGN KEY (review_id) REFERENCES public.review(id) ON DELETE CASCADE;


--
-- TOC entry 4939 (class 2606 OID 89587)
-- Name: member fk_member_role_id; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.member
    ADD CONSTRAINT fk_member_role_id FOREIGN KEY (role) REFERENCES public.member_role(id);


--
-- TOC entry 4943 (class 2606 OID 89666)
-- Name: review fk_review_member; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT fk_review_member FOREIGN KEY (member_id) REFERENCES public.member(id) ON DELETE RESTRICT;


--
-- TOC entry 4944 (class 2606 OID 89671)
-- Name: review fk_review_product; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.review
    ADD CONSTRAINT fk_review_product FOREIGN KEY (product_id) REFERENCES public.product(id) ON DELETE RESTRICT;


--
-- TOC entry 4941 (class 2606 OID 89638)
-- Name: sale_order_item fk_sale_order_item_product; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT fk_sale_order_item_product FOREIGN KEY (product_id) REFERENCES public.product(id);


--
-- TOC entry 4942 (class 2606 OID 89633)
-- Name: sale_order_item fk_sale_order_item_sale_order; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order_item
    ADD CONSTRAINT fk_sale_order_item_sale_order FOREIGN KEY (sale_order_id) REFERENCES public.sale_order(id);


--
-- TOC entry 4940 (class 2606 OID 89615)
-- Name: sale_order fk_sale_order_member; Type: FK CONSTRAINT; Schema: public; Owner: -
--

ALTER TABLE ONLY public.sale_order
    ADD CONSTRAINT fk_sale_order_member FOREIGN KEY (member_id) REFERENCES public.member(id);


-- Completed on 2027-01-01 14:44:43

--
-- PostgreSQL database dump complete
--

\unrestrict WqdL4YY5y55t1R3do5bvjT1fg2VJyFZBCUyOgeMbYG9S2yL7Jl9ncGzpeWJSpX9

