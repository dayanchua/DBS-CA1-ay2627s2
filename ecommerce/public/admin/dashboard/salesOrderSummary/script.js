// =============================================================
// Admin dashboard - Sales Order Summary
// (/admin/dashboard/salesOrderSummary)
//
// Calls GET /api/admin/dashboard/salesOrderSummary, which runs the
// get_sale_order_summary database function. ALL filtering, grouping,
// aggregation and sorting is done by that function; this script only
// sends the chosen options and displays the rows it returns.
// =============================================================

// The last successful result, kept for the CSV export
let lastResult = { groupBy: "none", rows: [] };

document.addEventListener("DOMContentLoaded", () => {
  const token = localStorage.getItem("token");
  const role = localStorage.getItem("role");

  // Redirect non-admins away (the API also rejects them with verifyAdmin)
  if (!token || parseInt(role) !== 1) {
    window.location.href = "/auth/login";
    return;
  }

  const username = localStorage.getItem("username") || "Admin";
  document.getElementById("navUsername").textContent = username;

  // Dates start empty = all dates. (The starter's "last 6 months" default
  // would hide every seeded order, which are all from 2025.)
  renderHead("none");
  loadSummary();
});

function formatDate(date) {
  return date.toISOString().split("T")[0];
}

// =============================================================
// Formatting helpers (display only - no calculations)
// =============================================================
const fmt = {
  money: (v) => (v === null || v === undefined ? "–" : `S$${parseFloat(v).toFixed(2)}`),
  number: (v) => (v === null || v === undefined ? "–" : String(parseFloat(v))),
  date: (v) =>
    v
      ? new Date(v).toLocaleDateString("en-SG", { day: "2-digit", month: "short", year: "numeric" })
      : "–",
  gender: (v) => (v === "M" ? "Male" : v === "F" ? "Female" : v || "–"),
  text: (v) => (v === null || v === undefined || v === "" ? "–" : String(v)),
};

