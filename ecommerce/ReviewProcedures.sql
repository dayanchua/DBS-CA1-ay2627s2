-- ============================================================
-- ST0525 DBS CA1: Review stored procedures and functions
-- Run AFTER CreateReviewComment.sql
-- ============================================================

DROP PROCEDURE IF EXISTS public.create_review;
DROP FUNCTION  IF EXISTS public.get_reviews;
DROP PROCEDURE IF EXISTS public.update_review;
DROP PROCEDURE IF EXISTS public.delete_review;
DROP FUNCTION  IF EXISTS public.get_product_reviews;

-- ============================================================
-- PROCEDURE: create_review
-- Creates a review for a product the member has received in a
-- COMPLETED order. Returns the new review's id in p_review_id.
--
-- Usage: CALL create_review(member_id, product_id, rating, 'text');
-- ============================================================
CREATE OR REPLACE PROCEDURE public.create_review(
    p_member_id    INTEGER,
    p_product_id   INTEGER,
    p_rating       INTEGER,
    p_review_text  TEXT,
    INOUT p_review_id INTEGER DEFAULT NULL
)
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

-- ============================================================
-- FUNCTION: get_reviews
-- Returns all reviews written by a member, with product name,
-- most recently updated first. Returns no rows if the member
-- has not written any reviews.
--
-- Usage: SELECT * FROM get_reviews(member_id);
-- ============================================================
CREATE OR REPLACE FUNCTION public.get_reviews(p_member_id INTEGER)
RETURNS TABLE (
    review_id     INTEGER,
    product_id    INTEGER,
    product_name  VARCHAR,
    rating        INTEGER,
    review_text   TEXT,
    created_at    TIMESTAMP,
    updated_at    TIMESTAMP
)
LANGUAGE plpgsql
STABLE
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
-- ============================================================
-- PROCEDURE: update_review
-- Updates the rating and/or text of the member's OWN review.
-- Pass NULL (or blank text) to keep the current value, so the
-- member can change just the rating, just the text, or both.
--
-- Usage: CALL update_review(member_id, review_id, rating, 'text');
--        CALL update_review(member_id, review_id, 3, NULL);  -- rating only
-- ============================================================
CREATE OR REPLACE PROCEDURE public.update_review(
    p_member_id    INTEGER,
    p_review_id    INTEGER,
    p_rating       INTEGER DEFAULT NULL,
    p_review_text  TEXT    DEFAULT NULL
)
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

-- ============================================================
-- PROCEDURE: delete_review
-- Deletes the member's OWN review together with all comments
-- and replies on it. Returns how many comments were removed in
-- p_comments_deleted.
--
-- Usage: CALL delete_review(member_id, review_id);
-- ============================================================
CREATE OR REPLACE PROCEDURE public.delete_review(
    p_member_id  INTEGER,
    p_review_id  INTEGER,
    INOUT p_comments_deleted INTEGER DEFAULT NULL
)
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

-- ============================================================
-- FUNCTION: get_product_reviews
-- Returns all reviews for one product (any member), with the
-- reviewer's username and the number of visible comments,
-- most recently updated first. Used by the product page.
--
-- Usage: SELECT * FROM get_product_reviews(product_id);
-- ============================================================
CREATE OR REPLACE FUNCTION public.get_product_reviews(p_product_id INTEGER)
RETURNS TABLE (
    review_id        INTEGER,
    member_id        INTEGER,
    member_username  VARCHAR,
    rating           INTEGER,
    review_text      TEXT,
    created_at       TIMESTAMP,
    updated_at       TIMESTAMP,
    comment_count    BIGINT
)
LANGUAGE plpgsql
STABLE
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