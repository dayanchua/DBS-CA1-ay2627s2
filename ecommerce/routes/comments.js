const express = require("express");
const router = express.Router();
const commentController = require("../controllers/commentController");
const { verifyToken } = require("../middleware/auth");

// All comment routes require a logged-in member
router.post("/create",               verifyToken, commentController.createComment);
router.get("/retrieve/:reviewId",    verifyToken, commentController.getComments);
router.delete("/delete/:commentId",  verifyToken, commentController.deleteComment);

module.exports = router;
