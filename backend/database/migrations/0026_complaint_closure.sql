-- Complaints raised by a distributor or dealer for their customer, and dealers as a kind of distributor.
-- Closing order (enforced by the API): resolved -> the customer's rating -> OTP on the customer's
-- WhatsApp -> the engineer, distributor or dealer enters it -> closed.

ALTER TABLE "leads"."complaints" ADD COLUMN IF NOT EXISTS "distributor_id" text COLLATE "C" REFERENCES "leads"."distributors"("id");
CREATE INDEX IF NOT EXISTS "complaints_distributor_id_created_at_idx" ON "leads"."complaints" USING btree ("distributor_id", "created_at" DESC);
COMMENT ON COLUMN "leads"."complaints"."distributor_id" IS 'The distributor or dealer who raised the complaint for the customer. NULL when the customer (or staff) raised it.';
COMMENT ON COLUMN "leads"."complaints"."feedback_rating" IS 'The customer''s rating of the service, 1 to 5 stars. Required (given after resolved_at) before the complaint can be closed.';

ALTER TABLE "leads"."distributors" ADD COLUMN IF NOT EXISTS "partner_type" text COLLATE "C" DEFAULT 'distributor';
DO $$ BEGIN
  ALTER TABLE "leads"."distributors" ADD CONSTRAINT "distributors_partner_type_chk" CHECK ("partner_type" IN ('distributor', 'dealer'));
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
COMMENT ON COLUMN "leads"."distributors"."partner_type" IS 'distributor or dealer. Both use the same portal: orders, and complaints for their customers.';
