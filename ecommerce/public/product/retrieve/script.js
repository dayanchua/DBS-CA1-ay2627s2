let allProducts = [];
let productReviews = new Map(); // reviewId -> review (single product view)

document.addEventListener("DOMContentLoaded", () => {
  const username = localStorage.getItem("username") || "User";
  document.getElementById("navUsername").textContent = username;

  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return;
  }

  // /product/retrieve?productId=5 -> single product with reviews and comments
  // /product/retrieve             -> all products
  const productId = new URLSearchParams(window.location.search).get("productId");
  if (productId) {
    loadProductDetail(productId);
  } else {
    loadProducts();
  }
});

// =============================================================
// Create a comment (parentCommentId = null) or a reply to another
// comment. Calls POST /api/comment/create -> create_comment, which
// does all the validation (e.g. the review author may not post a
// top-level comment). Its message is shown under the review.
//
// NOTE: buttons call this as window.createComment(...). Inside an
// onclick="..." attribute the browser checks the document object
// first, and document.createComment() is a built-in DOM method, so a
// plain createComment(...) would silently call that instead.
// =============================================================
async function createComment(reviewId, parentCommentId = null) {
  const inputId = parentCommentId ? `reply-input-${parentCommentId}` : `comment-input-${reviewId}`;
  const input = document.getElementById(inputId);

  try {
    const data = await apiRequest("POST", "/api/comment/create", {
      reviewId,
      parentCommentId,
      commentText: input ? input.value : "",
    });

    if (data.success) {
      showReviewMessage(reviewId, data.message, "success");
      await loadComments(reviewId); // re-render the thread with the new comment
    } else {
      showReviewMessage(reviewId, data.message, "error");
    }
  } catch (err) {
    showReviewMessage(reviewId, "Cannot connect to server. Please try again.", "error");
  }
}

// =============================================================
// Delete one of the member's own comments.
// Calls DELETE /api/comment/delete/:commentId -> delete_comment.
// A comment with replies is kept as "[deleted]" so the replies stay.
// =============================================================
async function deleteComment(commentId, reviewId) {
  if (!confirm("Delete this comment?")) return;

  try {
    const data = await apiRequest("DELETE", `/api/comment/delete/${commentId}`);
    if (data.success) {
      showReviewMessage(reviewId, data.message, "success");
      await loadComments(reviewId);
    } else {
      showReviewMessage(reviewId, data.message, "error");
    }
  } catch (err) {
    showReviewMessage(reviewId, "Cannot connect to server. Please try again.", "error");
  }
}

// =============================================================
// Single product view: product details, its reviews, and the
// comment thread under each review
// =============================================================
async function loadProductDetail(productId) {
  document.getElementById("productListView").classList.add("hidden");
  const view = document.getElementById("productDetailView");
  view.classList.remove("hidden");
  view.innerHTML = `<p class="stats-bar">Loading product...</p>`;
  document.getElementById("pageTitle").textContent = "Retrieve Single Product";
  document.getElementById("pageSubtitle").textContent = "Product details, reviews and comments";

  try {
    const data = await apiRequest("GET", `/api/product/retrieve/${encodeURIComponent(productId)}`);
    if (!data.success) {
      view.innerHTML = backLinkHtml();
      showError(data.message);
      return;
    }

    productReviews = new Map(data.reviews.map((r) => [String(r.reviewId), r]));
    renderProductDetail(data.product, data.reviews);

    // Load every review's comments in parallel (get_comments per review)
    await Promise.all(data.reviews.map((r) => loadComments(r.reviewId)));
  } catch (err) {
    showError("Failed to load product. Please try again.");
  }
}

function backLinkHtml() {
  return `<a href="/product/retrieve" class="back-link">← Back to all products</a>`;
}

function renderProductDetail(p, reviews) {
  const view = document.getElementById("productDetailView");
  const manufactured = p.manufacturedOn ? formatDateTime(p.manufacturedOn) : "-";

  view.innerHTML = `
    ${backLinkHtml()}

    <div class="detail-table-wrapper">
      <table class="detail-table">
        <thead>
          <tr>
            <th>Name</th><th>Description</th><th>Unit Price</th><th>Country</th>
            <th>Product Type</th><th>Image</th><th>Manufactured On</th>
          </tr>
        </thead>
        <tbody>
          <tr>
            <td>${escapeHtml(p.name)}</td>
            <td class="desc">${escapeHtml(p.description || "No description available.")}</td>
            <td>S$${parseFloat(p.unitPrice).toFixed(2)}</td>
            <td>${escapeHtml(p.country || "N/A")}</td>
            <td>${escapeHtml(p.productType || "-")}</td>
            <td class="img-cell"><span class="detail-image">🍶</span></td>
            <td>${manufactured}</td>
          </tr>
        </tbody>
      </table>
    </div>

    <div class="detail-actions">
      <button class="btn btn-primary" onclick="goToReview(${p.id}, '${encodeURIComponent(p.name)}')">✍️ Write a Review</button>
    </div>

    <section class="reviews-section">
      <h2>Reviews For This Product</h2>
      <p class="reviews-count">${reviews.length} review${reviews.length !== 1 ? "s" : ""}</p>
      ${reviews.length === 0
        ? `<div class="empty-state"><div class="icon">💬</div><p>No reviews yet for this product.</p></div>`
        : reviews.map(renderReview).join("")}
    </section>`;
}

