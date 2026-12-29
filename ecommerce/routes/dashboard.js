const express = require("express");
const router = express.Router();
const dashboardController = require("../controllers/dashboardController");
const { verifyToken, verifyAdmin } = require("../middleware/auth");

// Admin only: must be logged in (verifyToken) AND have the ADMIN role (verifyAdmin)
router.get("/salesOrderSummary", verifyToken, verifyAdmin, dashboardController.getSaleOrderSummary);

module.exports = router;
