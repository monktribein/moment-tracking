-- Product price, and the customer's review of a closed complaint.
-- Every new column is nullable: existing rows stay valid and older code keeps working.

-- Products: the price shown in the product list (rupees). NULL = not set yet.
ALTER TABLE "leads"."products" ADD COLUMN IF NOT EXISTS "price" double precision;
DO $$ BEGIN
  ALTER TABLE "leads"."products" ADD CONSTRAINT "products_price_chk" CHECK ("price" IS NULL OR "price" >= 0);
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
COMMENT ON COLUMN "leads"."products"."price" IS 'Price of the product in rupees (what distributors pay). NULL means no price set yet.';

-- Complaints: after the service is closed the customer rates it (1-5 stars) and writes a few lines.
ALTER TABLE "leads"."complaints" ADD COLUMN IF NOT EXISTS "feedback_rating" double precision;
ALTER TABLE "leads"."complaints" ADD COLUMN IF NOT EXISTS "feedback_comment" text COLLATE "C";
ALTER TABLE "leads"."complaints" ADD COLUMN IF NOT EXISTS "feedback_at" timestamptz;
DO $$ BEGIN
  ALTER TABLE "leads"."complaints" ADD CONSTRAINT "complaints_feedback_rating_chk"
    CHECK ("feedback_rating" IS NULL OR ("feedback_rating" BETWEEN 1 AND 5 AND "feedback_rating" = trunc("feedback_rating")));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
COMMENT ON COLUMN "leads"."complaints"."feedback_rating" IS 'The customer''s rating of the closed service, 1 to 5 stars. NULL until they review it.';
COMMENT ON COLUMN "leads"."complaints"."feedback_comment" IS 'The customer''s review of the closed service, in their own words (a few lines).';
COMMENT ON COLUMN "leads"."complaints"."feedback_at" IS 'When the customer last saved their review.';
