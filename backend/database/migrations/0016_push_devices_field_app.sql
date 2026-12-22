-- One push system: leads.push_devices (0013) now also holds the Movement Tracking field app's
-- phones (app = 'field'). Only widens what is allowed; no data is changed or removed.
ALTER TABLE "leads"."push_devices" DROP CONSTRAINT IF EXISTS "push_devices_2_chk";
ALTER TABLE "leads"."push_devices" ADD CONSTRAINT "push_devices_2_chk" CHECK ("app" IN ('employee', 'customer', 'field'));

-- A database that already ran the earlier draft of 0012 has leads.device_tokens: carry its
-- phones over (once; an existing token is left alone). The old table is kept, unused.
DO $$
BEGIN
  IF to_regclass('leads.device_tokens') IS NOT NULL THEN
    EXECUTE $q$
      INSERT INTO "leads"."push_devices" ("company_id", "user_id", "token", "platform", "app", "last_seen_at", "created_at")
      SELECT d."company_id", d."user_id", d."fcm_token", CASE WHEN d."platform" = 'ios' THEN 'ios' ELSE 'android' END, 'field', d."last_seen_at", d."created_at"
        FROM "leads"."device_tokens" d
       WHERE length(d."fcm_token") BETWEEN 20 AND 4096
      ON CONFLICT ("token") DO NOTHING
    $q$;
  END IF;
END $$;
