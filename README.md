# HydroMax Shop: ST0525 DBS CA1

An online shop for stainless steel bottles built with **Node.js / Express** and **PostgreSQL**.
On top of the starter code, this project adds:

1. **Review management**: members review products from their completed orders (create, view, update, delete).
2. **Comment management**: members comment on reviews, reply to comments (nested to any depth) and delete their own comments.
3. **Admin dashboard**: sales order summary with filtering, grouping, sorting, stat cards and CSV export.

All validation, access control and data logic is in **PostgreSQL stored procedures and functions**.
The Node.js back end only passes values to the database and returns its results or error messages.

---

## Prerequisites

| Software | Version used |
|---|---|
| Node.js (with npm) | v22 |
| PostgreSQL | 18 |
| pgAdmin 4 | any recent version |

---

## Setup

### 1. Create the database
In pgAdmin, create a database named **`ecommerce`**.

### 2. Run the SQL files in this order
Open each file from the `ecommerce/` folder in pgAdmin's Query Tool on the `ecommerce` database and run it (F5):

| # | File | What it does |
|---|---|---|
| 1 | `CreateDbTable.sql` | Starter tables (member, member_role, product, sale_order, sale_order_item) |
| 2 | `SeedData.sql` | Starter data |
| 3 | `CreateReviewComment.sql` | **New** `review` and `comment` tables, constraints and indexes |
| 4 | `SeedReviewComment.sql` | Sample reviews and comments (nested replies) |
| 5 | `ReviewProcedures.sql` | Review procedures and functions |
| 6 | `CommentProcedures.sql` | Comment procedures and functions |
| 7 | `DashboardFunctions.sql` | `get_sale_order_summary` |

> Re-running `CreateDbTable.sql` drops the starter tables with CASCADE, which also removes the
> review/comment foreign keys. If you reset the database, run **all 7 files again in order**.

`functions_&_stored_procedures.sql` (in the repository root) is the pgAdmin export of all
functions and stored procedures, as required by the brief.

### 3. Configure the environment
```
cd ecommerce
copy .env.example .env        (Windows)   /   cp .env.example .env   (macOS/Linux)
```
Edit `.env` and set your PostgreSQL password (`DB_PASSWORD`) and any random string for `JWT_SECRET`.

### 4. Install and run
```
npm install
npm start          (or: npm run dev   to restart automatically on changes)
```
Open **http://localhost:3000**.

---

## Test accounts

| Username | Role | Password |
|---|---|---|
| `admin` | ADMIN | `password` |
| `johnsmith` | USER | `password` |
| `janetaylor` | USER | `password` |
| `mikewong` | USER | `password` |

> **Note:** `SeedData.sql` says the password is `Password1!`, but the bcrypt hash it stores is for
> **`password`**. `SeedData.sql` is starter code and has not been changed, so use `password`.

Useful data for testing (from the seed data):
- johnsmith has **completed** orders containing products 1, 3, 5, 11 and 17 (products 1 and 5 already reviewed).
- mikewong's only order with product 4 is still **PACKING**, and davidtan's only order with product 9 was **CANCELLED**, so neither can review those products.
- Product **5** (HydroMax Sport 600ml) has two reviews with nested comment threads.

---

## Pages

| Page | URL | Login |
|---|---|---|
| Login / Register | `/auth/login`, `/auth/register` | none |
| Products, and single product with reviews and comments | `/product/retrieve/`, `/product/retrieve/?productId=5` | member |
| Create review | `/review/create/` | member |
| My reviews | `/review/retrieve/all/` | member |
| Update review | `/review/update/?reviewId=6` | member (own review) |
| Delete review | `/review/delete/?reviewId=6` | member (own review) |
| Sales order summary dashboard | `/admin/dashboard/salesOrderSummary/` | **admin** |

---

## API routes

All routes need a JWT (`Authorization: Bearer <token>`) from `POST /api/auth/login`.
The member ID always comes from the token, never from the request body.

