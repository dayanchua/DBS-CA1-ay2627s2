// Maps PostgreSQL error codes (SQLSTATE) raised by our stored procedures
// and constraints to HTTP status codes. The database decides WHAT is wrong;
// this only decides HOW to report it.
const DB_ERROR_STATUS = {
  P0001: 400,   // raise_exception        - invalid input (RAISE EXCEPTION default)
  P0002: 404,   // no_data_found          - member / product / review not found
  "42501": 403, // insufficient_privilege - not the owner / not eligible
  "23505": 409, // unique_violation       - already reviewed
  "23514": 400, // check_violation        - a CHECK constraint backstop fired
  "23503": 400, // foreign_key_violation  - referenced row missing
  "22P02": 400, // invalid_text_representation - e.g. "abc" sent for an integer
};

const handleDbError = (res, err) => {
  const status = DB_ERROR_STATUS[err.code];

  if (status) {
    // 22P02 is raised by PostgreSQL itself (not our procedure), so its
    // message is technical; replace it with a readable one.
    const message =
      err.code === "22P02"
        ? "Invalid input. Please check that IDs and rating are numbers."
        : err.message;
    return res.status(status).json({ success: false, message });
  }

  // Anything else is unexpected: log it, but don't leak details to the user
  console.error(err);
  return res.status(500).json({ success: false, message: "Server error." });
};

module.exports = { handleDbError };
