-- Pharma edition (companies.industry = 'pharma'), phase 1: the field force.
--   pharma_stockists, pharma_chemists, pharma_doctors  the people the field force calls on
--   pharma_products                                    the pharmaceutical product master
--   pharma_visits                                      GPS-stamped calls on a doctor, chemist or stockist
--   pharma_dcrs                                        the Daily Call Report: one per employee per day, built from the day's visits
--   pharma_tour_plans, pharma_tour_plan_days           the Monthly Tour Plan and its days
-- Conventions follow 0004: schema "leads", text COLLATE "C" ids, dates as 'YYYY-MM-DD' text,
-- numbers as double precision, enums as text + CHECK, RLS on, no grants to anon/authenticated.
-- No patient data is stored anywhere here (blueprint section 19).

-- ---------------------------------------------------------------- stockists
CREATE TABLE "leads"."pharma_stockists" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "firm_name" text COLLATE "C" NOT NULL,
  "kind" text COLLATE "C" NOT NULL DEFAULT 'stockist',
  "contact_person" text COLLATE "C",
  "mobile" text COLLATE "C",
  "email" text COLLATE "C",
  "gstin" text COLLATE "C",
  "drug_licence_no" text COLLATE "C",
  "address" text COLLATE "C",
  "city" text COLLATE "C",
  "state" text COLLATE "C",
  "pin" text COLLATE "C",
  "territory" text COLLATE "C",
  "lat" double precision,
  "lng" double precision,
  "assigned_employee_id" text COLLATE "C" REFERENCES "leads"."employees"("id"),
  "notes" text COLLATE "C",
  "is_active" boolean NOT NULL DEFAULT true,
  "created_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "pharma_stockists_1_chk" CHECK ("kind" IN ('stockist', 'super_stockist', 'distributor', 'cnf')),
  CONSTRAINT "pharma_stockists_2_chk" CHECK ("gstin" IS NULL OR "gstin" ~ '^[0-9A-Z]{15}$'),
  CONSTRAINT "pharma_stockists_3_chk" CHECK ("pin" IS NULL OR "pin" ~ '^[0-9]{6}$'),
  CONSTRAINT "pharma_stockists_4_chk" CHECK (("lat" IS NULL) = ("lng" IS NULL))
);
COMMENT ON TABLE "leads"."pharma_stockists" IS 'Pharma edition: stockists, super stockists, distributors and C&F agents the company sells through (primary sales). assigned_employee_id is the field employee who looks after them.';
ALTER TABLE "leads"."pharma_stockists" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "pharma_stockists__set_updated_at" BEFORE UPDATE ON "leads"."pharma_stockists" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX "pharma_stockists_company_id_firm_name_idx" ON "leads"."pharma_stockists" USING btree ("company_id", "firm_name");
CREATE INDEX "pharma_stockists_company_id_is_active_idx" ON "leads"."pharma_stockists" USING btree ("company_id", "is_active");
CREATE INDEX "pharma_stockists_assigned_employee_id_idx" ON "leads"."pharma_stockists" USING btree ("assigned_employee_id");
CREATE INDEX "pharma_stockists_created_by_idx" ON "leads"."pharma_stockists" USING btree ("created_by");
REVOKE ALL ON "leads"."pharma_stockists" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."pharma_stockists" FROM %s', r); END IF; END LOOP; END $$;

