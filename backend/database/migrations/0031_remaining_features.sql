-- Remaining Eco Sor core gaps + Dialer P1 features:
--   1. customer_products.warranty_end_date (YYYY-MM-DD)
--   2. dialer_campaigns sequential dial & recording flags; sim_account_id on permits/attempts
--   3. dialer_pipelines, dialer_opportunities, dialer_agent_presence, dialer_recordings

ALTER TABLE "leads"."customer_products"
  ADD COLUMN IF NOT EXISTS "warranty_end_date" text COLLATE "C";

ALTER TABLE "leads"."customer_products"
  DROP CONSTRAINT IF EXISTS "customer_products_warranty_end_chk";
ALTER TABLE "leads"."customer_products"
  ADD CONSTRAINT "customer_products_warranty_end_chk"
  CHECK ("warranty_end_date" IS NULL OR "warranty_end_date" ~ '^\d{4}-\d{2}-\d{2}$');

ALTER TABLE "leads"."dialer_campaigns"
  ADD COLUMN IF NOT EXISTS "enable_sequential_dial" boolean NOT NULL DEFAULT false,
  ADD COLUMN IF NOT EXISTS "sequential_countdown_sec" double precision NOT NULL DEFAULT 4,
  ADD COLUMN IF NOT EXISTS "enable_recording" boolean NOT NULL DEFAULT false;

ALTER TABLE "leads"."dialer_permits"
  ADD COLUMN IF NOT EXISTS "sim_account_id" text COLLATE "C";

ALTER TABLE "leads"."dialer_call_attempts"
  ADD COLUMN IF NOT EXISTS "sim_account_id" text COLLATE "C";

CREATE TABLE IF NOT EXISTS "leads"."dialer_pipelines" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "name" text COLLATE "C" NOT NULL,
  "stages" jsonb NOT NULL DEFAULT '[{"code":"new","name":"New","order":1},{"code":"contacted","name":"Contacted","order":2},{"code":"qualified","name":"Qualified","order":3},{"code":"proposal","name":"Proposal","order":4},{"code":"won","name":"Won","order":5},{"code":"lost","name":"Lost","order":6}]'::jsonb,
  "active" boolean NOT NULL DEFAULT true,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb
);
ALTER TABLE "leads"."dialer_pipelines" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_pipelines__set_updated_at" ON "leads"."dialer_pipelines";
CREATE TRIGGER "dialer_pipelines__set_updated_at" BEFORE UPDATE ON "leads"."dialer_pipelines" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX IF NOT EXISTS "dialer_pipelines_company_idx" ON "leads"."dialer_pipelines" USING btree ("company_id");
REVOKE ALL ON "leads"."dialer_pipelines" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_pipelines" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."dialer_opportunities" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "pipeline_id" text COLLATE "C" NOT NULL REFERENCES "leads"."dialer_pipelines"("id") ON DELETE CASCADE,
  "lead_id" text COLLATE "C" REFERENCES "leads"."dialer_leads"("id") ON DELETE SET NULL,
  "owner_employee_id" text COLLATE "C" REFERENCES "leads"."employees"("id"),
  "title" text COLLATE "C" NOT NULL,
  "stage_code" text COLLATE "C" NOT NULL DEFAULT 'new',
  "amount" double precision NOT NULL DEFAULT 0,
  "currency" text COLLATE "C" NOT NULL DEFAULT 'INR',
  "status" text COLLATE "C" NOT NULL DEFAULT 'open',
  "won_ref" text COLLATE "C",
  "lost_reason" text COLLATE "C",
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "dialer_opportunities_1_chk" CHECK ("status" IN ('open', 'won', 'lost')),
  CONSTRAINT "dialer_opportunities_2_chk" CHECK ("amount" >= 0)
);
ALTER TABLE "leads"."dialer_opportunities" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_opportunities__set_updated_at" ON "leads"."dialer_opportunities";
CREATE TRIGGER "dialer_opportunities__set_updated_at" BEFORE UPDATE ON "leads"."dialer_opportunities" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX IF NOT EXISTS "dialer_opportunities_company_idx" ON "leads"."dialer_opportunities" USING btree ("company_id", "status", "stage_code");
REVOKE ALL ON "leads"."dialer_opportunities" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_opportunities" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."dialer_agent_presence" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "employee_id" text COLLATE "C" NOT NULL REFERENCES "leads"."employees"("id") ON DELETE CASCADE,
  "status" text COLLATE "C" NOT NULL DEFAULT 'online',
  "active_attempt_id" text COLLATE "C",
  "last_heartbeat_at" timestamptz NOT NULL DEFAULT now(),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "dialer_agent_presence_1_chk" CHECK ("status" IN ('online', 'idle', 'on_call', 'break', 'offline'))
);
ALTER TABLE "leads"."dialer_agent_presence" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_agent_presence__set_updated_at" ON "leads"."dialer_agent_presence";
CREATE TRIGGER "dialer_agent_presence__set_updated_at" BEFORE UPDATE ON "leads"."dialer_agent_presence" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX IF NOT EXISTS "dialer_agent_presence_emp_key" ON "leads"."dialer_agent_presence" USING btree ("company_id", "employee_id");
REVOKE ALL ON "leads"."dialer_agent_presence" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_agent_presence" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."dialer_recordings" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "attempt_id" text COLLATE "C" NOT NULL REFERENCES "leads"."dialer_call_attempts"("id") ON DELETE CASCADE,
  "employee_id" text COLLATE "C" NOT NULL REFERENCES "leads"."employees"("id"),
  "object_key" text COLLATE "C" NOT NULL,
  "duration_sec" double precision NOT NULL DEFAULT 0,
  "consent_confirmed" boolean NOT NULL DEFAULT false,
  "status" text COLLATE "C" NOT NULL DEFAULT 'ready',
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "dialer_recordings_1_chk" CHECK ("status" IN ('ready', 'deleted', 'rejected'))
);
ALTER TABLE "leads"."dialer_recordings" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_recordings__set_updated_at" ON "leads"."dialer_recordings";
CREATE TRIGGER "dialer_recordings__set_updated_at" BEFORE UPDATE ON "leads"."dialer_recordings" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX IF NOT EXISTS "dialer_recordings_attempt_idx" ON "leads"."dialer_recordings" USING btree ("company_id", "attempt_id");
REVOKE ALL ON "leads"."dialer_recordings" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_recordings" FROM %s', r); END IF; END LOOP; END $$;
