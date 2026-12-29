-- A customer can cancel their own complaint (status 'cancelled'). Only widens what is allowed; no data is changed or removed.
ALTER TABLE "leads"."complaints" DROP CONSTRAINT IF EXISTS "complaints_5_chk";
ALTER TABLE "leads"."complaints" ADD CONSTRAINT "complaints_5_chk" CHECK ("status" IN ('open', 'assigned', 'in_progress', 'pending', 'resolved', 'closed', 'reopened', 'cancelled'));
ALTER TABLE "leads"."complaint_status_logs" DROP CONSTRAINT IF EXISTS "complaint_status_logs_1_chk";
ALTER TABLE "leads"."complaint_status_logs" ADD CONSTRAINT "complaint_status_logs_1_chk" CHECK ("from_status" IN ('open', 'assigned', 'in_progress', 'pending', 'resolved', 'closed', 'reopened', 'cancelled'));
ALTER TABLE "leads"."complaint_status_logs" DROP CONSTRAINT IF EXISTS "complaint_status_logs_2_chk";
ALTER TABLE "leads"."complaint_status_logs" ADD CONSTRAINT "complaint_status_logs_2_chk" CHECK ("to_status" IN ('open', 'assigned', 'in_progress', 'pending', 'resolved', 'closed', 'reopened', 'cancelled'));