function renderReview(r) {
  const isAuthor = isMe(r.memberId);

  // The review author can't post a top-level comment (enforced by
  // create_comment); show a note instead of a form they can't use.
  const topLevelForm = isAuthor
    ? `<p class="comment-note">You wrote this review, so you can reply to other members' comments but cannot post a top-level comment.</p>`
    : `<div class="comment-form">
         <textarea id="comment-input-${r.reviewId}" placeholder="Write a comment..."></textarea>
         <button class="btn btn-primary btn-sm" onclick="window.createComment(${r.reviewId})">Post Comment</button>
       </div>`;

  return `
    <div class="product-review" id="review-${r.reviewId}">
      <div class="review-field"><span class="label">Member Username:</span><strong>${escapeHtml(r.memberUsername)}</strong>${isAuthor ? ' <span class="you-badge">You</span>' : ""}</div>
      <div class="review-field"><span class="label">Rating:</span>${renderStars(r.rating)}</div>
      <div class="review-field"><span class="label">Review Text:</span><span class="review-text">${escapeHtml(r.reviewText)}</span></div>
      <div class="review-date">Last Updated: ${formatDateTime(r.updatedAt)}</div>

      <div class="comments-box">
        <div class="comments-header">💬 Comments <span id="comment-count-${r.reviewId}"></span></div>
        <div id="review-msg-${r.reviewId}" class="message hidden"></div>
        <div id="comments-${r.reviewId}" class="comments-thread">Loading comments...</div>
        ${topLevelForm}
      </div>
    </div>`;
}

// Fetches a review's thread (get_comments) and renders it as nested lists
async function loadComments(reviewId) {
  const container = document.getElementById(`comments-${reviewId}`);
  try {
    const data = await apiRequest("GET", `/api/comment/retrieve/${reviewId}`);
    if (!data.success) {
      container.innerHTML = `<p class="comment-empty">${escapeHtml(data.message)}</p>`;
      return;
    }

    const visible = data.comments.filter((c) => !c.isDeleted).length;
    document.getElementById(`comment-count-${reviewId}`).textContent = `(${visible})`;

    if (data.comments.length === 0) {
      container.innerHTML = `<p class="comment-empty">No comments yet.</p>`;
      return;
    }

    // Group comments by parent. get_comments returns them in thread
    // order, so each group is already oldest-first.
    const childrenOf = new Map();
    data.comments.forEach((c) => {
      const key = c.parentCommentId === null ? "root" : String(c.parentCommentId);
      if (!childrenOf.has(key)) childrenOf.set(key, []);
      childrenOf.get(key).push(c);
    });

    const review = productReviews.get(String(reviewId));
    container.innerHTML = renderCommentTree("root", childrenOf, review);
  } catch (err) {
    container.innerHTML = `<p class="comment-empty">Failed to load comments.</p>`;
  }
}

// Renders the comments under one parent, then each comment's replies
// beneath it (recursively), giving the nested/indented thread.
function renderCommentTree(parentKey, childrenOf, review) {
  const comments = childrenOf.get(parentKey) || [];
  if (comments.length === 0) return "";

  return `<ul class="comment-list">${comments.map((c) => {
    const mine = !c.isDeleted && isMe(c.memberId);
    // The review author may only reply to OTHER members' comments
    const canReply = !c.isDeleted && !(isMe(review.memberId) && String(c.memberId) === String(review.memberId));
    const byAuthor = !c.isDeleted && String(c.memberId) === String(review.memberId);

    return `
      <li class="comment${c.isDeleted ? " deleted" : ""}">
        <div class="comment-body">
          <div class="comment-meta">
            ${c.isDeleted
              ? "<strong>[deleted]</strong>"
              : `<strong>${escapeHtml(c.memberUsername)}</strong>${byAuthor ? ' <span class="author-badge">Review author</span>' : ""}${mine ? ' <span class="you-badge">You</span>' : ""}`}
            <span class="comment-date">${formatDateTime(c.createdAt)}</span>
          </div>
          <div class="comment-text">${c.isDeleted ? "<em>This comment has been deleted.</em>" : escapeHtml(c.commentText)}</div>
          <div class="comment-actions">
            ${canReply ? `<button class="link-btn" onclick="toggleReplyForm(${review.reviewId}, ${c.commentId})">Reply</button>` : ""}
            ${mine ? `<button class="link-btn danger" onclick="deleteComment(${c.commentId}, ${review.reviewId})">Delete</button>` : ""}
          </div>
          <div id="reply-slot-${c.commentId}"></div>
        </div>
        ${renderCommentTree(String(c.commentId), childrenOf, review)}
      </li>`;
  }).join("")}</ul>`;
}

