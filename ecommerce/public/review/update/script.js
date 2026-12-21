// =============================================================
// Update Review page  (/review/update?reviewId=6)
// Calls PUT /api/review/update/:reviewId -> update_review procedure.
// An empty rating or text is sent as "not provided", so the
// procedure keeps the current value (partial update).
// =============================================================

document.addEventListener("DOMContentLoaded", async () => {
  if (!requireLogin()) return;

  document.getElementById("updateReviewForm").addEventListener("submit", updateReview);

  const reviewId = getQueryParam("reviewId");
  if (!reviewId) return;

  document.getElementById("reviewId").value = reviewId;

  // Pre-fill the form with the review's current values
  try {
    const review = await findMyReview(reviewId);
    if (review) {
      document.getElementById("rating").value = review.rating;
      document.getElementById("reviewText").value = review.reviewText;
      showCurrentReview(review);
    }
  } catch (err) {
    // Pre-filling is only a convenience; the form still works without it
  }
});

function showCurrentReview(review) {
  const box = document.getElementById("currentReview");
  box.innerHTML = `
    <div class="review-field"><span class="label">Product Name:</span>${escapeHtml(review.productName)}</div>
    <div class="review-field"><span class="label">Current Rating:</span>${renderStars(review.rating)}</div>
    <div class="review-field"><span class="label">Last Updated:</span>${formatDateTime(review.updatedAt)}</div>`;
  box.className = "review-preview";
}

async function updateReview(e) {
  e.preventDefault();
  hideMessage();

  const reviewId = document.getElementById("reviewId").value.trim();
  // The id is part of the URL, so it must be present to build the request.
  // Every other check (exists, owner, rating range...) is done by update_review.
  if (!reviewId) {
    showMessage("Please enter a Review Id.", "error");
    return;
  }

  const submitBtn = document.getElementById("submitBtn");
  submitBtn.disabled = true;
  submitBtn.textContent = "Updating...";

  try {
    const data = await apiRequest("PUT", `/api/review/update/${encodeURIComponent(reviewId)}`, {
      rating: document.getElementById("rating").value,
      reviewText: document.getElementById("reviewText").value,
    });

    if (data.success) {
      showMessage(`${data.message} Redirecting to My Reviews...`, "success");
      setTimeout(() => (window.location.href = "/review/retrieve/all"), 1500);
      return;
    }
    // e.g. "You can only update your own reviews." / "No changes detected..."
    showMessage(data.message, "error");
  } catch (err) {
    showMessage("Cannot connect to server. Please try again.", "error");
  }

  submitBtn.disabled = false;
  submitBtn.textContent = "Update";
}