-- ---------------------------------------------------------------- chemists
CREATE TABLE "leads"."pharma_chemists" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "firm_name" text COLLATE "C" NOT NULL,
  "contact_person" text COLLATE "C",
  "mobile" text COLLATE "C",
  "email" text COLLATE "C",
  "drug_licence_no" text COLLATE "C",
  "gstin" text COLLATE "C",
  "address" text COLLATE "C",
  "city" text COLLATE "C",
  "state" text COLLATE "C",
  "pin" text COLLATE "C",
  "lat" double precision,
  "lng" double precision,
  "category" text COLLATE "C",
  "stockist_id" text COLLATE "C" REFERENCES "leads"."pharma_stockists"("id"),
  "assigned_employee_id" text COLLATE "C" REFERENCES "leads"."employees"("id"),
  "notes" text COLLATE "C",
  "is_active" boolean NOT NULL DEFAULT true,
  "created_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "pharma_chemists_1_chk" CHECK ("gstin" IS NULL OR "gstin" ~ '^[0-9A-Z]{15}$'),
  CONSTRAINT "pharma_chemists_2_chk" CHECK ("pin" IS NULL OR "pin" ~ '^[0-9]{6}$'),
  CONSTRAINT "pharma_chemists_3_chk" CHECK (("lat" IS NULL) = ("lng" IS NULL))
);
COMMENT ON TABLE "leads"."pharma_chemists" IS 'Pharma edition: chemists (medical stores). stockist_id is the stockist that supplies them (secondary sales); assigned_employee_id is the MR who calls on them.';
ALTER TABLE "leads"."pharma_chemists" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "pharma_chemists__set_updated_at" BEFORE UPDATE ON "leads"."pharma_chemists" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX "pharma_chemists_company_id_firm_name_idx" ON "leads"."pharma_chemists" USING btree ("company_id", "firm_name");
CREATE INDEX "pharma_chemists_company_id_is_active_idx" ON "leads"."pharma_chemists" USING btree ("company_id", "is_active");
CREATE INDEX "pharma_chemists_stockist_id_idx" ON "leads"."pharma_chemists" USING btree ("stockist_id");
CREATE INDEX "pharma_chemists_assigned_employee_id_idx" ON "leads"."pharma_chemists" USING btree ("assigned_employee_id");
CREATE INDEX "pharma_chemists_created_by_idx" ON "leads"."pharma_chemists" USING btree ("created_by");
REVOKE ALL ON "leads"."pharma_chemists" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."pharma_chemists" FROM %s', r); END IF; END LOOP; END $$;

-- ---------------------------------------------------------------- doctors
CREATE TABLE "leads"."pharma_doctors" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "name" text COLLATE "C" NOT NULL,
  "qualification" text COLLATE "C",
  "specialization" text COLLATE "C",
  "clinic_name" text COLLATE "C",
  "registration_no" text COLLATE "C",
  "mobile" text COLLATE "C",
  "email" text COLLATE "C",
  "address" text COLLATE "C",
  "city" text COLLATE "C",
  "state" text COLLATE "C",
  "pin" text COLLATE "C",
  "lat" double precision,
  "lng" double precision,
  "category" text COLLATE "C",
  "visits_per_month" double precision NOT NULL DEFAULT 1,
  "preferred_time" text COLLATE "C",
  "assigned_employee_id" text COLLATE "C" REFERENCES "leads"."employees"("id"),
  "notes" text COLLATE "C",
  "is_active" boolean NOT NULL DEFAULT true,
  "created_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "pharma_doctors_1_chk" CHECK ("visits_per_month" >= 0 AND "visits_per_month" <= 31),
  CONSTRAINT "pharma_doctors_2_chk" CHECK ("pin" IS NULL OR "pin" ~ '^[0-9]{6}$'),
  CONSTRAINT "pharma_doctors_3_chk" CHECK (("lat" IS NULL) = ("lng" IS NULL))
);
COMMENT ON TABLE "leads"."pharma_doctors" IS 'Pharma edition: doctors as professional contacts (Doctor CRM). No patient data. category is company-defined (e.g. A/B/C); visits_per_month is the planned call frequency used for coverage.';
ALTER TABLE "leads"."pharma_doctors" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "pharma_doctors__set_updated_at" BEFORE UPDATE ON "leads"."pharma_doctors" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX "pharma_doctors_company_id_name_idx" ON "leads"."pharma_doctors" USING btree ("company_id", "name");
CREATE INDEX "pharma_doctors_company_id_is_active_idx" ON "leads"."pharma_doctors" USING btree ("company_id", "is_active");
CREATE INDEX "pharma_doctors_assigned_employee_id_idx" ON "leads"."pharma_doctors" USING btree ("assigned_employee_id");
CREATE INDEX "pharma_doctors_created_by_idx" ON "leads"."pharma_doctors" USING btree ("created_by");
REVOKE ALL ON "leads"."pharma_doctors" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."pharma_doctors" FROM %s', r); END IF; END LOOP; END $$;

