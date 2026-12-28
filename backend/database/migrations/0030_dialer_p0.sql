-- Bizwoke Nova / Eco Sor Dialer P0 tables:
--   dialer_campaigns, dialer_leads, dialer_dnc, dialer_permits,
--   dialer_call_attempts, dialer_call_events.
-- All multi-tenant (company_id) with RLS enabled, matching existing Eco Sor SQL tables.

CREATE TABLE IF NOT EXISTS "leads"."dialer_campaigns" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "name" text COLLATE "C" NOT NULL,
  "status" text COLLATE "C" NOT NULL DEFAULT 'active',
  "purpose" text COLLATE "C" NOT NULL DEFAULT 'sales',
  "assignment_mode" text COLLATE "C" NOT NULL DEFAULT 'manual',
  "call_window_start" text COLLATE "C" NOT NULL DEFAULT '09:00',
  "call_window_end" text COLLATE "C" NOT NULL DEFAULT '20:00',
  "allow_manual_dial" boolean NOT NULL DEFAULT true,
  "mask_numbers" boolean NOT NULL DEFAULT true,
  "created_by" text COLLATE "C",
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "dialer_campaigns_1_chk" CHECK ("status" IN ('active', 'paused', 'closed')),
  CONSTRAINT "dialer_campaigns_2_chk" CHECK ("purpose" IN ('sales', 'followup', 'service', 'survey')),
  CONSTRAINT "dialer_campaigns_3_chk" CHECK ("assignment_mode" IN ('manual', 'round_robin')),
  CONSTRAINT "dialer_campaigns_4_chk" CHECK ("call_window_start" ~ '^\d{2}:\d{2}$' AND "call_window_end" ~ '^\d{2}:\d{2}$')
);
ALTER TABLE "leads"."dialer_campaigns" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_campaigns__set_updated_at" ON "leads"."dialer_campaigns";
CREATE TRIGGER "dialer_campaigns__set_updated_at" BEFORE UPDATE ON "leads"."dialer_campaigns" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX IF NOT EXISTS "dialer_campaigns_company_status_idx" ON "leads"."dialer_campaigns" USING btree ("company_id", "status");
REVOKE ALL ON "leads"."dialer_campaigns" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_campaigns" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."dialer_leads" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "campaign_id" text COLLATE "C" NOT NULL REFERENCES "leads"."dialer_campaigns"("id") ON DELETE CASCADE,
  "assigned_employee_id" text COLLATE "C" REFERENCES "leads"."employees"("id"),
  "distributor_id" text COLLATE "C" REFERENCES "leads"."distributors"("id"),
  "name" text COLLATE "C" NOT NULL,
  "phone" text COLLATE "C" NOT NULL,
  "phone_masked" text COLLATE "C" NOT NULL,
  "city" text COLLATE "C",
  "category" text COLLATE "C",
  "source" text COLLATE "C" NOT NULL DEFAULT 'manual',
  "status" text COLLATE "C" NOT NULL DEFAULT 'new',
  "attempt_count" double precision NOT NULL DEFAULT 0,
  "last_disposition" text COLLATE "C",
  "last_note" text COLLATE "C",
  "last_called_at" timestamptz,
  "next_followup_at" timestamptz,
  "version" double precision NOT NULL DEFAULT 1,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "dialer_leads_1_chk" CHECK ("status" IN ('new', 'queued', 'attempted', 'connected', 'followup', 'converted', 'dnc', 'closed')),
  CONSTRAINT "dialer_leads_2_chk" CHECK ("attempt_count" >= 0)
);
ALTER TABLE "leads"."dialer_leads" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_leads__set_updated_at" ON "leads"."dialer_leads";
CREATE TRIGGER "dialer_leads__set_updated_at" BEFORE UPDATE ON "leads"."dialer_leads" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX IF NOT EXISTS "dialer_leads_campaign_phone_key" ON "leads"."dialer_leads" USING btree ("company_id", "campaign_id", "phone");
CREATE INDEX IF NOT EXISTS "dialer_leads_assigned_idx" ON "leads"."dialer_leads" USING btree ("company_id", "assigned_employee_id", "status");
CREATE INDEX IF NOT EXISTS "dialer_leads_campaign_idx" ON "leads"."dialer_leads" USING btree ("company_id", "campaign_id", "status");
REVOKE ALL ON "leads"."dialer_leads" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_leads" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."dialer_dnc" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "phone" text COLLATE "C" NOT NULL,
  "reason" text COLLATE "C",
  "source" text COLLATE "C" NOT NULL DEFAULT 'admin',
  "created_by" text COLLATE "C",
  "active" boolean NOT NULL DEFAULT true,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "dialer_dnc_1_chk" CHECK ("source" IN ('agent_disposition', 'admin', 'customer_request'))
);
ALTER TABLE "leads"."dialer_dnc" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_dnc__set_updated_at" ON "leads"."dialer_dnc";
CREATE TRIGGER "dialer_dnc__set_updated_at" BEFORE UPDATE ON "leads"."dialer_dnc" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX IF NOT EXISTS "dialer_dnc_company_phone_key" ON "leads"."dialer_dnc" USING btree ("company_id", "phone") WHERE "active" = true;
REVOKE ALL ON "leads"."dialer_dnc" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_dnc" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."dialer_permits" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "employee_id" text COLLATE "C" NOT NULL REFERENCES "leads"."employees"("id"),
  "lead_id" text COLLATE "C" REFERENCES "leads"."dialer_leads"("id") ON DELETE SET NULL,
  "campaign_id" text COLLATE "C" REFERENCES "leads"."dialer_campaigns"("id") ON DELETE SET NULL,
  "attempt_id" text COLLATE "C" NOT NULL,
  "phone" text COLLATE "C" NOT NULL,
  "origin" text COLLATE "C" NOT NULL,
  "status" text COLLATE "C" NOT NULL DEFAULT 'issued',
  "deny_reason" text COLLATE "C",
  "expires_at" timestamptz NOT NULL,
  "consumed_at" timestamptz,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "dialer_permits_1_chk" CHECK ("origin" IN ('assigned', 'manual')),
  CONSTRAINT "dialer_permits_2_chk" CHECK ("status" IN ('issued', 'consumed', 'expired', 'denied'))
);
ALTER TABLE "leads"."dialer_permits" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_permits__set_updated_at" ON "leads"."dialer_permits";
CREATE TRIGGER "dialer_permits__set_updated_at" BEFORE UPDATE ON "leads"."dialer_permits" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX IF NOT EXISTS "dialer_permits_attempt_key" ON "leads"."dialer_permits" USING btree ("company_id", "attempt_id");
CREATE INDEX IF NOT EXISTS "dialer_permits_emp_idx" ON "leads"."dialer_permits" USING btree ("company_id", "employee_id", "created_at" DESC);
REVOKE ALL ON "leads"."dialer_permits" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_permits" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."dialer_call_attempts" (
  "id" text COLLATE "C" PRIMARY KEY,
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "employee_id" text COLLATE "C" NOT NULL REFERENCES "leads"."employees"("id"),
  "lead_id" text COLLATE "C" REFERENCES "leads"."dialer_leads"("id") ON DELETE SET NULL,
  "campaign_id" text COLLATE "C" REFERENCES "leads"."dialer_campaigns"("id") ON DELETE SET NULL,
  "distributor_id" text COLLATE "C" REFERENCES "leads"."distributors"("id") ON DELETE SET NULL,
  "permit_id" text COLLATE "C" REFERENCES "leads"."dialer_permits"("id") ON DELETE SET NULL,
  "device_id" text COLLATE "C",
  "origin" text COLLATE "C" NOT NULL,
  "direction" text COLLATE "C" NOT NULL DEFAULT 'out',
  "phone_masked" text COLLATE "C" NOT NULL,
  "state" text COLLATE "C" NOT NULL DEFAULT 'created',
  "technical_result" text COLLATE "C",
  "disposition_code" text COLLATE "C",
  "notes" text COLLATE "C",
  "duration_sec" double precision,
  "started_at" timestamptz NOT NULL DEFAULT now(),
  "ended_at" timestamptz,
  "next_followup_at" timestamptz,
  "synced_at" timestamptz,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "dialer_call_attempts_1_chk" CHECK ("origin" IN ('assigned', 'manual')),
  CONSTRAINT "dialer_call_attempts_2_chk" CHECK ("direction" IN ('out', 'in')),
  CONSTRAINT "dialer_call_attempts_3_chk" CHECK ("state" IN ('created', 'permitted', 'launch_requested', 'observed', 'ended', 'reconciled', 'failed', 'cancelled')),
  CONSTRAINT "dialer_call_attempts_4_chk" CHECK ("technical_result" IS NULL OR "technical_result" IN ('connected_evidence', 'no_connect_evidence', 'busy', 'missed', 'failed', 'unknown')),
  CONSTRAINT "dialer_call_attempts_5_chk" CHECK ("disposition_code" IS NULL OR "disposition_code" IN ('interested', 'not_interested', 'follow_up', 'wrong_number', 'no_response', 'dnc_request', 'converted_reported', 'other'))
);
ALTER TABLE "leads"."dialer_call_attempts" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_call_attempts__set_updated_at" ON "leads"."dialer_call_attempts";
CREATE TRIGGER "dialer_call_attempts__set_updated_at" BEFORE UPDATE ON "leads"."dialer_call_attempts" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX IF NOT EXISTS "dialer_call_attempts_emp_idx" ON "leads"."dialer_call_attempts" USING btree ("company_id", "employee_id", "started_at" DESC);
CREATE INDEX IF NOT EXISTS "dialer_call_attempts_lead_idx" ON "leads"."dialer_call_attempts" USING btree ("company_id", "lead_id", "started_at" DESC);
CREATE INDEX IF NOT EXISTS "dialer_call_attempts_camp_idx" ON "leads"."dialer_call_attempts" USING btree ("company_id", "campaign_id", "started_at" DESC);
REVOKE ALL ON "leads"."dialer_call_attempts" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_call_attempts" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."dialer_call_events" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "attempt_id" text COLLATE "C" NOT NULL REFERENCES "leads"."dialer_call_attempts"("id") ON DELETE CASCADE,
  "event_id" text COLLATE "C" NOT NULL,
  "device_id" text COLLATE "C" NOT NULL,
  "local_seq" double precision NOT NULL DEFAULT 0,
  "event_type" text COLLATE "C" NOT NULL,
  "captured_at" timestamptz NOT NULL,
  "payload" jsonb,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb
);
ALTER TABLE "leads"."dialer_call_events" ENABLE ROW LEVEL SECURITY;
DROP TRIGGER IF EXISTS "dialer_call_events__set_updated_at" ON "leads"."dialer_call_events";
CREATE TRIGGER "dialer_call_events__set_updated_at" BEFORE UPDATE ON "leads"."dialer_call_events" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX IF NOT EXISTS "dialer_call_events_event_key" ON "leads"."dialer_call_events" USING btree ("company_id", "event_id");
CREATE INDEX IF NOT EXISTS "dialer_call_events_attempt_idx" ON "leads"."dialer_call_events" USING btree ("company_id", "attempt_id", "local_seq");
REVOKE ALL ON "leads"."dialer_call_events" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."dialer_call_events" FROM %s', r); END IF; END LOOP; END $$;