// Shows / hides the inline reply box under a comment
function toggleReplyForm(reviewId, commentId) {
  const slot = document.getElementById(`reply-slot-${commentId}`);
  if (slot.innerHTML.trim()) {
    slot.innerHTML = "";
    return;
  }
  slot.innerHTML = `
    <div class="comment-form reply-form">
      <textarea id="reply-input-${commentId}" placeholder="Write a reply..."></textarea>
      <button class="btn btn-primary btn-sm" onclick="window.createComment(${reviewId}, ${commentId})">Post Reply</button>
      <button class="btn btn-secondary btn-sm" onclick="toggleReplyForm(${reviewId}, ${commentId})">Cancel</button>
    </div>`;
  document.getElementById(`reply-input-${commentId}`).focus();
}

function showReviewMessage(reviewId, msg, type) {
  const el = document.getElementById(`review-msg-${reviewId}`);
  el.textContent = msg;
  el.className = `message ${type}`;
}

function isMe(memberId) {
  return memberId !== null && String(memberId) === String(localStorage.getItem("memberId"));
}

async function loadProducts() {
  const token = localStorage.getItem("token");
  try {
    const res = await fetch("/api/product/retrieve/all", {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();
    if (data.success) {
      allProducts = data.products;
      renderProducts(allProducts);
    } else {
      showError(data.message);
    }
  } catch (err) {
    showError("Failed to load products. Please try again.");
  }
}

function renderProducts(products) {
  const grid = document.getElementById("productGrid");
  const countEl = document.getElementById("productCount");

  countEl.textContent = `Showing ${products.length} product${products.length !== 1 ? "s" : ""}`;

  if (products.length === 0) {
    grid.innerHTML = `
      <div class="no-results">
        <div class="no-results-icon">🔍</div>
        <h3>No products found</h3>
        <p>Try adjusting your search or filter.</p>
      </div>`;
    return;
  }

  grid.innerHTML = products.map((p) => {
    const stockClass = p.stockQuantity === 0 ? "out" : p.stockQuantity < 20 ? "low" : "";
    const stockLabel = p.stockQuantity === 0 ? "Out of Stock" : `${p.stockQuantity} in stock`;
    return `
      <div class="product-card">
        <div class="product-image-wrapper">
          <div class="product-image-placeholder">🍶</div>
          <span class="product-type-badge">${p.productType || "Bottle"}</span>
        </div>
        <div class="product-body">
          <div class="product-name">${p.name}</div>
          <div class="product-description">${p.description || "No description available."}</div>
          <div class="product-country">🌏 Made in ${p.country || "N/A"}</div>
          <div class="product-meta">
            <span class="product-price">S$${parseFloat(p.unitPrice).toFixed(2)}</span>
            <span class="product-stock ${stockClass}">${stockLabel}</span>
          </div>
          <a class="btn-details" href="/product/retrieve?productId=${p.id}">
            💬 View Details &amp; Reviews
          </a>
          <button class="btn-review" onclick="goToReview(${p.id}, '${encodeURIComponent(p.name)}')">
            ✍️ Write a Review
          </button>
        </div>
      </div>`;
  }).join("");
}

function filterProducts() {
  const search = document.getElementById("searchInput").value.toLowerCase();
  const category = document.getElementById("categoryFilter").value;
  const sort = document.getElementById("sortFilter").value;

  let filtered = allProducts.filter((p) => {
    const matchSearch =
      p.name.toLowerCase().includes(search) ||
      (p.description && p.description.toLowerCase().includes(search));
    const matchCategory = !category || p.productType === category;
    return matchSearch && matchCategory;
  });

  if (sort === "price-asc") filtered.sort((a, b) => a.unitPrice - b.unitPrice);
  else if (sort === "price-desc") filtered.sort((a, b) => b.unitPrice - a.unitPrice);
  else if (sort === "name-asc") filtered.sort((a, b) => a.name.localeCompare(b.name));

  renderProducts(filtered);
}

function goToReview(productId, productName) {
  localStorage.setItem("selectedProductId", productId);
  localStorage.setItem("selectedProductName", decodeURIComponent(productName));
  window.location.href = "/review/create";
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}

function showError(msg) {
  const el = document.getElementById("message");
  el.textContent = msg;
  el.className = "message error";
}