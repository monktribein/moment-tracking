-- Warranty tracking: a warranty period per product model, why a registered product's warranty is
-- in its state, the bill a customer sends for checking, and the last expiry reminder sent.
ALTER TABLE "leads"."products" ADD COLUMN IF NOT EXISTS "warranty_months" integer;
ALTER TABLE "leads"."products" DROP CONSTRAINT IF EXISTS "products_warranty_months_chk";
ALTER TABLE "leads"."products" ADD CONSTRAINT "products_warranty_months_chk" CHECK ("warranty_months" IS NULL OR "warranty_months" BETWEEN 1 AND 240);

ALTER TABLE "leads"."customer_products"
  ADD COLUMN IF NOT EXISTS "warranty_reason" text COLLATE "C",
  ADD COLUMN IF NOT EXISTS "warranty_note" text COLLATE "C",
  ADD COLUMN IF NOT EXISTS "warranty_reminder_stage" integer;
