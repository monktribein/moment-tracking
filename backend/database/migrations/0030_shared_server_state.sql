-- What several API servers share, so any of them can answer any request: the job queue, one lease per scheduled
-- job, the answers kept for Idempotency-Key, and the response-time counters behind the p95 page.
-- Only the API reads and writes these tables; no app or person sees them, and they hold no company records.
-- The API also runs without them (jobs run inside the server, keys are not remembered), so the order of
-- "deploy" and "migrate" does not matter. Only adds; no data is changed or removed.

CREATE TABLE IF NOT EXISTS "leads"."job_queue" (
  "id" bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  "kind" text COLLATE "C" NOT NULL,
  "payload" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "attempts" integer NOT NULL DEFAULT 0,
  "max_attempts" integer NOT NULL DEFAULT 3,
  "run_at" timestamptz NOT NULL DEFAULT now(),
  "locked_at" timestamptz,
  "locked_by" text COLLATE "C",
  "failed_at" timestamptz,
  "last_error" text,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "job_queue_1_chk" CHECK ("attempts" >= 0 AND "max_attempts" >= 1),
  CONSTRAINT "job_queue_2_chk" CHECK (jsonb_typeof("payload") = 'object')
);
COMMENT ON TABLE "leads"."job_queue" IS 'Work the API does after it has answered (WhatsApp and push messages). A finished job is deleted; one that failed max_attempts times stays with failed_at for a week. One-time codes are never put here.';
COMMENT ON COLUMN "leads"."job_queue"."locked_at" IS 'When a server took the job. A lock older than 5 minutes belongs to a server that died, so another one takes the job.';
ALTER TABLE "leads"."job_queue" ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS "job_queue_run_at_id_idx" ON "leads"."job_queue" USING btree ("run_at", "id") WHERE "locked_at" IS NULL AND "failed_at" IS NULL;
CREATE INDEX IF NOT EXISTS "job_queue_locked_at_idx" ON "leads"."job_queue" USING btree ("locked_at") WHERE "locked_at" IS NOT NULL;
CREATE INDEX IF NOT EXISTS "job_queue_failed_at_idx" ON "leads"."job_queue" USING btree ("failed_at") WHERE "failed_at" IS NOT NULL;

CREATE TABLE IF NOT EXISTS "leads"."job_leases" (
  "name" text COLLATE "C" PRIMARY KEY,
  "owner" text COLLATE "C" NOT NULL,
  "expires_at" timestamptz NOT NULL
);
COMMENT ON TABLE "leads"."job_leases" IS 'One row per scheduled job (reminders, auto check-out, auto-close): the server holding the lease runs it, the others skip that round.';
ALTER TABLE "leads"."job_leases" ENABLE ROW LEVEL SECURITY;

CREATE TABLE IF NOT EXISTS "leads"."idempotency_keys" (
  "id" text COLLATE "C" PRIMARY KEY,
  "request_hash" text COLLATE "C" NOT NULL,
  "owner" text COLLATE "C" NOT NULL,
  "locked_at" timestamptz,
  "status_code" integer,
  "response" jsonb,
  "created_at" timestamptz NOT NULL DEFAULT now(),
  CONSTRAINT "idempotency_keys_1_chk" CHECK (length("id") = 64 AND length("request_hash") = 64)
);
COMMENT ON TABLE "leads"."idempotency_keys" IS 'Answers of successful saves, kept a day, so the same save sent twice (a lost reply, a double tap) is done once. id is a hash of person, route and Idempotency-Key. Answers with a password, token or code are not stored.';
COMMENT ON COLUMN "leads"."idempotency_keys"."locked_at" IS 'Set while the save is running; NULL when it has finished.';
ALTER TABLE "leads"."idempotency_keys" ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS "idempotency_keys_created_at_idx" ON "leads"."idempotency_keys" USING btree ("created_at");

CREATE TABLE IF NOT EXISTS "leads"."api_latency" (
  "window_start" timestamptz NOT NULL,
  "method" text COLLATE "C" NOT NULL,
  "route" text COLLATE "C" NOT NULL,
  "requests" integer NOT NULL,
  "errors" integer NOT NULL,
  "total_ms" double precision NOT NULL,
  "max_ms" double precision NOT NULL,
  "buckets" integer[] NOT NULL,
  PRIMARY KEY ("window_start", "method", "route")
);
COMMENT ON TABLE "leads"."api_latency" IS 'Response times per route in 5-minute windows, added up over all servers and kept 14 days. buckets counts requests by duration (limits in src/common/metrics/latency.ts); p95 is read from them.';
ALTER TABLE "leads"."api_latency" ENABLE ROW LEVEL SECURITY;

REVOKE ALL ON "leads"."job_queue", "leads"."job_leases", "leads"."idempotency_keys", "leads"."api_latency" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."job_queue", "leads"."job_leases", "leads"."idempotency_keys", "leads"."api_latency" FROM %s', r); END IF; END LOOP; END $$;

-- Payment screenshots are stored as WebP from now on. Only widens what is allowed.
ALTER TABLE "leads"."payment_proofs" DROP CONSTRAINT IF EXISTS "payment_proofs_2_chk";
ALTER TABLE "leads"."payment_proofs" ADD CONSTRAINT "payment_proofs_2_chk" CHECK ("mime" IN ('image/jpeg', 'image/png', 'image/webp'));
