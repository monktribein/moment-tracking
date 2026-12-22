-- Logistics: every purchase request the Super Admin approves becomes a shipment for the logistics team,
-- who dispatch it (transporter, vehicle, driver, LR/AWB number), mark it delivered, record a rejected
-- delivery, transfer it to a colleague, or cancel it. shipment_logs keeps every step (append-only).
--
--   pending -> dispatched -> delivered
--   pending | dispatched -> rejected -> pending (sent again)
--   pending | dispatched | rejected -> cancelled
-- delivered and cancelled are final.

CREATE TABLE IF NOT EXISTS "leads"."shipments" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "shipment_no" text COLLATE "C" NOT NULL,
  "request_id" text COLLATE "C" NOT NULL REFERENCES "leads"."purchase_requests"("id"),
  "distributor_id" text COLLATE "C" NOT NULL REFERENCES "leads"."distributors"("id"),
  "status" text COLLATE "C" NOT NULL DEFAULT 'pending',
  "assigned_to" text COLLATE "C" REFERENCES "leads"."employees"("id"),
  "transporter" text COLLATE "C",
  "vehicle_no" text COLLATE "C",
  "driver_name" text COLLATE "C",
  "driver_phone" text COLLATE "C",
  "tracking_no" text COLLATE "C",
  "expected_date" text COLLATE "C",
  "dispatch_note" text COLLATE "C",
  "dispatched_at" timestamptz,
  "dispatched_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "delivered_at" timestamptz,
  "delivered_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "received_by" text COLLATE "C",
  "delivery_note" text COLLATE "C",
  "rejected_at" timestamptz,
  "rejection_reason" text COLLATE "C",
  "cancelled_at" timestamptz,
  "cancelled_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "cancel_reason" text COLLATE "C",
  "created_by" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "shipments_1_chk" CHECK ("status" IN ('pending', 'dispatched', 'delivered', 'rejected', 'cancelled')),
  CONSTRAINT "shipments_2_chk" CHECK ("shipment_no" ~ '^SH-\d{4}-\d{6}$'),
  CONSTRAINT "shipments_3_chk" CHECK ("expected_date" IS NULL OR "expected_date" ~ '^\d{4}-\d{2}-\d{2}$'),
  CONSTRAINT "shipments_4_chk" CHECK ("status" NOT IN ('dispatched', 'delivered') OR "dispatched_at" IS NOT NULL),
  CONSTRAINT "shipments_5_chk" CHECK ("status" <> 'delivered' OR "delivered_at" IS NOT NULL),
  CONSTRAINT "shipments_6_chk" CHECK ("status" <> 'rejected' OR coalesce(btrim("rejection_reason"), '') <> ''),
  CONSTRAINT "shipments_7_chk" CHECK ("status" <> 'cancelled' OR coalesce(btrim("cancel_reason"), '') <> '')
);
COMMENT ON TABLE "leads"."shipments" IS 'Logistics: one shipment per approved purchase request (a cancelled one may be replaced). Status pending, dispatched, delivered, rejected or cancelled; assigned_to is the logistics employee handling it.';
ALTER TABLE "leads"."shipments" ENABLE ROW LEVEL SECURITY;
CREATE TRIGGER "shipments__set_updated_at" BEFORE UPDATE ON "leads"."shipments" FOR EACH ROW EXECUTE FUNCTION "leads".set_updated_at();
CREATE UNIQUE INDEX IF NOT EXISTS "shipments_company_id_shipment_no_key" ON "leads"."shipments" USING btree ("company_id", "shipment_no");
-- At most one live (not cancelled) shipment per order.
CREATE UNIQUE INDEX IF NOT EXISTS "shipments_request_id_live_key" ON "leads"."shipments" USING btree ("request_id") WHERE "status" <> 'cancelled';
CREATE INDEX IF NOT EXISTS "shipments_company_id_status_created_at_idx" ON "leads"."shipments" USING btree ("company_id", "status", "created_at" DESC);
CREATE INDEX IF NOT EXISTS "shipments_request_id_idx" ON "leads"."shipments" USING btree ("request_id");
CREATE INDEX IF NOT EXISTS "shipments_distributor_id_idx" ON "leads"."shipments" USING btree ("distributor_id");
CREATE INDEX IF NOT EXISTS "shipments_assigned_to_idx" ON "leads"."shipments" USING btree ("assigned_to");
REVOKE ALL ON "leads"."shipments" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."shipments" FROM %s', r); END IF; END LOOP; END $$;

