-- The web dashboard (platform and app 'web') and the distributor app (app 'distributor') register for push
-- too. The API already took 'web', but these rules refused the row. Only widens what is allowed; no data is
-- changed or removed.
ALTER TABLE "leads"."push_devices" DROP CONSTRAINT IF EXISTS "push_devices_1_chk";
ALTER TABLE "leads"."push_devices" ADD CONSTRAINT "push_devices_1_chk" CHECK ("platform" IN ('android', 'ios', 'web'));
ALTER TABLE "leads"."push_devices" DROP CONSTRAINT IF EXISTS "push_devices_2_chk";
ALTER TABLE "leads"."push_devices" ADD CONSTRAINT "push_devices_2_chk" CHECK ("app" IN ('employee', 'customer', 'field', 'distributor', 'web'));
