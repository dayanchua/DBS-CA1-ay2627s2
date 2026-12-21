// =============================================================
// My Reviews page  (/review/retrieve/all)
// Calls GET /api/review/retrieve/all -> get_reviews function.
// =============================================================

document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;
  loadReviews();
});

async function loadReviews() {
  try {
    const data = await apiRequest("GET", "/api/review/retrieve/all");
    if (data.success) {
      renderReviews(data.reviews);
    } else {
      document.getElementById("reviewCount").textContent = "";
      showMessage(data.message, "error");
    }
  } catch (err) {
    document.getElementById("reviewCount").textContent = "";
    showMessage("Failed to load reviews. Please try again.", "error");
  }
}

function renderReviews(reviews) {
  const list = document.getElementById("reviewList");
  document.getElementById("reviewCount").textContent =
    `You have written ${reviews.length} review${reviews.length !== 1 ? "s" : ""}`;

  if (reviews.length === 0) {
    list.innerHTML = `
      <div class="empty-state">
        <div class="icon">📝</div>
        <p>You haven't written any reviews yet.</p>
        <p><a href="/product/retrieve">Browse products</a> to review one you have bought.</p>
      </div>`;
    return;
  }

  // Already sorted by updated_at DESC in get_reviews
  list.innerHTML = reviews.map((r) => `
    <div class="review-card">
      <h3>Review ID: ${r.reviewId}</h3>
      <div class="review-field"><span class="label">Product Name:</span>${escapeHtml(r.productName)}</div>
      <div class="review-field"><span class="label">Rating:</span>${renderStars(r.rating)}</div>
      <div class="review-field"><span class="label">Review Text:</span><span class="review-text">${escapeHtml(r.reviewText)}</span></div>
      <div class="review-date">Last Updated: ${formatDateTime(r.updatedAt)}</div>
      <div class="review-actions">
        <a class="btn btn-secondary" href="/review/update?reviewId=${r.reviewId}">Update</a>
        <a class="btn btn-danger"    href="/review/delete?reviewId=${r.reviewId}">Delete</a>
      </div>
    </div>`).join("");
}
