-- One-time codes for a field agent's visit to a lead's shop, and the note an engineer gets with a job.
--   visit:  sent to the customer, who reads it out; the agent types it in while updating the lead.
--   review: sent to the customer, who types it in their own app together with their rating.
-- Only a bcrypt hash is stored, never the code. Registration and password codes stay in mobile_otps,
-- complaint-closure codes in otp_verifications.

CREATE TABLE IF NOT EXISTS "leads"."lead_otps" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "lead_id" text COLLATE "C" NOT NULL REFERENCES "leads"."leads"("id") ON DELETE CASCADE,
  "purpose" text COLLATE "C" NOT NULL,
  "mobile" text COLLATE "C" NOT NULL,
  "requested_by" text COLLATE "C" NOT NULL,
  "otp_hash" text COLLATE "C" NOT NULL,
  "expires_at" timestamptz NOT NULL,
  "attempts" double precision NOT NULL DEFAULT 0,
  "max_attempts" double precision NOT NULL DEFAULT 5,
  "verified_at" timestamptz,
  "invalidated_at" timestamptz,
  "delivery_status" text COLLATE "C" NOT NULL DEFAULT 'pending',
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "lead_otps_1_chk" CHECK ("purpose" IN ('visit', 'review')),
  CONSTRAINT "lead_otps_2_chk" CHECK ("mobile" ~ '^[0-9]{10}$'),
  CONSTRAINT "lead_otps_3_chk" CHECK ("delivery_status" IN ('pending', 'sent', 'failed')),
  CONSTRAINT "lead_otps_4_chk" CHECK ("attempts" >= 0 AND "attempts" <= "max_attempts"),
  CONSTRAINT "lead_otps_5_chk" CHECK (length("otp_hash") >= 32)
);
COMMENT ON TABLE "leads"."lead_otps" IS 'One-time codes sent by WhatsApp to a lead''s customer: to confirm a field agent''s visit, or the review the customer gives in their app. Hash only; expiry, attempt and send limits are enforced by the API.';
COMMENT ON COLUMN "leads"."lead_otps"."requested_by" IS 'lead_users.id of the field agent (visit) or the customer (review) who asked for the code; only they can use it.';
ALTER TABLE "leads"."lead_otps" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "lead_otps__set_updated_at" ON "leads"."lead_otps";
CREATE TRIGGER "lead_otps__set_updated_at" BEFORE UPDATE ON "leads"."lead_otps" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX IF NOT EXISTS "lead_otps_lead_id_created_at_idx" ON "leads"."lead_otps" USING btree ("lead_id", "created_at" DESC);
CREATE INDEX IF NOT EXISTS "lead_otps_mobile_created_at_idx" ON "leads"."lead_otps" USING btree ("mobile", "created_at" DESC);
CREATE UNIQUE INDEX IF NOT EXISTS "lead_otps_lead_id_purpose_key" ON "leads"."lead_otps" USING btree ("lead_id", "purpose") WHERE "verified_at" IS NULL AND "invalidated_at" IS NULL;
REVOKE ALL ON "leads"."lead_otps" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."lead_otps" FROM %s', r); END IF; END LOOP; END $$;

-- The customer app lists the visits a phone number was asked to review.
CREATE INDEX IF NOT EXISTS "leads_company_id_review_phone_idx" ON "leads"."leads" USING btree ("company_id", ("review" ->> 'phone')) WHERE "review" IS NOT NULL;

-- What the engineer should know for the visit. A reassignment keeps its reason in "reason", so the note needs its own place.
ALTER TABLE "leads"."complaint_assignments" ADD COLUMN IF NOT EXISTS "note" text COLLATE "C";
COMMENT ON COLUMN "leads"."complaint_assignments"."note" IS 'Note for the engineer, given when assigning. NULL on rows from before this column (there "reason" holds the note of a first assignment).';