| Method | Route | Database object |
|---|---|---|
| POST | `/api/review/create` | `CALL create_review` |
| GET | `/api/review/retrieve/all` | `get_reviews` |
| PUT | `/api/review/update/:reviewId` | `CALL update_review` |
| DELETE | `/api/review/delete/:reviewId` | `CALL delete_review` |
| GET | `/api/product/retrieve/:id` | product + `get_product_reviews` |
| POST | `/api/comment/create` | `CALL create_comment` |
| GET | `/api/comment/retrieve/:reviewId` | `get_comments` |
| DELETE | `/api/comment/delete/:commentId` | `CALL delete_comment` |
| GET | `/api/admin/dashboard/salesOrderSummary` (admin only) | `get_sale_order_summary` |

---

## Database objects

### Tables added
- **`review`**: one review per member per product (`UNIQUE (member_id, product_id)`), rating 1–5 (`CHECK`),
  `created_at` / `updated_at` ("Last Updated").
- **`comment`**: belongs to one review (`ON DELETE CASCADE`). `parent_comment_id` references another
  comment, so replies can be nested to any depth. A composite foreign key `(parent_comment_id, review_id)`
  keeps every reply on the same review as its parent. `is_deleted` supports soft delete.

### Procedures and functions
| Name | Type | File | Purpose |
|---|---|---|---|
| `create_review` | procedure | ReviewProcedures.sql | Create a review, only for a product in one of the member's **COMPLETED** orders, once per product |
| `update_review` | procedure | ReviewProcedures.sql | Update own review (rating and/or text), keeping unchanged fields |
| `delete_review` | procedure | ReviewProcedures.sql | Delete own review **and all its comments** |
| `get_reviews` | function | ReviewProcedures.sql | All reviews of a member |
| `get_product_reviews` | function | ReviewProcedures.sql | All reviews of a product (for the product page) |
| `create_comment` | procedure | CommentProcedures.sql | Comment or reply. The review author cannot post a top-level comment but may reply to other members |
| `get_comments` | function | CommentProcedures.sql | Comment thread of a review (recursive CTE, with depth) |
| `delete_comment` | procedure | CommentProcedures.sql | Delete own comment. Soft delete if it has replies, otherwise hard delete |
| `get_sale_order_summary` | function | DashboardFunctions.sql | Dashboard data: joins member, sale_order, sale_order_item and product, then filters, groups/aggregates and sorts |

Each procedure or function can be run directly in pgAdmin, for example:
```sql
CALL create_review(2, 3, 4, 'Sturdy and keeps drinks cold');
SELECT * FROM get_comments(2);
SELECT * FROM get_sale_order_summary(p_status => 'COMPLETED', p_group_by => 'product',
                                     p_sort_by => 'total_quantity', p_limit => 5);
```

### Error handling
The procedures raise errors with a specific SQLSTATE, and `utils/dbErrorHandler.js` maps each one
to an HTTP status. The database's message is shown to the user.

| Raised when | SQLSTATE | HTTP |
|---|---|---|
| Invalid input | `P0001` | 400 |
| Not found | `P0002` (no_data_found) | 404 |
| Not allowed (not the owner / not eligible) | `42501` (insufficient_privilege) | 403 |
| Duplicate review | `23505` (unique_violation) | 409 |

---

## Project structure (files added or changed)
```
functions_&_stored_procedures.sql     pgAdmin export of all functions/procedures
ecommerce/
  CreateReviewComment.sql, SeedReviewComment.sql
  ReviewProcedures.sql, CommentProcedures.sql, DashboardFunctions.sql
  app.js                              mounts the review, comment and dashboard routes
  routes/       reviews.js, comments.js, dashboard.js
  controllers/  reviewController.js, commentController.js, dashboardController.js, productController.js
  models/       reviewModel.js, commentModel.js, dashboardModel.js, productModel.js
  utils/        dbErrorHandler.js
  config/       database.js           fixed: timestamps were returned as {} instead of dates
  public/review/                      create, retrieve/all, update, delete pages + common.js, review.css
  public/product/retrieve/            single product view with reviews and nested comments
  public/admin/dashboard/salesOrderSummary/   dashboard page
```

## Notes
- `public/admin/dashboard/salesOrderSummary/oldscript.js` is part of the starter code and is **not used**.
- `CreateDbTable.sql` and `SeedData.sql` are unchanged from the starter code, as the brief requires.