-- ---------------------------------------------------------------- products
CREATE TABLE "leads"."pharma_products" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "product_code" text COLLATE "C" NOT NULL,
  "name" text COLLATE "C" NOT NULL,
  "composition" text COLLATE "C",
  "strength" text COLLATE "C",
  "dosage_form" text COLLATE "C" NOT NULL DEFAULT 'tablet',
  "therapeutic_category" text COLLATE "C",
  "pack_size" text COLLATE "C",
  "mrp" double precision,
  "ptr" double precision,
  "description" text COLLATE "C",
  "is_active" boolean NOT NULL DEFAULT true,
  "created_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "pharma_products_1_chk" CHECK ("dosage_form" IN ('tablet', 'capsule', 'syrup', 'suspension', 'injection', 'ointment', 'cream', 'gel', 'drops', 'powder', 'sachet', 'inhaler', 'spray', 'other')),
  CONSTRAINT "pharma_products_2_chk" CHECK ("mrp" IS NULL OR "mrp" >= 0),
  CONSTRAINT "pharma_products_3_chk" CHECK ("ptr" IS NULL OR "ptr" >= 0)
);
COMMENT ON TABLE "leads"."pharma_products" IS 'Pharma edition: the pharmaceutical product master (brand, composition, strength, dosage form, pack, MRP and PTR, the price to retailer).';
ALTER TABLE "leads"."pharma_products" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "pharma_products__set_updated_at" BEFORE UPDATE ON "leads"."pharma_products" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX "pharma_products_company_id_product_code_key" ON "leads"."pharma_products" USING btree ("company_id", "product_code");
CREATE INDEX "pharma_products_company_id_name_idx" ON "leads"."pharma_products" USING btree ("company_id", "name");
CREATE INDEX "pharma_products_created_by_idx" ON "leads"."pharma_products" USING btree ("created_by");
REVOKE ALL ON "leads"."pharma_products" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."pharma_products" FROM %s', r); END IF; END LOOP; END $$;

-- ---------------------------------------------------------------- visits
CREATE TABLE "leads"."pharma_visits" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "employee_id" text COLLATE "C" NOT NULL REFERENCES "leads"."employees"("id"),
  "visit_date" text COLLATE "C" NOT NULL,
  "party_type" text COLLATE "C" NOT NULL,
  "doctor_id" text COLLATE "C" REFERENCES "leads"."pharma_doctors"("id"),
  "chemist_id" text COLLATE "C" REFERENCES "leads"."pharma_chemists"("id"),
  "stockist_id" text COLLATE "C" REFERENCES "leads"."pharma_stockists"("id"),
  "lat" double precision NOT NULL,
  "lng" double precision NOT NULL,
  "accuracy" double precision,
  "distance_m" double precision,
  "checkin_at" timestamptz NOT NULL,
  "products_detailed" text[] COLLATE "C" NOT NULL DEFAULT '{}'::text[],
  "samples" jsonb NOT NULL DEFAULT '[]'::jsonb,
  "joint_employee_id" text COLLATE "C" REFERENCES "leads"."employees"("id"),
  "feedback" text COLLATE "C",
  "next_followup_date" text COLLATE "C",
  "client_ref" text COLLATE "C",
  "created_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "pharma_visits_1_chk" CHECK ("party_type" IN ('doctor', 'chemist', 'stockist')),
  CONSTRAINT "pharma_visits_2_chk" CHECK (
    ("party_type" = 'doctor' AND "doctor_id" IS NOT NULL AND "chemist_id" IS NULL AND "stockist_id" IS NULL) OR
    ("party_type" = 'chemist' AND "chemist_id" IS NOT NULL AND "doctor_id" IS NULL AND "stockist_id" IS NULL) OR
    ("party_type" = 'stockist' AND "stockist_id" IS NOT NULL AND "doctor_id" IS NULL AND "chemist_id" IS NULL)),
  CONSTRAINT "pharma_visits_3_chk" CHECK ("visit_date" ~ '^\d{4}-\d{2}-\d{2}$'),
  CONSTRAINT "pharma_visits_4_chk" CHECK ("lat" BETWEEN -90 AND 90 AND "lng" BETWEEN -180 AND 180),
  CONSTRAINT "pharma_visits_5_chk" CHECK ("joint_employee_id" IS NULL OR "joint_employee_id" <> "employee_id"),
  CONSTRAINT "pharma_visits_6_chk" CHECK (jsonb_typeof("samples") = 'array'),
  CONSTRAINT "pharma_visits_7_chk" CHECK ("next_followup_date" IS NULL OR "next_followup_date" ~ '^\d{4}-\d{2}-\d{2}$')
);
COMMENT ON TABLE "leads"."pharma_visits" IS 'Pharma edition: one call on a doctor, chemist or stockist, GPS-stamped at the time it is recorded. distance_m is how far the GPS fix was from the party''s saved location, when it has one. samples is [{productId, quantity}]. client_ref makes an offline retry idempotent.';
ALTER TABLE "leads"."pharma_visits" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "pharma_visits__set_updated_at" BEFORE UPDATE ON "leads"."pharma_visits" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX "pharma_visits_company_id_visit_date_idx" ON "leads"."pharma_visits" USING btree ("company_id", "visit_date");
CREATE INDEX "pharma_visits_employee_id_visit_date_idx" ON "leads"."pharma_visits" USING btree ("employee_id", "visit_date");
CREATE INDEX "pharma_visits_doctor_id_idx" ON "leads"."pharma_visits" USING btree ("doctor_id");
CREATE INDEX "pharma_visits_chemist_id_idx" ON "leads"."pharma_visits" USING btree ("chemist_id");
CREATE INDEX "pharma_visits_stockist_id_idx" ON "leads"."pharma_visits" USING btree ("stockist_id");
CREATE INDEX "pharma_visits_joint_employee_id_idx" ON "leads"."pharma_visits" USING btree ("joint_employee_id");
CREATE INDEX "pharma_visits_created_by_idx" ON "leads"."pharma_visits" USING btree ("created_by");
CREATE UNIQUE INDEX "pharma_visits_employee_id_client_ref_key" ON "leads"."pharma_visits" USING btree ("employee_id", "client_ref") WHERE "client_ref" IS NOT NULL;
REVOKE ALL ON "leads"."pharma_visits" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."pharma_visits" FROM %s', r); END IF; END LOOP; END $$;

