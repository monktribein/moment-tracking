-- Role hierarchy: each role may report to a parent role (Admin at the top), so the Super Admin can
-- build the company's chain of command (e.g. Admin > Sales Manager > Field Sales) and add custom roles.
-- The column is nullable: a role without a parent is a top-level role. Older code ignores it.

ALTER TABLE "leads"."roles" ADD COLUMN IF NOT EXISTS "parent_role_id" text COLLATE "C" REFERENCES "leads"."roles"("id") ON DELETE SET NULL;
DO $$ BEGIN
  ALTER TABLE "leads"."roles" ADD CONSTRAINT "roles_parent_not_self_chk" CHECK ("parent_role_id" IS NULL OR "parent_role_id" <> "id");
EXCEPTION WHEN duplicate_object THEN NULL; END $$;
CREATE INDEX IF NOT EXISTS "roles_parent_role_id_idx" ON "leads"."roles" USING btree ("parent_role_id");
COMMENT ON COLUMN "leads"."roles"."parent_role_id" IS 'The role this role reports to (roles.id, same company). NULL = a top-level role. Set by the Super Admin on the Roles & hierarchy page.';

-- The default chain of command for the roles every company already has (only where none was set).
UPDATE "leads"."roles" AS child
   SET "parent_role_id" = parent."id"
  FROM "leads"."roles" AS parent,
       (VALUES ('sales_manager', 'admin'), ('tele_sales', 'sales_manager'), ('field_sales', 'sales_manager'),
               ('support_manager', 'admin'), ('field_support', 'support_manager'), ('hr', 'admin'),
               ('nsm', 'admin'), ('zsm', 'nsm'), ('rsm', 'zsm'), ('asm', 'rsm'), ('mr', 'asm')) AS d(child_code, parent_code)
 WHERE child."code" = d.child_code AND parent."code" = d.parent_code
   AND parent."company_id" = child."company_id" AND child."parent_role_id" IS NULL;
