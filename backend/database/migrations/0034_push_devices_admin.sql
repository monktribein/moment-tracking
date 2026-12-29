-- The Admin app (app 'admin') registers for push too. Only widens what is allowed; no data is changed or removed.
ALTER TABLE "leads"."push_devices" DROP CONSTRAINT IF EXISTS "push_devices_2_chk";
ALTER TABLE "leads"."push_devices" ADD CONSTRAINT "push_devices_2_chk" CHECK ("app" IN ('employee', 'customer', 'field', 'distributor', 'web', 'admin'));
