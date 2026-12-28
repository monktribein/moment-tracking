-- The company Super Admin (leads.admin_users) receives notifications and browser pushes too, so
-- user_id may name either a lead_users row or an admin_users row: drop the lead_users-only keys.
ALTER TABLE "leads"."notifications" DROP CONSTRAINT IF EXISTS "notifications_user_id_fkey";
ALTER TABLE "leads"."push_devices" DROP CONSTRAINT IF EXISTS "push_devices_user_id_fkey";
