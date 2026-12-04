-- Push notifications (Firebase Cloud Messaging): device tokens, push delivery on the
-- notification history, and company announcements.

-- One row per physical device token. A user may have many devices; a token belongs to
-- exactly one user at a time (signing in on a shared phone moves it), so fcm_token is unique.
CREATE TABLE "leads"."device_tokens" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "user_id" text COLLATE "C" NOT NULL REFERENCES "leads"."lead_users"("id") ON DELETE CASCADE,
  "fcm_token" text COLLATE "C" NOT NULL,
  "platform" text COLLATE "C" NOT NULL DEFAULT 'android',
  "app" text COLLATE "C" NOT NULL DEFAULT 'field',
  "last_seen_at" timestamptz NOT NULL DEFAULT now(),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "device_tokens_1_chk" CHECK ("platform" IN ('android', 'ios', 'web')),
  CONSTRAINT "device_tokens_2_chk" CHECK (length("fcm_token") BETWEEN 20 AND 4096)
);
COMMENT ON TABLE "leads"."device_tokens" IS 'Firebase Cloud Messaging registration tokens of each user''s devices. Invalid tokens are deleted when FCM rejects them.';
ALTER TABLE "leads"."device_tokens" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "device_tokens__set_updated_at" BEFORE UPDATE ON "leads"."device_tokens" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX "device_tokens_fcm_token_key" ON "leads"."device_tokens" USING btree ("fcm_token");
CREATE INDEX "device_tokens_user_id_last_seen_at_idx" ON "leads"."device_tokens" USING btree ("user_id", "last_seen_at" DESC);
CREATE INDEX "device_tokens_company_id_idx" ON "leads"."device_tokens" USING btree ("company_id");
REVOKE ALL ON "leads"."device_tokens" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."device_tokens" FROM %s', r); END IF; END LOOP; END $$;

-- Push delivery outcome on each notification (history stays in leads.notifications).
ALTER TABLE "leads"."notifications" ADD COLUMN IF NOT EXISTS "push_status" text COLLATE "C";
ALTER TABLE "leads"."notifications" ADD COLUMN IF NOT EXISTS "push_sent_count" double precision NOT NULL DEFAULT 0;
ALTER TABLE "leads"."notifications" ADD COLUMN IF NOT EXISTS "push_error" text COLLATE "C";
ALTER TABLE "leads"."notifications" ADD CONSTRAINT "notifications_3_chk" CHECK ("push_status" IS NULL OR "push_status" IN ('pending', 'sent', 'failed', 'no_device', 'disabled'));
COMMENT ON COLUMN "leads"."notifications"."push_status" IS 'FCM delivery: pending, sent, failed, no_device (user has no registered device) or disabled (push not configured). NULL for in-app only.';

-- Company announcements sent by an admin to all (or some roles of) the company's users.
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
