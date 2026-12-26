// node --test tools/deploy-backend.test.mjs     Runs the deploy tool against a stand-in for Render and for the API.
import assert from "node:assert/strict";
import { execFile } from "node:child_process";
import { createServer } from "node:http";
import test from "node:test";
import { fileURLToPath } from "node:url";

const TOOL = fileURLToPath(new URL("./deploy-backend.mjs", import.meta.url));

/** `deploys` newest first. `next` = the statuses a new deploy goes through. `api(state)` answers the API's requests. */
async function world({ deploys, next = ["build_in_progress", "update_in_progress", "live"], back = ["update_in_progress", "live"], queued = false, api = () => ({ ready: 200 }) }) {
  const calls = [];
  const plans = new Map();
  const running = () => deploys.find((d) => d.status === "live")?.id;
  const add = (plan, commit) => {
    const deploy = { id: `dep-${deploys.length + 1}`, status: "created", commit: { id: commit, message: "Next\n\ndetails" } };
    plans.set(deploy.id, [...plan]);
    deploys.unshift(deploy);
    return deploy;
  };
  const server = createServer((request, response) => {
    let body = "";
    request.on("data", (d) => (body += d)).on("end", () => {
      const json = (status, value) => response.writeHead(status, { "Content-Type": "application/json" }).end(value === undefined ? "" : JSON.stringify(value));
      const { url, method } = request;
      if (url.startsWith("/api/")) {
        const state = api({ running: running(), headers: request.headers });
        if (url === "/api/health/ready") return json(state.ready, {});
        return state.metrics ? response.end(state.metrics) : json(404, {});
      }
      calls.push(`${method} ${url} ${body}`.trim());
      if (request.headers.authorization !== "Bearer key") return json(401, { message: "Unauthorized" });
      if (method === "POST") {
        const input = JSON.parse(body);
        if (url === "/v1/services/srv-1/rollback" && deploys.find((d) => d.id === input.deployId)?.status !== "deactivated") return json(400, { message: "not a version to go back to" });
        const deploy = url.endsWith("/rollback") ? add(back, "old") : add(next, input.commitId ?? "newest0");
        return queued ? json(202) : json(201, deploy);
      }
      const one = url.match(/\/deploys\/(dep-\d+)$/);
      if (!one) return json(200, deploys.map((deploy) => ({ deploy, cursor: "x" })));
      const deploy = deploys.find((d) => d.id === one[1]);
      const plan = plans.get(deploy.id);
      if (plan?.length) deploy.status = plan.shift();
      if (deploy.status === "live") for (const d of deploys) if (d !== deploy && d.status === "live") d.status = "deactivated";
      json(200, deploy);
    });
  });
  await new Promise((resolve) => server.listen(0, "127.0.0.1", resolve));
  const base = `http://127.0.0.1:${server.address().port}`;
  const run = (args = [], extra = {}) =>
    new Promise((resolve) =>
      execFile(process.execPath, [TOOL, ...args], { env: { PATH: process.env.PATH, SystemRoot: process.env.SystemRoot, RENDER_API_URL: `${base}/v1`, RENDER_API_KEY: "key", RENDER_SERVICE_ID: "srv-1", API_URL: `${base}/api`, POLL_MS: "20", ...extra } }, (error, stdout, stderr) => {
        server.close();
        server.closeAllConnections();
        resolve({ code: error ? error.code : 0, out: stdout + stderr });
      }),
    );
  return { run, calls, running };
}
const old = () => [{ id: "dep-1", status: "live", commit: { id: "aaaaaaaaaa", message: "Before" } }];
const metrics = (start, all, failed) => `http_request_duration_seconds_count{method="GET",route="/x"} ${all}\nhttp_request_errors_total{method="GET",route="/x"} ${failed}\nprocess_start_time_seconds ${start}\n`;

test("a version that works stays", async () => {
  const w = await world({ deploys: old() });
  const { code, out } = await w.run(["--commit", "abc1234"]);
  assert.equal(code, 0, out);
  assert.match(out, /the new version works/);
  assert.ok(w.calls.includes('POST /v1/services/srv-1/deploys {"commitId":"abc1234"}'));
  assert.equal(w.running(), "dep-2");
});

