const { query } = require("../config/database");

// CALL returns the INOUT parameter as a row: { p_review_id: 6 }
// (config/database.js converts it to camelCase: { pReviewId: 6 })
const createReview = async (memberId, productId, rating, reviewText) => {
  const result = await query(
    "CALL public.create_review($1, $2, $3, $4)",
    [memberId, productId, rating, reviewText]
  );
  return result.rows[0].pReviewId;
};

const getReviews = async (memberId) => {
  const result = await query("SELECT * FROM public.get_reviews($1)", [memberId]);
  return result.rows;
};

const updateReview = async (memberId, reviewId, rating, reviewText) => {
  await query(
    "CALL public.update_review($1, $2, $3, $4)",
    [memberId, reviewId, rating, reviewText]
  );
};

// Returns how many comments were deleted with the review
const deleteReview = async (memberId, reviewId) => {
  const result = await query(
    "CALL public.delete_review($1, $2)",
    [memberId, reviewId]
  );
  return result.rows[0].pCommentsDeleted;
};

module.exports = { createReview, getReviews, updateReview, deleteReview };
