/**
 * npm run db:backup and npm run db:restore on a real Postgres: what comes back is what was there, a
 * damaged or foreign file changes nothing, and a database that is in use is never overwritten.
 */
import { execFile } from "node:child_process";
import { randomBytes } from "node:crypto";
import * as fs from "node:fs";
import os from "node:os";
import path from "node:path";

const BACKEND = path.resolve(__dirname, "..");
const PASSPHRASE = "a passphrase only for this test";
const TRICKY = "first\n\\.\n\tthird \\N \\ 'single' \"double\" नमस्ते 🔋\r\nlast\\";

describe("backup and restore (real Postgres)", () => {
  // eslint-disable-next-line @typescript-eslint/no-require-imports
  const { Client } = require("pg");
  const adminUrl = process.env.PG_TEST_URL ?? "";
  const made: string[] = [];
  const dir = fs.mkdtempSync(path.join(os.tmpdir(), "mt-backup-"));
  const file = path.join(dir, "backup.sql.gz.enc");
  let source = "";

  const sql = async (url: string, text: string, params: unknown[] = []): Promise<any[]> => {
    const c = new Client({ connectionString: url });
    await c.connect();
    try {
      return (await c.query(text, params)).rows;
    } finally {
      await c.end();
    }
  };
  const newDatabase = async (): Promise<string> => {
    const name = `mt_backup_${randomBytes(5).toString("hex")}`;
    await sql(adminUrl, `CREATE DATABASE ${name}`);
    made.push(name);
    return adminUrl.replace(/\/[^/?]+(\?|$)/, `/${name}$1`);
  };
  const run = (script: string, args: string[], env: Record<string, string>): Promise<{ code: number; out: string }> =>
    new Promise((resolve) =>
      execFile(process.execPath, [`database/${script}`, ...args], { cwd: BACKEND, env: { ...process.env, SUPABASE_DB_URL: source, SUPABASE_MIGRATION_URL: source, BACKUP_PASSPHRASE: PASSPHRASE, ...env } }, (error, stdout, stderr) =>
        resolve({ code: error ? 1 : 0, out: stdout + stderr }),
      ),
    );
  const restore = (target: string, from = file, env: Record<string, string> = {}) => run("restore.js", [from], { RESTORE_DATABASE_URL: target, ...env });
  const isEmpty = async (url: string) => (await sql(url, `SELECT to_regnamespace('leads') IS NULL AND to_regclass('public.schema_migrations') IS NULL AS empty`))[0].empty;
  /** A fingerprint of every table, and everything that guards them. */
  const picture = async (url: string) => {
    const tables = (await sql(url, `SELECT tablename FROM pg_tables WHERE schemaname = 'leads' ORDER BY 1`)).map((r) => r.tablename as string);
    const rows = await sql(url, tables.map((t) => `SELECT '${t}' AS name, count(*)::int AS n, md5(coalesce(string_agg(x::text, '|' ORDER BY x::text), '')) AS sum FROM leads."${t}" x`).join(" UNION ALL ") + " ORDER BY 1");
    const rules = await sql(
      url,
      `SELECT conrelid::regclass || ' ' || conname || ' ' || pg_get_constraintdef(oid) || convalidated AS rule FROM pg_constraint WHERE connamespace = 'leads'::regnamespace
       UNION ALL SELECT pg_get_triggerdef(oid) || tgenabled::text FROM pg_trigger WHERE NOT tgisinternal AND tgrelid::regclass::text LIKE 'leads.%'
       UNION ALL SELECT indexdef FROM pg_indexes WHERE schemaname = 'leads'
       UNION ALL SELECT 'row security ' || relname || relrowsecurity FROM pg_class WHERE relnamespace = 'leads'::regnamespace AND relkind = 'r' ORDER BY 1`,
    );
    return { rows: Object.fromEntries(rows.map((r) => [r.name, `${r.n} ${r.sum}`])), rules: rules.map((r) => r.rule), migrations: await sql(url, `SELECT name FROM public.schema_migrations ORDER BY 1`) };
  };

  beforeAll(async () => {
    source = await newDatabase();
    expect(await run("migrate.js", [], {})).toMatchObject({ code: 0 });
    expect(await run("seed.js", [], { ECO_SEED_PASSWORD: "Seed-Pass-1" })).toMatchObject({ code: 0 });
    // Text that means something in the file format, NULL next to "", JSON, and a finalized payroll (locked by a trigger).
    await sql(source, `UPDATE leads.companies SET notes = $1, contact_person = '', contact_email = NULL`, [TRICKY]);
    await sql(source, `INSERT INTO leads.audit_logs (company_id, action, entity, entity_id, new_values) SELECT id, 'test', 'test', 'x', $1::jsonb FROM leads.companies LIMIT 1`, [JSON.stringify({ text: TRICKY, list: [1, null, "\\."] })]);
    await sql(source, `INSERT INTO leads.job_queue (kind, payload) VALUES ('whatsapp.send', '{"to":"9000000001"}')`);
    await sql(source, `INSERT INTO leads.api_latency (window_start, method, route, requests, errors, total_ms, max_ms, buckets) VALUES (now(), 'GET', '/x', 1, 0, 1, 1, '{1}')`);
    // Rows enough for the file to be read in many pieces.
    await sql(source, `INSERT INTO leads.audit_logs (company_id, action, entity, entity_id, reason) SELECT c.id, 'bulk', 'test', i::text, repeat('\\.' || chr(10), i % 9) || md5(i::text) FROM generate_series(1, 20000) i, (SELECT id FROM leads.companies LIMIT 1) c`);
  });

  afterAll(async () => {
    for (const name of made) await sql(adminUrl, `DROP DATABASE IF EXISTS ${name} WITH (FORCE)`);
    fs.rmSync(dir, { recursive: true, force: true });
  });

  it("brings back every row, link, rule and trigger, but not the waiting jobs", async () => {
    const backup = await run("backup.js", ["--out", file], {});
    expect(backup).toMatchObject({ code: 0, out: expect.stringMatching(/backup OK: \d+ tables, \d+ rows/) });
    const target = await newDatabase();
    expect(await restore(target)).toMatchObject({ code: 0, out: expect.stringMatching(/restore OK/) });

    const [before, after] = [await picture(source), await picture(target)];
    expect(after.rules).toEqual(before.rules);
    expect(after.migrations).toEqual(before.migrations);
    const { job_queue: jobs, api_latency: latency, ...kept } = before.rows;
    expect([jobs, latency].map((x) => x.split(" ")[0])).toEqual(["1", "1"]);
    expect(after.rows).toEqual({ ...kept, job_queue: after.rows.job_queue, api_latency: after.rows.api_latency });
    expect([after.rows.job_queue, after.rows.api_latency].map((x) => x.split(" ")[0])).toEqual(["0", "0"]);
    expect((await sql(target, `SELECT notes, contact_person, contact_email FROM leads.companies LIMIT 1`))[0]).toEqual({ notes: TRICKY, contact_person: "", contact_email: null });
    // The rules work again: an audit entry cannot be changed, a link must lead somewhere.
    await expect(sql(target, `UPDATE leads.audit_logs SET action = 'x'`)).rejects.toThrow(/append-only/);
    await expect(sql(target, `INSERT INTO leads.audit_logs (company_id, action, entity) VALUES ('nobody', 'x', 'x')`)).rejects.toThrow(/foreign key/);
    // The API's own check of the layout, and nothing left to migrate.
    expect(await run("verify.js", [], { SUPABASE_DB_URL: target, SUPABASE_MIGRATION_URL: target })).toMatchObject({ code: 0, out: expect.stringMatching(/schema OK[\s\S]*nothing pending/) });
  });

  it("is unreadable without the passphrase", async () => {
    const bytes = fs.readFileSync(file);
    expect(bytes.subarray(0, 8).toString()).toBe("Salted__");
    const target = await newDatabase();
    expect(await restore(target, file, { BACKUP_PASSPHRASE: "another passphrase" })).toMatchObject({ code: 1, out: expect.stringMatching(/passphrase is wrong|BACKUP_PASSPHRASE is wrong/) });
    expect(await restore(target, file, { BACKUP_PASSPHRASE: "" })).toMatchObject({ code: 1, out: expect.stringMatching(/set BACKUP_PASSPHRASE/) });
    expect(await isEmpty(target)).toBe(true);
  });

  it("changes nothing when the file is damaged or something else", async () => {
    const bytes = fs.readFileSync(file);
    const cut = path.join(dir, "cut");
    fs.writeFileSync(cut, bytes.subarray(0, Math.floor(bytes.length / 2)));
    const flipped = path.join(dir, "flipped");
    fs.writeFileSync(flipped, Buffer.from(bytes.map((b, i) => (i === Math.floor(bytes.length / 2) ? b ^ 1 : b))));
    const other = path.join(dir, "other");
    fs.writeFileSync(other, "just some text\n");
    const targets = await Promise.all(
      [cut, flipped, other].map(async (f) => {
        const target = await newDatabase();
        expect(await restore(target, f)).toMatchObject({ code: 1, out: expect.stringMatching(/RESTORE FAILED/) });
        expect(await isEmpty(target)).toBe(true);
        return target;
      }),
    );
    // The same database still takes a good file.
    expect(await restore(targets[0])).toMatchObject({ code: 0 });
  });

  it("never overwrites a database that has something in it", async () => {
    const before = await picture(source);
    expect(await restore(source)).toMatchObject({ code: 1, out: expect.stringMatching(/is not empty.*nothing was changed/) });
    expect(await picture(source)).toEqual(before);
  });
});
