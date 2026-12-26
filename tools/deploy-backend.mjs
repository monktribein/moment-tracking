#!/usr/bin/env node
/**
 * Deploys the API on Render, watches the new version, and puts the old one back when it does not work.
 *
 *   node tools/deploy-backend.mjs                     the newest commit of the service's branch
 *   node tools/deploy-backend.mjs --commit <sha>      a certain commit
 *   node tools/deploy-backend.mjs --rollback          only put the previous version back
 *
 * Settings (environment):
 *   RENDER_API_KEY      Render > Account settings > API keys
 *   RENDER_SERVICE_ID   srv-..., in the address of the service's page
 *   API_URL             e.g. https://example.onrender.com/api
 *   METRICS_TOKEN       optional, the API's own METRICS_TOKEN: failing requests are watched too
 *   WATCH_MINUTES       how long the new version is watched (default 5)
 *
 * A version that does not build, start or reach the database never gets a visitor: Render itself keeps the
 * old one running. This tool adds what Render cannot see. After the switch it asks the API every few seconds
 * whether it is ready, and with METRICS_TOKEN how many requests fail. Three failed checks in a row, or more
 * than 5% failed requests (of 50 or more), bring the old version back.
 *
 * Only the code goes back, never the database. Migrations only add things, so the old code still works.
 * Exit code 0: the new version is running. 1: it is not.
 */
const env = process.env;
const args = process.argv.slice(2);
const option = (name) => (args.includes(name) ? args[args.indexOf(name) + 1] : undefined);

const RENDER = (env.RENDER_API_URL || "https://api.render.com/v1").replace(/\/+$/, "");
const API = (env.API_URL || "").replace(/\/+$/, "");
const SERVICE = env.RENDER_SERVICE_ID;
const POLL_MS = Number(env.POLL_MS) || 10_000; // shorter only in the tests
const WATCH_MS = (Number(env.WATCH_MINUTES) || 5) * 60_000 * (Number(env.POLL_MS) ? Number(env.POLL_MS) / 10_000 : 1);
const DEPLOY_LIMIT_MS = 45 * 60_000;

const ENDED = ["live", "deactivated", "build_failed", "update_failed", "canceled", "pre_deploy_failed"];
const wait = (ms) => new Promise((resolve) => setTimeout(resolve, ms));
const say = (text) => console.log(`${new Date().toISOString().slice(11, 19)}  ${text}`);
class Stop extends Error {}

async function render(method, path, body) {
  for (let attempt = 1; ; attempt++) {
    let response;
    try {
      response = await fetch(`${RENDER}/services/${encodeURIComponent(SERVICE)}${path}`, {
        method,
        headers: { Authorization: `Bearer ${env.RENDER_API_KEY}`, Accept: "application/json", ...(body ? { "Content-Type": "application/json" } : {}) },
        body: body && JSON.stringify(body),
        signal: AbortSignal.timeout(30_000),
      });
    } catch (error) {
      // Asking again is safe; starting a deploy again is not, because the first try may have arrived.
      if (method !== "GET" || attempt >= 5) throw new Stop(`Render cannot be reached: ${error.message}`);
      await wait(POLL_MS);
      continue;
    }
    const text = await response.text();
    if (response.ok) return text ? JSON.parse(text) : null;
    if (method === "GET" && attempt < 5 && (response.status === 429 || response.status >= 500)) {
      await wait(POLL_MS);
      continue;
    }
    throw new Stop(`Render answered ${response.status} to ${method} ${path || "/"}: ${text.slice(0, 300)}`);
  }
}

const deploys = async () => (await render("GET", "/deploys?limit=20")).map((row) => row.deploy ?? row);
const named = (d) => `${d.id}${d.commit?.id ? ` (${d.commit.id.slice(0, 7)} ${(d.commit.message ?? "").split("\n")[0].slice(0, 60)})` : ""}`;

/** Render answers with the deploy, or with nothing while another one is still running (then it is queued). */
async function started(answer, known) {
  if (answer?.id) return answer;
  for (let i = 0; i < 30; i++) {
    const found = (await deploys()).find((d) => !known.has(d.id));
    if (found) return found;
    await wait(POLL_MS);
  }
  throw new Stop("Render did not start the deploy");
}

async function finished(deploy) {
  let status = "";
  for (const end = Date.now() + DEPLOY_LIMIT_MS; Date.now() < end; await wait(POLL_MS)) {
    const now = await render("GET", `/deploys/${deploy.id}`);
    if (now.status !== status) say(`${deploy.id}: ${(status = now.status)}`);
    if (ENDED.includes(status)) return status;
  }
  return "still not finished";
}

