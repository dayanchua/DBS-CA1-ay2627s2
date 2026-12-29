const dashboardModel = require("../models/dashboardModel");
const { handleDbError } = require("../utils/dbErrorHandler");

// Empty query-string values ("") mean "not selected" -> NULL in the database
const emptyToNull = (value) =>
  value === undefined || value === "" ? null : value;

// GET /api/admin/dashboard/salesOrderSummary
//   ?startDate=2025-01-01&endDate=2025-01-31&gender=F&productType=Sports%20Bottle
//   &status=COMPLETED&ageGroup=25-34&groupBy=product&sortBy=total_amount&limit=5
//
// Returns:
//   data    - the rows for the chosen grouping (the results table)
//   summary - totals for the same filters (the stat cards), from the
//             function's 'overall' grouping
const getSaleOrderSummary = async (req, res) => {
  const filters = {
    startDate:   emptyToNull(req.query.startDate),
    endDate:     emptyToNull(req.query.endDate),
    gender:      emptyToNull(req.query.gender),
    productType: emptyToNull(req.query.productType),
    status:      emptyToNull(req.query.status),
    ageGroup:    emptyToNull(req.query.ageGroup),
  };

  try {
    const [rows, overall] = await Promise.all([
      dashboardModel.getSaleOrderSummary({
        ...filters,
        groupBy: emptyToNull(req.query.groupBy),
        sortBy:  emptyToNull(req.query.sortBy),
        limit:   emptyToNull(req.query.limit),
      }),
      dashboardModel.getSaleOrderSummary({ ...filters, groupBy: "overall" }),
    ]);

    // No matching orders -> 'overall' returns no row; report zeros
    const summary = overall[0] || {
      orderCount: 0, customerCount: 0, quantity: 0, totalAmount: 0, avgOrderValue: 0,
    };

    res.json({
      success: true,
      groupBy: emptyToNull(req.query.groupBy) || "none",
      count: rows.length,
      summary,
      data: rows,
    });
  } catch (err) {
    handleDbError(res, err);
  }
};

module.exports = { getSaleOrderSummary };
