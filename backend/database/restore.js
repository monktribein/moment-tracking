/**
 * npm run db:restore -- <backup file>
 *
 * Puts a backup into the database of RESTORE_DATABASE_URL: makes the tables with the same migrations,
 * loads the rows, checks every link between tables and the number of rows. All of it or nothing.
 *
 * The database must be new and empty, so a restore can never overwrite one that is in use. Afterwards run
 * npm run db:migrate on it if the code is newer than the backup, then point SUPABASE_DB_URL to it.
 */
const fs = require("fs");
const path = require("path");
const { Readable } = require("stream");
const { pipeline } = require("stream/promises");
const { from: copyFrom } = require("pg-copy-streams");
const { MIGRATIONS_DIR, connect, redact } = require("./lib");
const { Reader, HEADER, FOOTER } = require("./backup-file");

const file = process.argv[2];

async function restore(c, reader) {
  const header = await reader.line();
  if (!header?.startsWith(HEADER)) throw new Error("this is not a backup made by npm run db:backup");
  const { createdAt, migrations } = JSON.parse(header.slice(HEADER.length));
  const missing = migrations.filter((m) => !fs.existsSync(path.join(MIGRATIONS_DIR, m)));
  if (missing.length) throw new Error(`the backup needs migrations that this copy of the code does not have: ${missing.join(", ")}. Use the code from ${createdAt.slice(0, 10)} or later.`);
  console.log(`backup of ${createdAt}, ${migrations.length} migrations`);

  await c.query("SET statement_timeout = 0");
  await c.query("BEGIN");
  if ((await c.query("SELECT to_regclass('public.schema_migrations') IS NOT NULL OR to_regnamespace('leads') IS NOT NULL AS used")).rows[0].used) throw new Error("the database of RESTORE_DATABASE_URL is not empty. Use a new one; nothing was changed.");
  await c.query("CREATE TABLE public.schema_migrations (name text PRIMARY KEY, applied_at timestamptz NOT NULL DEFAULT now()); ALTER TABLE public.schema_migrations ENABLE ROW LEVEL SECURITY");
  for (const m of migrations) {
    await c.query(fs.readFileSync(path.join(MIGRATIONS_DIR, m), "utf8").replace(/^\s*(BEGIN|COMMIT);\s*$/gm, ""));
    await c.query("INSERT INTO public.schema_migrations (name) VALUES ($1)", [m]);
  }

  // The rows come table by table: links are taken off first and put back, which checks them, at the end.
  // Triggers wait as well: the rows are already as the triggers left them.
  const links = (await c.query("SELECT conrelid::regclass::text AS table, quote_ident(conname) AS name, pg_get_constraintdef(oid) AS rule FROM pg_constraint WHERE contype = 'f' AND connamespace = 'leads'::regnamespace ORDER BY oid")).rows;
  const tables = (await c.query("SELECT format('%I.%I', schemaname, tablename) AS name FROM pg_tables WHERE schemaname = 'leads' ORDER BY 1")).rows.map((r) => r.name);
  for (const l of links) await c.query(`ALTER TABLE ${l.table} DROP CONSTRAINT ${l.name}`);
  for (const t of tables) await c.query(`ALTER TABLE ${t} DISABLE TRIGGER USER; DELETE FROM ${t}`); // the migrations fill in a few rows of their own

  const loaded = {};
  let expected = null;
  for (let line = await reader.line(); line !== null; line = await reader.line()) {
    const table = line.match(/^COPY (leads\.\S+) \(.+\) FROM stdin;$/)?.[1];
    if (table) {
      const copy = c.query(copyFrom(line.slice(0, -1)));
      await pipeline(Readable.from(reader.rows(), { objectMode: false }), copy);
      loaded[table] = copy.rowCount;
    } else if (/^SELECT pg_catalog\.setval\('leads\.[^']+', \d+, true\);$/.test(line)) await c.query(line);
    else if (line.startsWith(FOOTER)) expected = JSON.parse(line.slice(FOOTER.length)).rows;
    else if (line && !line.startsWith("--")) throw new Error("the file holds something this tool did not write");
  }
  if (!expected) throw new Error("the file ends too early: it is not complete");
  for (const [table, n] of Object.entries(expected)) if (loaded[table] !== n) throw new Error(`${table} should have ${n} rows but ${loaded[table] ?? 0} were loaded`);

  for (const t of tables) await c.query(`ALTER TABLE ${t} ENABLE TRIGGER USER`);
  for (const l of links) await c.query(`ALTER TABLE ${l.table} ADD CONSTRAINT ${l.name} ${l.rule}`);
  await c.query("COMMIT");
  await c.query("ANALYZE").catch(() => undefined);
  return loaded;
}

(async () => {
  const url = process.env.RESTORE_DATABASE_URL;
  if (!file || !url) throw new Error("usage: RESTORE_DATABASE_URL=<a new, empty database> npm run db:restore -- <backup file>");
  if (!fs.existsSync(file)) throw new Error(`there is no file ${file}`);
  const started = Date.now();
  const c = await connect("movement-tracking-db-restore", url);
  try {
    const loaded = await restore(c, new Reader(file, process.env.BACKUP_PASSPHRASE || ""));
    console.log(`restore OK: ${Object.keys(loaded).length} tables, ${Object.values(loaded).reduce((a, b) => a + b, 0)} rows in ${((Date.now() - started) / 1000).toFixed(1)} s`);
  } finally {
    await c.end(); // without a COMMIT the database stays empty
  }
})().catch((e) => {
  console.error("RESTORE FAILED:", redact(e && e.message ? e.message : e));
  process.exit(1);
});
