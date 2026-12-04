-- Eco Sor API: the phones that receive push notifications (Firebase Cloud Messaging) for a
-- signed-in person. The Employee and customer apps register their FCM token after sign-in and
-- remove it at sign-out. A token belongs to one person at a time: signing in as someone else on
-- the same phone moves it. Tokens FCM reports as no longer valid are deleted when a send fails.

CREATE TABLE "leads"."push_devices" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "user_id" text COLLATE "C" NOT NULL REFERENCES "leads"."lead_users"("id") ON DELETE CASCADE,
  "token" text COLLATE "C" NOT NULL,
  "platform" text COLLATE "C" NOT NULL,
  "app" text COLLATE "C" NOT NULL,
  "last_seen_at" timestamptz NOT NULL DEFAULT now(),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "push_devices_1_chk" CHECK ("platform" IN ('android', 'ios')),
  CONSTRAINT "push_devices_2_chk" CHECK ("app" IN ('employee', 'customer')),
  CONSTRAINT "push_devices_3_chk" CHECK (length("token") BETWEEN 20 AND 4096)
);
COMMENT ON TABLE "leads"."push_devices" IS 'Phones that receive push notifications (FCM registration tokens) for a signed-in Eco Sor user. One row per token; registering a token again moves it to the person now signed in.';
ALTER TABLE "leads"."push_devices" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "push_devices__set_updated_at" BEFORE UPDATE ON "leads"."push_devices" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX "push_devices_token_key" ON "leads"."push_devices" USING btree ("token");
CREATE INDEX "push_devices_user_id_idx" ON "leads"."push_devices" USING btree ("user_id");
CREATE INDEX "push_devices_company_id_idx" ON "leads"."push_devices" USING btree ("company_id");
REVOKE ALL ON "leads"."push_devices" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."push_devices" FROM %s', r); END IF; END LOOP; END $$;
