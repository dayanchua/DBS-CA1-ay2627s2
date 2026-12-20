const reviewModel = require("../models/reviewModel");
const { handleDbError } = require("../utils/dbErrorHandler");

// An empty form field arrives as "" - pass it to the database as NULL
// ("not provided"). This is format conversion, not validation.
const emptyToNull = (value) =>
  value === undefined || value === "" ? null : value;

// POST /api/review/create   body: { productId, rating, reviewText }
const createReview = async (req, res) => {
  const memberId = req.user.id; // from the JWT, never from the body
  const { productId, rating, reviewText } = req.body;
  try {
    const reviewId = await reviewModel.createReview(
      memberId, emptyToNull(productId), emptyToNull(rating), emptyToNull(reviewText)
    );
    res.status(201).json({ success: true, message: "Review created successfully.", reviewId });
  } catch (err) {
    handleDbError(res, err);
  }
};

// GET /api/review/retrieve/all
const getReviews = async (req, res) => {
  try {
    const reviews = await reviewModel.getReviews(req.user.id);
    res.json({ success: true, reviews });
  } catch (err) {
    handleDbError(res, err);
  }
};

// PUT /api/review/update/:reviewId   body: { rating, reviewText }
const updateReview = async (req, res) => {
  const { reviewId } = req.params;
  const { rating, reviewText } = req.body;
  try {
    await reviewModel.updateReview(
      req.user.id, reviewId, emptyToNull(rating), emptyToNull(reviewText)
    );
    res.json({ success: true, message: "Review updated successfully." });
  } catch (err) {
    handleDbError(res, err);
  }
};

// DELETE /api/review/delete/:reviewId
const deleteReview = async (req, res) => {
  const { reviewId } = req.params;
  try {
    const commentsDeleted = await reviewModel.deleteReview(req.user.id, reviewId);
    res.json({
      success: true,
      message: `Review deleted successfully, along with ${commentsDeleted} comment(s).`,
      commentsDeleted,
    });
  } catch (err) {
    handleDbError(res, err);
  }
};

module.exports = { createReview, getReviews, updateReview, deleteReview };
