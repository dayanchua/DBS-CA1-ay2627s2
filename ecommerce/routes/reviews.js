const express = require("express");
const router = express.Router();
const reviewController = require("../controllers/reviewController");
const { verifyToken } = require("../middleware/auth");

// All review routes require a logged-in member
router.post("/create",             verifyToken, reviewController.createReview);
router.get("/retrieve/all",        verifyToken, reviewController.getReviews);
router.put("/update/:reviewId",    verifyToken, reviewController.updateReview);
router.delete("/delete/:reviewId", verifyToken, reviewController.deleteReview);

module.exports = router;
