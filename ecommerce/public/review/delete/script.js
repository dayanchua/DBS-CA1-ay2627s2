// =============================================================
// Delete Review page  (/review/delete?reviewId=6)
// Calls DELETE /api/review/delete/:reviewId -> delete_review procedure,
// which also deletes every comment and reply on the review.
// =============================================================

document.addEventListener("DOMContentLoaded", async () => {
  if (!requireLogin()) return;

  document.getElementById("deleteReviewForm").addEventListener("submit", deleteReview);

  const reviewId = getQueryParam("reviewId");
  if (!reviewId) return;

  document.getElementById("reviewId").value = reviewId;

  // Show what is about to be deleted
  try {
    const review = await findMyReview(reviewId);
    if (review) showReviewPreview(review);
  } catch (err) {
    // Preview is only a convenience; deleting still works without it
  }
});

function showReviewPreview(review) {
  const box = document.getElementById("currentReview");
  box.innerHTML = `
    <div class="review-field"><span class="label">Product Name:</span>${escapeHtml(review.productName)}</div>
    <div class="review-field"><span class="label">Rating:</span>${renderStars(review.rating)}</div>
    <div class="review-field"><span class="label">Review Text:</span><span class="review-text">${escapeHtml(review.reviewText)}</span></div>
    <div class="review-field"><span class="label">Last Updated:</span>${formatDateTime(review.updatedAt)}</div>`;
  box.className = "review-preview";
}

async function deleteReview(e) {
  e.preventDefault();
  hideMessage();

  const reviewId = document.getElementById("reviewId").value.trim();
  // The id is part of the URL, so it must be present to build the request.
  // Every other check (exists, owner...) is done by delete_review.
  if (!reviewId) {
    showMessage("Please enter a Review Id.", "error");
    return;
  }

  if (!confirm(`Delete review ${reviewId} and all of its comments? This cannot be undone.`)) {
    return;
  }

  const submitBtn = document.getElementById("submitBtn");
  submitBtn.disabled = true;
  submitBtn.textContent = "Deleting...";

  try {
    const data = await apiRequest("DELETE", `/api/review/delete/${encodeURIComponent(reviewId)}`);

    if (data.success) {
      // e.g. "Review deleted successfully, along with 4 comment(s)."
      showMessage(`${data.message} Redirecting to My Reviews...`, "success");
      document.getElementById("currentReview").className = "review-preview hidden";
      setTimeout(() => (window.location.href = "/review/retrieve/all"), 2000);
      return;
    }
    // e.g. "You can only delete your own reviews."
    showMessage(data.message, "error");
  } catch (err) {
    showMessage("Cannot connect to server. Please try again.", "error");
  }

  submitBtn.disabled = false;
  submitBtn.textContent = "Delete";
}
