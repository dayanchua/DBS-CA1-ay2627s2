const { query } = require("../config/database");

// Calls get_sale_order_summary with every filter / grouping / sorting option.
// All filtering, grouping, aggregation and sorting happens in the function;
// this only passes the values through (NULL = not used).
const getSaleOrderSummary = async ({
  startDate, endDate, gender, productType, status, ageGroup, groupBy, sortBy, limit,
}) => {
  const result = await query(
    `SELECT * FROM public.get_sale_order_summary(
       p_start_date   => $1::date,
       p_end_date     => $2::date,
       p_gender       => $3,
       p_product_type => $4,
       p_status       => $5,
       p_age_group    => $6,
       p_group_by     => $7,
       p_sort_by      => $8,
       p_limit        => $9::integer)`,
    [startDate, endDate, gender, productType, status, ageGroup, groupBy, sortBy, limit]
  );
  return result.rows;
};

module.exports = { getSaleOrderSummary };