function escapeHtml(text) {
  return String(text ?? "")
    .replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;")
    .replace(/"/g, "&quot;").replace(/'/g, "&#39;");
}

const STATUS_CLASS = {
  COMPLETED: "status-completed",
  PACKING: "status-packing",
  CANCELLED: "status-cancelled",
};

const statusBadge = (s) =>
  s ? `<span class="status-badge ${STATUS_CLASS[s] || ""}">${escapeHtml(s)}</span>` : "–";
const categoryBadge = (c) =>
  c ? `<span class="status-badge category-badge">${escapeHtml(c)}</span>` : "–";

// A table column: label, plain text (used for CSV) and optional HTML
const col = (label, text, html) => ({ label, text, html: html || ((r) => escapeHtml(text(r))) });

const COL = {
  orderId:     col("Order ID", (r) => `#${r.orderId}`, (r) => `<strong>#${r.orderId}</strong>`),
  orderDate:   col("Order Date", (r) => fmt.date(r.orderDate)),
  latestOrder: col("Latest Order", (r) => fmt.date(r.orderDate)),
  customer:    col("Customer Name", (r) => fmt.text(r.customerName)),
  gender:      col("Gender", (r) => fmt.gender(r.gender)),
  product:     col("Product Name", (r) => fmt.text(r.productName)),
  category:    col("Category", (r) => fmt.text(r.category), (r) => categoryBadge(r.category)),
  qty:         col("Qty", (r) => fmt.number(r.quantity)),
  units:       col("Units Sold", (r) => fmt.number(r.quantity)),
  unitPrice:   col("Unit Price", (r) => fmt.money(r.unitPrice)),
  total:       col("Total Amount", (r) => fmt.money(r.totalAmount), (r) => `<strong>${fmt.money(r.totalAmount)}</strong>`),
  revenue:     col("Revenue", (r) => fmt.money(r.totalAmount), (r) => `<strong>${fmt.money(r.totalAmount)}</strong>`),
  spending:    col("Total Spending", (r) => fmt.money(r.totalAmount), (r) => `<strong>${fmt.money(r.totalAmount)}</strong>`),
  status:      col("Status", (r) => fmt.text(r.status), (r) => statusBadge(r.status)),
  orders:      col("Orders", (r) => fmt.number(r.orderCount)),
  customers:   col("Customers", (r) => fmt.number(r.customerCount)),
  aov:         col("Avg Order Value", (r) => fmt.money(r.avgOrderValue)),
};
const groupCol = (label, html) => col(label, (r) => fmt.text(r.groupLabel), html);

// Which columns to show for each "Summarise By" option
const VIEWS = {
  none:      { name: "order lines", columns: [COL.orderId, COL.orderDate, COL.customer, COL.gender, COL.product, COL.category, COL.qty, COL.unitPrice, COL.total, COL.status] },
  order:     { name: "orders",      columns: [COL.orderId, COL.orderDate, COL.customer, COL.gender, COL.status, col("Units", (r) => fmt.number(r.quantity)), COL.total] },
  product:   { name: "products",    columns: [groupCol("Product Name"), COL.category, COL.unitPrice, COL.units, COL.orders, COL.customers, COL.revenue, COL.latestOrder] },
  category:  { name: "categories",  columns: [groupCol("Category", (r) => categoryBadge(r.groupLabel)), COL.units, COL.orders, COL.customers, COL.revenue, COL.aov] },
  member:    { name: "members",     columns: [groupCol("Customer Name"), COL.gender, COL.orders, COL.units, COL.spending, COL.aov, COL.latestOrder] },
  gender:    { name: "genders",     columns: [groupCol("Gender"), COL.customers, COL.orders, COL.units, COL.spending, COL.aov] },
  age_group: { name: "age groups",  columns: [groupCol("Age Group"), COL.customers, COL.orders, COL.units, COL.spending, COL.aov] },
  month:     { name: "months",      columns: [groupCol("Month"), COL.orders, COL.customers, COL.units, COL.revenue, COL.aov] },
  status:    { name: "statuses",    columns: [groupCol("Status", (r) => statusBadge(r.groupLabel)), COL.orders, COL.customers, COL.units, COL.total] },
};

const viewFor = (groupBy) => VIEWS[groupBy] || VIEWS.none;

// =============================================================
// Load the summary: read the filters, call the API, show the
// table and the stat cards
// =============================================================
async function loadSummary() {
  const token = localStorage.getItem("token");
  const msgEl = document.getElementById("message");
  msgEl.className = "message hidden";

  const filters = {
    startDate:   document.getElementById("startDate").value,
    endDate:     document.getElementById("endDate").value,
    productType: document.getElementById("productCategory").value,
    sortBy:      document.getElementById("sortBy").value,
    gender:      document.getElementById("genderFilter").value,
    status:      document.getElementById("statusFilter").value,
    ageGroup:    document.getElementById("ageGroupFilter").value,
    groupBy:     document.getElementById("groupBy").value,
    limit:       document.getElementById("limitFilter").value,
  };

  // Only send the options that were chosen
  const params = new URLSearchParams();
  Object.entries(filters).forEach(([key, value]) => {
    if (value) params.append(key, value);
  });

  renderHead(filters.groupBy);
  showLoadingRows();

  try {
    const res = await fetch(`/api/admin/dashboard/salesOrderSummary?${params.toString()}`, {
      headers: { Authorization: `Bearer ${token}` },
    });
    const data = await res.json();

    // Expired login, or not an admin
    if (res.status === 401 || data.message === "Invalid or expired token.") {
      localStorage.clear();
      window.location.href = "/auth/login";
      return;
    }

    if (data.success) {
      lastResult = { groupBy: data.groupBy, rows: data.data };
      renderTable(data.data);
      updateStatCards(data.summary);
    } else {
      // Validation message from get_sale_order_summary,
      // e.g. "Start date (...) cannot be after end date (...)."
      showMessage(msgEl, data.message || "Failed to load data.", "error");
      lastResult = { groupBy: filters.groupBy, rows: [] };
      clearTable();
    }
  } catch (err) {
    showMessage(msgEl, "Server error. Please try again.", "error");
    clearTable();
  }
}

// Sets the table headers for the chosen "Summarise By" option
function renderHead(groupBy) {
  const head = document.getElementById("summaryTableHead");
  head.innerHTML = `<tr>${viewFor(groupBy).columns.map((c) => `<th>${c.label}</th>`).join("")}</tr>`;
}

// =============================================================
// Render the rows returned by get_sale_order_summary
// =============================================================
function renderTable(rows) {
  const tbody = document.getElementById("summaryTableBody");
  const countEl = document.getElementById("resultCount");
  const view = viewFor(lastResult.groupBy);

  countEl.textContent =
    `${rows.length} record${rows.length !== 1 ? "s" : ""} found` +
    (lastResult.groupBy !== "none" ? ` · grouped by ${view.name}` : "");

  if (rows.length === 0) {
    tbody.innerHTML = `
      <tr>
        <td colspan="${view.columns.length}" class="table-placeholder">
          <div class="placeholder-content">
            <div class="placeholder-icon">🔍</div>
            <p>No records match your filter criteria.</p>
          </div>
        </td>
      </tr>`;
    return;
  }

  tbody.innerHTML = rows
    .map((row) => `<tr>${view.columns.map((c) => `<td>${c.html(row)}</td>`).join("")}</tr>`)
    .join("");
}

// =============================================================
// Stat cards. The totals come from the database ('overall'
// grouping of get_sale_order_summary with the same filters), so
// they are correct whatever "Summarise By" and "Show Top" are set to.
// =============================================================
function updateStatCards(summary) {
  document.getElementById("statTotalOrders").textContent = fmt.number(summary.orderCount);
  document.getElementById("statTotalRevenue").textContent = fmt.money(summary.totalAmount);
  document.getElementById("statTotalCustomers").textContent = fmt.number(summary.customerCount);
  document.getElementById("statAvgOrder").textContent = fmt.money(summary.avgOrderValue);
}

function showLoadingRows() {
  const tbody = document.getElementById("summaryTableBody");
  const columns = viewFor(document.getElementById("groupBy").value).columns.length;
  document.getElementById("resultCount").textContent = "Loading...";

  tbody.innerHTML = Array(6).fill(0).map(() => `
    <tr class="loading-row">
      ${Array(columns).fill(0).map(() => `
        <td><div class="loading-cell" style="width:${60 + Math.random() * 40}%"></div></td>
      `).join("")}
    </tr>`).join("");
}

function clearTable() {
  const tbody = document.getElementById("summaryTableBody");
  const countEl = document.getElementById("resultCount");
  const columns = viewFor(document.getElementById("groupBy").value).columns.length;
  countEl.textContent = "No data loaded";
  tbody.innerHTML = `
    <tr>
      <td colspan="${columns}" class="table-placeholder">
        <div class="placeholder-content">
          <div class="placeholder-icon">📊</div>
          <p>Use the filters above and click <strong>Search</strong> to load data.</p>
        </div>
      </td>
    </tr>`;

  // Reset stat cards
  ["statTotalOrders", "statTotalRevenue", "statTotalCustomers", "statAvgOrder"]
    .forEach((id) => {
      document.getElementById(id).textContent = "–";
    });
}

function resetFilters() {
  document.getElementById("startDate").value = "";
  document.getElementById("endDate").value = "";
  document.getElementById("productCategory").value = "";
  document.getElementById("sortBy").value = "order_date";
  document.getElementById("genderFilter").value = "";
  document.getElementById("statusFilter").value = "";
  document.getElementById("ageGroupFilter").value = "";
  document.getElementById("groupBy").value = "none";
  document.getElementById("limitFilter").value = "";

  lastResult = { groupBy: "none", rows: [] };
  renderHead("none");
  clearTable();
  document.getElementById("message").className = "message hidden";
}

// =============================================================
// Export the current results as a CSV file
// (same columns and values as the table on screen)
// =============================================================
function exportCSV() {
  const msgEl = document.getElementById("message");
  if (lastResult.rows.length === 0) {
    showMessage(msgEl, "No data to export. Please search first.", "error");
    return;
  }

  const columns = viewFor(lastResult.groupBy).columns;

  // Quote a value if it contains a comma, quote or line break
  const csvCell = (value) => {
    const s = String(value ?? "");
    return /[",\r\n]/.test(s) ? `"${s.replace(/"/g, '""')}"` : s;
  };

  const lines = [
    columns.map((c) => csvCell(c.label.toUpperCase())).join(","),
    ...lastResult.rows.map((row) => columns.map((c) => csvCell(c.text(row))).join(",")),
  ];

  // ﻿ (BOM) makes Excel read the file as UTF-8
  const blob = new Blob(["﻿" + lines.join("\r\n")], { type: "text/csv;charset=utf-8;" });
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = `sales_order_summary_${lastResult.groupBy}_${formatDate(new Date())}.csv`;
  document.body.appendChild(link);
  link.click();
  document.body.removeChild(link);
  URL.revokeObjectURL(link.href);

  showMessage(msgEl, `Exported ${lastResult.rows.length} row(s) to CSV.`, "success");
}

function showMessage(el, msg, type) {
  el.textContent = msg;
  el.className = `message ${type}`;
}

function logout() {
  localStorage.clear();
  window.location.href = "/auth/login";
}
