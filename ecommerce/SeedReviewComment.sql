-- ============================================================
-- Sample reviews and comments for testing / demo
-- Run AFTER CreateReviewComment.sql
-- ============================================================

INSERT INTO public.review (id, member_id, product_id, rating, review_text, created_at, updated_at) VALUES
(1, 2, 1, 5, 'Awesome',                                 '2025-01-10 16:30:16', '2025-01-10 16:30:16'), -- johnsmith, order 1
(2, 2, 5, 4, 'Great for workouts, lid is a bit stiff',  '2025-01-11 09:12:40', '2025-01-11 09:12:40'), -- johnsmith, order 1
(3, 3, 5, 1, 'Poor',                                    '2025-04-30 17:29:23', '2025-04-30 17:29:23'), -- janetaylor, order 28
(4, 3, 2, 2, 'Too heavy',                               '2025-01-15 17:23:55', '2025-01-15 17:23:55'), -- janetaylor, order 2
(5, 4, 3, 4, 'Keeps water cold all day',                '2025-01-18 12:00:00', '2025-01-18 12:00:00'); -- mikewong, order 3

SELECT setval('public.review_id_seq', 5, true);

INSERT INTO public.comment (id, review_id, member_id, parent_comment_id, comment_text, created_at) VALUES
-- Thread on review 2 (johnsmith's review of HydroMax Sport 600ml)
(1, 2, 3, NULL, 'Did the lid loosen over time?',          '2025-05-01 10:00:00'), -- janetaylor, top-level
(2, 2, 2, 1,    'Not really, it just needs a firm twist.', '2025-05-01 12:30:00'), -- johnsmith (author) replies
(3, 2, 3, 2,    'Thanks, good to know!',                   '2025-05-01 13:00:00'), -- janetaylor, nested 2 levels
(4, 2, 4, NULL, 'Agree, great bottle for the gym.',        '2025-05-02 09:00:00'), -- mikewong, top-level
-- Thread on review 3 (janetaylor's review of HydroMax Sport 600ml)
(5, 3, 2, NULL, 'Sorry to hear that, mine works fine.',    '2025-05-03 11:00:00'), -- johnsmith, top-level
(6, 3, 3, 5,    'Maybe I got a faulty one.',               '2025-05-03 15:45:00'); -- janetaylor (author) replies

SELECT setval('public.comment_id_seq', 6, true);