-- Company announcements sent by an admin to all (or some roles of) the company's users.
-- Each recipient also gets a row in leads.notifications (event admin_announcement), which is
-- pushed to their phones through the existing push_devices / PushService (0013).
-- (An earlier draft of this file also created leads.device_tokens and push_* columns on
-- notifications; the code no longer uses them. See 0016 for how those are carried over.)
CREATE TABLE "leads"."announcements" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "title" text COLLATE "C" NOT NULL,
  "body" text COLLATE "C" NOT NULL DEFAULT '',
  "roles" text[] NOT NULL DEFAULT '{}',
  "recipient_count" double precision NOT NULL DEFAULT 0,
  "created_by_id" text COLLATE "C",
  "created_by_name" text COLLATE "C" NOT NULL DEFAULT '',
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "announcements_1_chk" CHECK (length("title") BETWEEN 1 AND 200),
  CONSTRAINT "announcements_2_chk" CHECK (length("body") <= 2000)
);
COMMENT ON TABLE "leads"."announcements" IS 'Admin announcements; each recipient also gets a row in leads.notifications (event admin_announcement).';
ALTER TABLE "leads"."announcements" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "announcements__set_updated_at" BEFORE UPDATE ON "leads"."announcements" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE INDEX "announcements_company_id_created_at_idx" ON "leads"."announcements" USING btree ("company_id", "created_at" DESC);
REVOKE ALL ON "leads"."announcements" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."announcements" FROM %s', r); END IF; END LOOP; END $$;