-- ---------------------------------------------------------------- daily call reports
CREATE TABLE "leads"."pharma_dcrs" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "employee_id" text COLLATE "C" NOT NULL REFERENCES "leads"."employees"("id"),
  "report_date" text COLLATE "C" NOT NULL,
  "work_type" text COLLATE "C" NOT NULL DEFAULT 'field',
  "area" text COLLATE "C",
  "remarks" text COLLATE "C",
  "doctor_calls" double precision NOT NULL DEFAULT 0,
  "chemist_calls" double precision NOT NULL DEFAULT 0,
  "stockist_calls" double precision NOT NULL DEFAULT 0,
  "status" text COLLATE "C" NOT NULL DEFAULT 'submitted',
  "submitted_at" timestamptz NOT NULL DEFAULT now(),
  "reviewed_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "reviewed_at" timestamptz,
  "review_note" text COLLATE "C",
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "pharma_dcrs_1_chk" CHECK ("report_date" ~ '^\d{4}-\d{2}-\d{2}$'),
  CONSTRAINT "pharma_dcrs_2_chk" CHECK ("work_type" IN ('field', 'meeting', 'training', 'admin', 'transit', 'leave', 'holiday', 'other')),
  CONSTRAINT "pharma_dcrs_3_chk" CHECK ("status" IN ('submitted', 'approved', 'rejected')),
  CONSTRAINT "pharma_dcrs_4_chk" CHECK ("status" = 'submitted' OR ("reviewed_by" IS NOT NULL AND "reviewed_at" IS NOT NULL))
);
COMMENT ON TABLE "leads"."pharma_dcrs" IS 'Pharma edition: the Daily Call Report. One per employee per day; the calls come from that day''s pharma_visits (the counts are a snapshot taken at submission). Once submitted the day''s visits are locked; a rejected DCR can be submitted again.';
ALTER TABLE "leads"."pharma_dcrs" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "pharma_dcrs__set_updated_at" BEFORE UPDATE ON "leads"."pharma_dcrs" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX "pharma_dcrs_employee_id_report_date_key" ON "leads"."pharma_dcrs" USING btree ("employee_id", "report_date");
CREATE INDEX "pharma_dcrs_company_id_report_date_idx" ON "leads"."pharma_dcrs" USING btree ("company_id", "report_date");
CREATE INDEX "pharma_dcrs_company_id_status_idx" ON "leads"."pharma_dcrs" USING btree ("company_id", "status");
CREATE INDEX "pharma_dcrs_reviewed_by_idx" ON "leads"."pharma_dcrs" USING btree ("reviewed_by");
REVOKE ALL ON "leads"."pharma_dcrs" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."pharma_dcrs" FROM %s', r); END IF; END LOOP; END $$;

