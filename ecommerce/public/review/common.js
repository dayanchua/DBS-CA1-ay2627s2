// =============================================================
// Shared helpers for all review pages
// (create, retrieve/all, update, delete)
// =============================================================

// Redirects to login if there is no token; otherwise shows the username.
// Returns the token, or null if the page is redirecting.
function requireLogin() {
  const token = localStorage.getItem("token");
  if (!token) {
    window.location.href = "/auth/login";
    return null;
  }
  document.getElementById("navUsername").textContent =
    localStorage.getItem("username") || "User";
  return token;
}

// Sends a request to the API with the login token and returns the JSON body.
// Every response has { success, message, ... } - messages from the stored
// procedures are passed through so they can be shown to the user.
async function apiRequest(method, url, body) {
  const res = await fetch(url, {
    method,
    headers: {
      "Content-Type": "application/json",
      Authorization: `Bearer ${localStorage.getItem("token")}`,
    },
    body: body ? JSON.stringify(body) : undefined,
  });

  let data;
  try {
    data = await res.json();
  } catch {
    data = { success: false, message: `Request failed (HTTP ${res.status}).` };
  }

  // Missing or expired login: send the user back to the login page
  if (res.status === 401 || data.message === "Invalid or expired token.") {
    localStorage.clear();
    window.location.href = "/auth/login";
  }
  return data;
}

// Shows a success or error message in the #message box
function showMessage(msg, type) {
  const el = document.getElementById("message");
  el.textContent = msg;
  el.className = `message ${type}`;
}

function hideMessage() {
  document.getElementById("message").className = "message hidden";
}

// Escapes user-written text before inserting it as HTML, so a review such as
// "<script>...</script>" is displayed as text instead of running (XSS).
function escapeHtml(text) {
  return String(text ?? "")
    .replace(/&/g, "&amp;")
    .replace(/</g, "&lt;")
    .replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;")
    .replace(/'/g, "&#39;");
}

// 4 -> ★★★★☆ (filled stars in gold, empty stars in grey)
function renderStars(rating) {
  const r = Math.max(0, Math.min(5, parseInt(rating) || 0));
  return `<span class="stars" title="${r} out of 5">` +
         `<span class="star-filled">${"★".repeat(r)}</span>` +
         `<span class="star-empty">${"☆".repeat(5 - r)}</span></span>`;
}

// "2026-03-04T08:30:16.000Z" -> "4/3/2026, 4:30:16 pm" (local time)
function formatDateTime(value) {
  return value ? new Date(value).toLocaleString("en-SG") : "-";
}

function getQueryParam(name) {
  return new URLSearchParams(window.location.search).get(name);
}

// Finds one of the logged-in member's reviews (used to pre-fill forms).
// Returns null if it isn't one of their reviews.
async function findMyReview(reviewId) {
  const data = await apiRequest("GET", "/api/review/retrieve/all");
  if (!data.success) return null;
  return data.reviews.find((r) => String(r.reviewId) === String(reviewId)) || null;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
