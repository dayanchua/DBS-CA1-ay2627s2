-- ============================================================
-- ST0525 DBS CA1: Review and Comment tables
-- Run AFTER CreateDbTable.sql and SeedData.sql
-- ============================================================

DROP TABLE IF EXISTS public.comment CASCADE;
DROP TABLE IF EXISTS public.review  CASCADE;

-- ============================================================
-- TABLE: review
-- A member's rating and text for a product they have bought.
-- ============================================================
CREATE TABLE public.review (
    id           SERIAL PRIMARY KEY,
    member_id    INTEGER   NOT NULL,
    product_id   INTEGER   NOT NULL,
    rating       INTEGER   NOT NULL,
    review_text  TEXT      NOT NULL,
    created_at   TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),
    updated_at   TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),

    CONSTRAINT fk_review_member  FOREIGN KEY (member_id)
        REFERENCES public.member(id)  ON DELETE RESTRICT,
    CONSTRAINT fk_review_product FOREIGN KEY (product_id)
        REFERENCES public.product(id) ON DELETE RESTRICT,

    -- Rating must be 1 to 5 stars
    CONSTRAINT chk_review_rating CHECK (rating BETWEEN 1 AND 5),
    -- Text cannot be blank or excessively long
    CONSTRAINT chk_review_text_length
        CHECK (char_length(trim(review_text)) BETWEEN 1 AND 1000),
    -- A review cannot be updated before it was created
    CONSTRAINT chk_review_timestamps CHECK (updated_at >= created_at),
    -- One review per member per product (they edit it instead of posting again)
    CONSTRAINT uq_review_member_product UNIQUE (member_id, product_id)
);

-- ============================================================
-- TABLE: comment
-- A comment on a review. parent_comment_id makes it a reply
-- to another comment, which allows unlimited nesting.
-- ============================================================
CREATE TABLE public.comment (
    id                 SERIAL PRIMARY KEY,
    review_id          INTEGER   NOT NULL,
    member_id          INTEGER   NOT NULL,
    parent_comment_id  INTEGER,              -- NULL = top-level comment
    comment_text       TEXT      NOT NULL,
    is_deleted         BOOLEAN   NOT NULL DEFAULT FALSE,
    created_at         TIMESTAMP WITHOUT TIME ZONE NOT NULL DEFAULT NOW(),

    -- Deleting a review deletes all of its comments (brief requirement)
    CONSTRAINT fk_comment_review FOREIGN KEY (review_id)
        REFERENCES public.review(id) ON DELETE CASCADE,
    CONSTRAINT fk_comment_member FOREIGN KEY (member_id)
        REFERENCES public.member(id) ON DELETE RESTRICT,

    -- Needed so (id, review_id) can be the target of the FK below
    CONSTRAINT uq_comment_id_review UNIQUE (id, review_id),

    -- A reply's parent must be a comment ON THE SAME REVIEW.
    -- Composite FK: (parent_comment_id, review_id) must exist as (id, review_id).
    -- When parent_comment_id is NULL the FK is skipped (top-level comment).
    CONSTRAINT fk_comment_parent FOREIGN KEY (parent_comment_id, review_id)
        REFERENCES public.comment(id, review_id) ON DELETE CASCADE,

    -- A comment cannot reply to itself
    CONSTRAINT chk_comment_not_self_parent
        CHECK (parent_comment_id IS NULL OR parent_comment_id <> id),
    -- Text cannot be blank or excessively long
    CONSTRAINT chk_comment_text_length
        CHECK (char_length(trim(comment_text)) BETWEEN 1 AND 500)
);

-- ============================================================
-- INDEXES on foreign keys used for lookups
-- (PostgreSQL does not index FK columns automatically)
-- ============================================================
-- Reviews for a product (product page). member_id lookups already use
-- the uq_review_member_product index because member_id is its first column.
CREATE INDEX idx_review_product_id ON public.review (product_id);

-- Comments for a review, replies to a comment, comments by a member
CREATE INDEX idx_comment_review_id ON public.comment (review_id);
CREATE INDEX idx_comment_parent_id ON public.comment (parent_comment_id);
CREATE INDEX idx_comment_member_id ON public.comment (member_id);