-- ---------------------------------------------------------------- monthly tour plans
CREATE TABLE "leads"."pharma_tour_plans" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "employee_id" text COLLATE "C" NOT NULL REFERENCES "leads"."employees"("id"),
  "month" text COLLATE "C" NOT NULL,
  "status" text COLLATE "C" NOT NULL DEFAULT 'draft',
  "submitted_at" timestamptz,
  "reviewed_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "reviewed_at" timestamptz,
  "review_note" text COLLATE "C",
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "pharma_tour_plans_1_chk" CHECK ("month" ~ '^\d{4}-(0[1-9]|1[0-2])$'),
  CONSTRAINT "pharma_tour_plans_2_chk" CHECK ("status" IN ('draft', 'submitted', 'approved', 'rejected')),
  CONSTRAINT "pharma_tour_plans_3_chk" CHECK ("status" = 'draft' OR "submitted_at" IS NOT NULL)
);
COMMENT ON TABLE "leads"."pharma_tour_plans" IS 'Pharma edition: the Monthly Tour Plan. One per employee per month; draft -> submitted -> approved or rejected (a rejected plan is edited and submitted again). Planned against actual comes from pharma_visits.';
ALTER TABLE "leads"."pharma_tour_plans" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "pharma_tour_plans__set_updated_at" BEFORE UPDATE ON "leads"."pharma_tour_plans" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX "pharma_tour_plans_employee_id_month_key" ON "leads"."pharma_tour_plans" USING btree ("employee_id", "month");
CREATE INDEX "pharma_tour_plans_company_id_month_idx" ON "leads"."pharma_tour_plans" USING btree ("company_id", "month");
CREATE INDEX "pharma_tour_plans_company_id_status_idx" ON "leads"."pharma_tour_plans" USING btree ("company_id", "status");
CREATE INDEX "pharma_tour_plans_reviewed_by_idx" ON "leads"."pharma_tour_plans" USING btree ("reviewed_by");
REVOKE ALL ON "leads"."pharma_tour_plans" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."pharma_tour_plans" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE "leads"."pharma_tour_plan_days" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "plan_id" text COLLATE "C" NOT NULL REFERENCES "leads"."pharma_tour_plans"("id") ON DELETE CASCADE,
  "plan_date" text COLLATE "C" NOT NULL,
  "work_type" text COLLATE "C" NOT NULL DEFAULT 'field',
  "area" text COLLATE "C",
  "doctor_ids" text[] COLLATE "C" NOT NULL DEFAULT '{}'::text[],
  "chemist_ids" text[] COLLATE "C" NOT NULL DEFAULT '{}'::text[],
  "stockist_ids" text[] COLLATE "C" NOT NULL DEFAULT '{}'::text[],
  "joint_employee_id" text COLLATE "C" REFERENCES "leads"."employees"("id"),
  "notes" text COLLATE "C",
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "pharma_tour_plan_days_1_chk" CHECK ("plan_date" ~ '^\d{4}-\d{2}-\d{2}$'),
  CONSTRAINT "pharma_tour_plan_days_2_chk" CHECK ("work_type" IN ('field', 'meeting', 'training', 'admin', 'transit', 'leave', 'holiday', 'other'))
);
COMMENT ON TABLE "leads"."pharma_tour_plan_days" IS 'Pharma edition: one planned working day of a Monthly Tour Plan: the area and the doctors, chemists and stockists to call on, and a manager for joint working.';
ALTER TABLE "leads"."pharma_tour_plan_days" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "pharma_tour_plan_days__set_updated_at" BEFORE UPDATE ON "leads"."pharma_tour_plan_days" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX "pharma_tour_plan_days_plan_id_plan_date_key" ON "leads"."pharma_tour_plan_days" USING btree ("plan_id", "plan_date");
CREATE INDEX "pharma_tour_plan_days_company_id_idx" ON "leads"."pharma_tour_plan_days" USING btree ("company_id");
CREATE INDEX "pharma_tour_plan_days_joint_employee_id_idx" ON "leads"."pharma_tour_plan_days" USING btree ("joint_employee_id");
REVOKE ALL ON "leads"."pharma_tour_plan_days" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."pharma_tour_plan_days" FROM %s', r); END IF; END LOOP; END $$;