/** Requests and failures the servers of the new version have counted, from GET /api/metrics. */
class Requests {
  servers = new Map();
  constructor(since) {
    this.since = since;
  }
  async read() {
    const response = await fetch(`${API}/metrics`, { headers: { Authorization: `Bearer ${env.METRICS_TOKEN}` }, signal: AbortSignal.timeout(10_000) });
    if (!response.ok) return;
    const text = await response.text();
    const sum = (name) => [...text.matchAll(new RegExp(`^${name}\\{[^}]*\\} (\\d+)$`, "gm"))].reduce((n, m) => n + Number(m[1]), 0);
    const start = Number(text.match(/^process_start_time_seconds ([\d.]+)$/m)?.[1]);
    // The servers of the old version still answer for a minute; theirs do not count.
    if (start * 1000 > this.since) this.servers.set(start, { all: sum("http_request_duration_seconds_count"), failed: sum("http_request_errors_total") });
  }
  get total() {
    return [...this.servers.values()].reduce((t, s) => ({ all: t.all + s.all, failed: t.failed + s.failed }), { all: 0, failed: 0 });
  }
}

/** Watches the API. Returns what is wrong with it, or null when nothing was. */
async function problem(since, ms) {
  const requests = new Requests(since);
  let failedInARow = 0;
  for (const end = Date.now() + ms; Date.now() < end; await wait(POLL_MS)) {
    const answer = await fetch(`${API}/health/ready`, { signal: AbortSignal.timeout(15_000) }).then(
      (r) => (r.ok ? null : `it answered ${r.status}`),
      (error) => `no answer (${error.name === "TimeoutError" ? "15 seconds" : error.message})`,
    );
    failedInARow = answer ? failedInARow + 1 : 0;
    if (answer) say(`not ready: ${answer}`);
    if (failedInARow >= 3) return `three checks in a row failed: ${answer}`;
    if (env.METRICS_TOKEN) {
      await requests.read().catch(() => undefined);
      const { all, failed } = requests.total;
      if (all >= 50 && failed / all > 0.05) return `${failed} of ${all} requests failed`;
    }
  }
  if (env.METRICS_TOKEN) say(`${requests.total.all} requests, ${requests.total.failed} failed`);
  return null;
}

async function goBack(to) {
  if (!to) throw new Stop("There is no earlier version to go back to. Fix the code and deploy again.");
  say(`going back to ${named(to)}`);
  // Read first: a rollback that Render only queues is found because it is not among these.
  const known = new Set((await deploys()).map((d) => d.id));
  const back = await started(await render("POST", "/rollback", { deployId: to.id }), known);
  const status = await finished(back);
  if (status !== "live") throw new Stop(`THE ROLLBACK DID NOT WORK (${status}). Open the service on Render now.`);
  const still = await problem(Date.now(), POLL_MS * 6);
  if (still) throw new Stop(`The old version is back, but the API still has a problem: ${still}. It may not be the code: look at the database and the log on Render.`);
  say("the old version is running again");
  say("check Render > Settings > Auto-Deploy: a rollback can switch it off, and if it is on, the next push deploys again.");
}

async function main() {
  const missing = ["RENDER_API_KEY", "RENDER_SERVICE_ID", "API_URL"].filter((name) => !env[name]);
  if (missing.length) throw new Stop(`Set ${missing.join(", ")} first (see the top of tools/deploy-backend.mjs).`);
  const before = await deploys();
  const live = before.find((d) => d.status === "live");

  if (args.includes("--rollback")) return goBack(before.find((d) => d.status === "deactivated"));

  if (live) say(`running now: ${named(live)}`);
  const commit = option("--commit");
  const since = Date.now();
  const deploy = await started(await render("POST", "/deploys", commit ? { commitId: commit } : {}), new Set(before.map((d) => d.id)));
  say(`deploying ${named(deploy)}`);
  const status = await finished(deploy);
  if (status !== "live") throw new Stop(`The new version did not start (${status}). ${live ? "The old one keeps running." : ""} The reason is in the deploy's log on Render.`);

  say(`the new version is running; watching it for ${Number(env.WATCH_MINUTES) || 5} minutes`);
  const wrong = await problem(since, WATCH_MS);
  if (!wrong) return say("the new version works");
  say(`PROBLEM: ${wrong}`);
  await goBack(live);
  throw new Stop(`The new version was taken back: ${wrong}`);
}

main().catch((error) => {
  console.error(error instanceof Stop ? error.message : error);
  process.exitCode = 1;
});
