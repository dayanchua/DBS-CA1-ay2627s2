const commentModel = require("../models/commentModel");
const { handleDbError } = require("../utils/dbErrorHandler");

// An empty form field arrives as "" - pass it to the database as NULL
const emptyToNull = (value) =>
  value === undefined || value === "" ? null : value;

// POST /api/comment/create   body: { reviewId, commentText, parentCommentId? }
// parentCommentId empty/missing = top-level comment, otherwise a reply
const createComment = async (req, res) => {
  const { reviewId, commentText, parentCommentId } = req.body;
  try {
    const commentId = await commentModel.createComment(
      req.user.id, // from the JWT, never from the body
      emptyToNull(reviewId),
      emptyToNull(commentText),
      emptyToNull(parentCommentId)
    );
    res.status(201).json({
      success: true,
      message: parentCommentId ? "Reply posted successfully." : "Comment posted successfully.",
      commentId,
    });
  } catch (err) {
    handleDbError(res, err);
  }
};

// GET /api/comment/retrieve/:reviewId
const getComments = async (req, res) => {
  try {
    const comments = await commentModel.getComments(req.params.reviewId);
    res.json({ success: true, comments });
  } catch (err) {
    handleDbError(res, err);
  }
};

// DELETE /api/comment/delete/:commentId
const deleteComment = async (req, res) => {
  try {
    const deleteType = await commentModel.deleteComment(req.user.id, req.params.commentId);
    res.json({
      success: true,
      deleteType,
      message:
        deleteType === "SOFT"
          ? "Comment deleted. It is shown as deleted so the replies to it are kept."
          : "Comment deleted successfully.",
    });
  } catch (err) {
    handleDbError(res, err);
  }
};

module.exports = { createComment, getComments, deleteComment };