CREATE TABLE IF NOT EXISTS "leads"."shipment_logs" (
  "id" text COLLATE "C" PRIMARY KEY DEFAULT substr(replace(gen_random_uuid()::text, '-', ''), 1, 24),
  "company_id" text COLLATE "C" NOT NULL REFERENCES "leads"."companies"("id"),
  "shipment_id" text COLLATE "C" NOT NULL REFERENCES "leads"."shipments"("id"),
  "action" text COLLATE "C" NOT NULL,
  "from_status" text COLLATE "C",
  "to_status" text COLLATE "C" NOT NULL,
  "actor_id" text COLLATE "C" REFERENCES "leads"."lead_users"("id"),
  "note" text COLLATE "C",
  "details" jsonb,
  "at" timestamptz NOT NULL DEFAULT now(),
  "created_at" timestamptz NOT NULL DEFAULT now(),
  "updated_at" timestamptz NOT NULL DEFAULT now(),
  "_nulls" text[],
  "_extra" jsonb,
  CONSTRAINT "shipment_logs_1_chk" CHECK ("action" IN ('created', 'dispatched', 'updated', 'delivered', 'rejected', 'redispatch', 'transferred', 'cancelled')),
  CONSTRAINT "shipment_logs_2_chk" CHECK ("to_status" IN ('pending', 'dispatched', 'delivered', 'rejected', 'cancelled')),
  CONSTRAINT "shipment_logs_3_chk" CHECK ("details" IS NULL OR jsonb_typeof("details") = 'object')
);
COMMENT ON TABLE "leads"."shipment_logs" IS 'Append-only history of every shipment step: created, dispatched, delivered, rejected, sent again, transferred, cancelled; who, when and why.';
ALTER TABLE "leads"."shipment_logs" ENABLE ROW LEVEL SECURITY;
CREATE INDEX IF NOT EXISTS "shipment_logs_shipment_id_at_idx" ON "leads"."shipment_logs" USING btree ("shipment_id", "at");
CREATE INDEX IF NOT EXISTS "shipment_logs_company_id_idx" ON "leads"."shipment_logs" USING btree ("company_id");
CREATE INDEX IF NOT EXISTS "shipment_logs_actor_id_idx" ON "leads"."shipment_logs" USING btree ("actor_id");
CREATE TRIGGER "shipment_logs__append_only" BEFORE UPDATE OR DELETE ON "leads"."shipment_logs" FOR EACH ROW EXECUTE FUNCTION "leads".forbid_change();
CREATE TRIGGER "shipment_logs__no_truncate" BEFORE TRUNCATE ON "leads"."shipment_logs" FOR EACH STATEMENT EXECUTE FUNCTION "leads".forbid_change();
REVOKE ALL ON "leads"."shipment_logs" FROM PUBLIC;
DO $$ DECLARE r text; BEGIN FOREACH r IN ARRAY ARRAY['anon','authenticated'] LOOP IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = r) THEN EXECUTE format('REVOKE ALL ON "leads"."shipment_logs" FROM %s', r); END IF; END LOOP; END $$;

-- Orders approved before logistics existed (and not yet processed) wait in the logistics queue.
DO $$ DECLARE r record; s text; BEGIN
  FOR r IN SELECT pr.id, pr.company_id, pr.distributor_id, pr.approved_by FROM "leads"."purchase_requests" pr
            WHERE pr.status = 'approved' AND NOT EXISTS (SELECT 1 FROM "leads"."shipments" sh WHERE sh.request_id = pr.id) ORDER BY pr.approved_at LOOP
    INSERT INTO "leads"."shipments" ("company_id", "shipment_no", "request_id", "distributor_id", "status", "created_by")
    VALUES (r.company_id, "leads".next_doc_no(r.company_id, 'SH'), r.id, r.distributor_id, 'pending', r.approved_by) RETURNING id INTO s;
    INSERT INTO "leads"."shipment_logs" ("company_id", "shipment_id", "action", "from_status", "to_status", "actor_id", "note")
    VALUES (r.company_id, s, 'created', NULL, 'pending', r.approved_by, 'Order approved before logistics was set up');
  END LOOP;
END $$;
