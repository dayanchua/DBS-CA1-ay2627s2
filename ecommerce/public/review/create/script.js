// =============================================================
// Create Review page  (/review/create)
// Calls POST /api/review/create -> create_review stored procedure.
// =============================================================

document.addEventListener("DOMContentLoaded", () => {
  if (!requireLogin()) return;

  // Pre-fill the product chosen with "Write a Review" on the products page
  // (or passed as /review/create?productId=10)
  const selectedId = getQueryParam("productId") || localStorage.getItem("selectedProductId");
  const selectedName = localStorage.getItem("selectedProductName");
  const productInput = document.getElementById("productId");

  if (selectedId) productInput.value = selectedId;
  updateTitle();

  // Only show the product name while the id still matches the chosen product
  productInput.addEventListener("input", updateTitle);

  function updateTitle() {
    const title = document.getElementById("formTitle");
    title.textContent =
      selectedName && productInput.value === String(localStorage.getItem("selectedProductId"))
        ? `Create Review for ${selectedName}`
        : "Create Review";
  }

  document.getElementById("createReviewForm").addEventListener("submit", createReview);
});

async function createReview(e) {
  e.preventDefault();
  hideMessage();

  const submitBtn = document.getElementById("submitBtn");
  const body = {
    productId: document.getElementById("productId").value.trim(),
    rating: document.getElementById("rating").value,
    reviewText: document.getElementById("reviewText").value,
  };

  submitBtn.disabled = true;
  submitBtn.textContent = "Creating...";

  try {
    const data = await apiRequest("POST", "/api/review/create", body);

    if (data.success) {
      showMessage(`${data.message} (Review ID: ${data.reviewId}) Redirecting to My Reviews...`, "success");
      localStorage.removeItem("selectedProductId");
      localStorage.removeItem("selectedProductName");
      setTimeout(() => (window.location.href = "/review/retrieve/all"), 1500);
      return;
    }
    // Validation message from the stored procedure, e.g.
    // "You can only review products you have purchased."
    showMessage(data.message, "error");
  } catch (err) {
    showMessage("Cannot connect to server. Please try again.", "error");
  }

  submitBtn.disabled = false;
  submitBtn.textContent = "Create";
}