test("a deploy that has to wait for another one is followed too", async () => {
  const w = await world({ deploys: old(), queued: true });
  const { code, out } = await w.run();
  assert.equal(code, 0, out);
  assert.equal(w.running(), "dep-2");
});

test("a version that does not build leaves the old one running", async () => {
  const w = await world({ deploys: old(), next: ["build_in_progress", "build_failed"] });
  const { code, out } = await w.run();
  assert.equal(code, 1);
  assert.match(out, /did not start \(build_failed\)\. The old one keeps running/);
  assert.equal(w.running(), "dep-1");
  assert.ok(!w.calls.some((c) => c.includes("/rollback")));
});

test("a version that stops answering is taken back", async () => {
  const w = await world({ deploys: old(), api: ({ running }) => ({ ready: running === "dep-2" ? 503 : 200 }) });
  const { code, out } = await w.run();
  assert.equal(code, 1);
  assert.match(out, /three checks in a row failed: it answered 503/);
  assert.match(out, /the old version is running again/);
  assert.ok(w.calls.includes('POST /v1/services/srv-1/rollback {"deployId":"dep-1"}'));
  assert.equal(w.running(), "dep-3");
});

test("a rollback that has to wait for another deploy is followed too", async () => {
  const w = await world({ deploys: old(), queued: true, api: ({ running }) => ({ ready: running === "dep-2" ? 503 : 200 }) });
  const { code, out } = await w.run();
  assert.equal(code, 1);
  assert.match(out, /the old version is running again/);
  assert.equal(w.running(), "dep-3");
});

test("one failed check is not enough", async () => {
  let n = 0;
  const w = await world({ deploys: old(), api: () => ({ ready: ++n % 3 === 0 ? 503 : 200 }) });
  const { code, out } = await w.run();
  assert.equal(code, 0, out);
});

test("a version that is up but fails its requests is taken back; the old servers do not count", async () => {
  const soon = Date.now() / 1000 + 60;
  let n = 0;
  const w = await world({
    deploys: old(),
    api: ({ running, headers }) => ({ ready: 200, metrics: headers.authorization === "Bearer m" ? (running === "dep-2" && ++n > 3 ? metrics(soon, 100, 9) : metrics(1000, 100000, 90000)) : "" }),
  });
  const { code, out } = await w.run([], { METRICS_TOKEN: "m" });
  assert.equal(code, 1);
  assert.match(out, /9 of 100 requests failed/);
  assert.equal(w.running(), "dep-3");
});

test("a few failures among many requests are normal", async () => {
  const soon = Date.now() / 1000 + 60;
  const w = await world({ deploys: old(), api: () => ({ ready: 200, metrics: metrics(soon, 1000, 9) }) });
  const { code, out } = await w.run([], { METRICS_TOKEN: "m" });
  assert.equal(code, 0, out);
  assert.match(out, /1000 requests, 9 failed/);
});

test("says so loudly when going back does not work", async () => {
  const w = await world({ deploys: old(), back: ["update_failed"], api: () => ({ ready: 500 }) });
  const { code, out } = await w.run();
  assert.equal(code, 1);
  assert.match(out, /THE ROLLBACK DID NOT WORK \(update_failed\)/);
});

test("--rollback puts the previous version back", async () => {
  const w = await world({ deploys: [{ id: "dep-3", status: "live" }, { id: "dep-2", status: "build_failed" }, { id: "dep-1", status: "deactivated" }] });
  const { code, out } = await w.run(["--rollback"]);
  assert.equal(code, 0, out);
  assert.deepEqual(w.calls.filter((c) => c.startsWith("POST")), ['POST /v1/services/srv-1/rollback {"deployId":"dep-1"}']);
});

test("explains missing settings and a refused key", async () => {
  assert.match((await (await world({ deploys: old() })).run([], { API_URL: "" })).out, /Set API_URL first/);
  assert.match((await (await world({ deploys: old() })).run([], { RENDER_API_KEY: "wrong" })).out, /Render answered 401/);
});
