-- ============================================================
-- ST0525 DBS CA1: Comment stored procedures and functions
-- Run AFTER CreateReviewComment.sql
-- ============================================================

DROP PROCEDURE IF EXISTS public.create_comment;
DROP FUNCTION  IF EXISTS public.get_comments;
DROP PROCEDURE IF EXISTS public.delete_comment;

-- ============================================================
-- PROCEDURE: create_comment
-- Adds a comment to a review. With p_parent_comment_id it is a
-- reply to another comment on the same review (any depth).
--
-- Rules:
--   * The review author may NOT post a top-level comment on their
--     own review, but may reply to comments by other members.
--   * A reply must be on the same review as the comment it replies to.
--   * A deleted comment cannot be replied to.
--
-- Usage: CALL create_comment(member_id, review_id, 'text');          -- top-level
--        CALL create_comment(member_id, review_id, 'text', parent_id); -- reply
-- ============================================================
CREATE OR REPLACE PROCEDURE public.create_comment(
    p_member_id          INTEGER,
    p_review_id          INTEGER,
    p_comment_text       TEXT,
    p_parent_comment_id  INTEGER DEFAULT NULL,
    INOUT p_comment_id   INTEGER DEFAULT NULL
)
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

-- ============================================================
-- FUNCTION: get_comments
-- Returns every comment on a review as a thread, using a
-- recursive CTE: each top-level comment is followed by its
-- replies, their replies, and so on (depth 0, 1, 2 ...).
-- Deleted comments that still have replies are returned as
-- placeholders (is_deleted = TRUE, text and author hidden) so the
-- replies under them keep their context.
--
-- Usage: SELECT * FROM get_comments(review_id);
-- ============================================================
CREATE OR REPLACE FUNCTION public.get_comments(p_review_id INTEGER)
RETURNS TABLE (
    comment_id         INTEGER,
    review_id          INTEGER,
    parent_comment_id  INTEGER,
    member_id          INTEGER,
    member_username    VARCHAR,
    comment_text       TEXT,
    is_deleted         BOOLEAN,
    created_at         TIMESTAMP,
    depth              INTEGER,
    reply_count        BIGINT
)
LANGUAGE plpgsql
STABLE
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

-- ============================================================
-- PROCEDURE: delete_comment
-- Deletes the member's OWN comment.
--   * No replies  -> the row is removed (HARD delete). If its parent
--     was a deleted placeholder that now has no replies left, the
--     placeholder is removed too, up the thread.
--   * Has replies -> the comment is marked is_deleted (SOFT delete)
--     so other members' replies are kept and still make sense.
-- Returns 'HARD' or 'SOFT' in p_delete_type.
--
-- Usage: CALL delete_comment(member_id, comment_id);
-- ============================================================
CREATE OR REPLACE PROCEDURE public.delete_comment(
    p_member_id   INTEGER,
    p_comment_id  INTEGER,
    INOUT p_delete_type TEXT DEFAULT NULL
)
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
