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
  "22007": 400, // invalid_datetime_format     - e.g. "abc" sent for a date
  "22008": 400, // datetime_field_overflow     - e.g. "2025-13-45"
};

// These are raised by PostgreSQL itself (not our procedures), so their
// messages are technical; replace them with readable ones.
const FRIENDLY_MESSAGES = {
  "22P02": "Invalid input. Please check that IDs and numbers are entered correctly.",
  "22007": "Invalid date. Please use the format YYYY-MM-DD.",
  "22008": "Invalid date. Please check the day and month.",
};

const handleDbError = (res, err) => {
  const status = DB_ERROR_STATUS[err.code];

  if (status) {
    const message = FRIENDLY_MESSAGES[err.code] || err.message;
    return res.status(status).json({ success: false, message });
  }

  // Anything else is unexpected: log it, but don't leak details to the user
  console.error(err);
  return res.status(500).json({ success: false, message: "Server error." });
};

module.exports = { handleDbError };
