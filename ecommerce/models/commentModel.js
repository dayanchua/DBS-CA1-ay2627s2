const { query } = require("../config/database");

// Returns the new comment's id (INOUT p_comment_id)
const createComment = async (memberId, reviewId, commentText, parentCommentId) => {
  const result = await query(
    "CALL public.create_comment($1, $2, $3, $4)",
    [memberId, reviewId, commentText, parentCommentId]
  );
  return result.rows[0].pCommentId;
};

// Returns the comment thread for a review, already in display order
const getComments = async (reviewId) => {
  const result = await query("SELECT * FROM public.get_comments($1)", [reviewId]);
  return result.rows;
};

// Returns 'SOFT' (kept as a placeholder because it has replies) or 'HARD'
const deleteComment = async (memberId, commentId) => {
  const result = await query(
    "CALL public.delete_comment($1, $2)",
    [memberId, commentId]
  );
  return result.rows[0].pDeleteType;
};

module.exports = { createComment, getComments, deleteComment };
