-- The invoice of a distributor's order, kept as it was made (seller, buyer, lines, tax). Only adds a column; no data is changed or removed.
ALTER TABLE "leads"."purchase_requests" ADD COLUMN IF NOT EXISTS "invoice" jsonb;
ALTER TABLE "leads"."purchase_requests" DROP CONSTRAINT IF EXISTS "purchase_requests_invoice_chk";
ALTER TABLE "leads"."purchase_requests" ADD CONSTRAINT "purchase_requests_invoice_chk" CHECK ("invoice" IS NULL OR (jsonb_typeof("invoice") = 'object' AND "invoice" ? 'number'));
CREATE UNIQUE INDEX IF NOT EXISTS "purchase_requests_company_id_invoice_no_key" ON "leads"."purchase_requests" USING btree ("company_id", ("invoice" ->> 'number')) WHERE "invoice" IS NOT NULL;
COMMENT ON COLUMN "leads"."purchase_requests"."invoice" IS 'The invoice made in the system (number INV-YYYY-NNNNNN), frozen when made. Its number is also in external_invoice_ref.';
