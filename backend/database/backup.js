/**
 * npm run db:backup                    writes backups/movement-tracking-<time>.sql.gz (.enc when encrypted)
 * npm run db:backup -- --out <file>
 *
 * Copies every table as it was at one moment, while the API keeps running. It only reads. Set
 * BACKUP_PASSPHRASE to encrypt the file: it holds names, phone numbers and password hashes. Keep the
 * passphrase somewhere else than the backups; without it nobody can open them.
 *
 * Not in it: photos and private files (they are in Cloudinary and the storage bucket), and short-lived
 * records such as waiting jobs, which must not run again after a restore.
 */
const fs = require("fs");
const path = require("path");
const { pipeline } = require("stream/promises");
const { Readable } = require("stream");
const { createGzip } = require("zlib");
const { BACKEND_DIR, connect, redact } = require("./lib");
const { encrypt, Reader, HEADER, FOOTER } = require("./backup-file");
const { to: copyTo } = require("pg-copy-streams");

const SHORT_LIVED = ["job_queue", "job_leases", "idempotency_keys", "api_latency"];

const outArg = process.argv.indexOf("--out");
const passphrase = process.env.BACKUP_PASSPHRASE || "";
const stamp = new Date().toISOString().slice(0, 19).replace(/[-:]/g, "").replace("T", "-");
const file = path.resolve(outArg > 0 ? process.argv[outArg + 1] : path.join(BACKEND_DIR, "backups", `movement-tracking-${stamp}.sql.gz${passphrase ? ".enc" : ""}`));

async function* dump(c, rows) {
  const migrations = (await c.query("SELECT name FROM public.schema_migrations ORDER BY name")).rows.map((r) => r.name);
  yield `${HEADER}${JSON.stringify({ format: 1, createdAt: new Date().toISOString(), postgres: (await c.query("SHOW server_version")).rows[0].server_version, migrations })}\n`;
  yield "-- To put it back: npm run db:restore -- <this file> (backend/README.md, Backups).\n\n";
  const tables = (
    await c.query(
      `SELECT format('%I.%I', n.nspname, t.relname) AS name, string_agg(quote_ident(a.attname), ', ' ORDER BY a.attnum) AS columns
         FROM pg_class t JOIN pg_namespace n ON n.oid = t.relnamespace
         JOIN pg_attribute a ON a.attrelid = t.oid AND a.attnum > 0 AND NOT a.attisdropped AND a.attgenerated = ''
        WHERE n.nspname = 'leads' AND t.relkind = 'r' AND t.relname <> ALL($1)
        GROUP BY 1 ORDER BY 1`,
      [SHORT_LIVED],
    )
  ).rows;
  for (const t of tables) {
    yield `COPY ${t.name} (${t.columns}) FROM stdin;\n`;
    const copy = c.query(copyTo(`COPY ${t.name} (${t.columns}) TO STDOUT`));
    yield* copy;
    yield "\\.\n\n";
    rows[t.name] = copy.rowCount;
  }
  const sequences = (await c.query("SELECT format('%I.%I', schemaname, sequencename) AS name, last_value::text AS value FROM pg_sequences WHERE schemaname = 'leads' AND last_value IS NOT NULL ORDER BY 1")).rows;
  for (const s of sequences) yield `SELECT pg_catalog.setval('${s.name}', ${s.value}, true);\n`;
  yield `${FOOTER}${JSON.stringify({ rows })}\n`;
}

/** Reads the finished file from start to end: it opens, and it is complete. */
async function check() {
  const reader = new Reader(file, passphrase);
  let last = null;
  for (let line = await reader.line(); line !== null; line = await reader.line()) {
    if (line.startsWith("COPY ")) for await (const _ of reader.rows());
    else if (line) last = line;
  }
  if (!last?.startsWith(FOOTER)) throw new Error("the written file is not complete");
}

(async () => {
  const started = Date.now();
  const rows = {};
  const part = `${file}.part`;
  fs.mkdirSync(path.dirname(file), { recursive: true });
  const c = await connect("movement-tracking-db-backup");
  try {
    // Without these a large table could be cut off by a time limit, or by row security without a word.
    await c.query("SET statement_timeout = 0; SET idle_in_transaction_session_timeout = 0; SET row_security = off");
    await c.query("BEGIN ISOLATION LEVEL REPEATABLE READ READ ONLY");
    await pipeline([Readable.from(dump(c, rows), { objectMode: false }), createGzip(), ...(passphrase ? [encrypt(passphrase)] : []), fs.createWriteStream(part, { mode: 0o600 })]);
    await c.query("COMMIT");
  } catch (error) {
    fs.rmSync(part, { force: true });
    throw error;
  } finally {
    await c.end();
  }
  fs.renameSync(part, file);
  await check();
  const total = Object.values(rows).reduce((a, b) => a + b, 0);
  console.log(`backup OK: ${Object.keys(rows).length} tables, ${total} rows, ${(fs.statSync(file).size / 1024 / 1024).toFixed(2)} MB in ${((Date.now() - started) / 1000).toFixed(1)} s`);
  console.log(file);
  if (!passphrase) console.log("The file is NOT encrypted (BACKUP_PASSPHRASE is not set). It holds personal data: do not send it or put it online.");
})().catch((e) => {
  console.error("BACKUP FAILED:", redact(e && e.message ? e.message : e));
  process.exit(1);
});
