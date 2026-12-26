import { createVerify, generateKeyPairSync } from "node:crypto";
import { FcmClient, fcmAccountFromEnv, type FetchLike } from "./fcm-client";

const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const PEM = privateKey.export({ type: "pkcs8", format: "pem" }).toString();
const KEY_JSON = { type: "service_account", project_id: "eco-test", client_email: "push@eco-test.iam.gserviceaccount.com", private_key: PEM, token_uri: "https://oauth2.example.test/token" };
const ACCOUNT = fcmAccountFromEnv({ FCM_SERVICE_ACCOUNT: JSON.stringify(KEY_JSON) })!;
const fromBase64url = (s: string) => Buffer.from(s.replace(/-/g, "+").replace(/_/g, "/"), "base64").toString("utf8");

/** A fake fetch: answers in order and records every call. */
function fakeFetch(...answers: { status: number; body?: unknown }[]) {
  const calls: { url: string; headers: Record<string, string>; body: string }[] = [];
  const fn: FetchLike = async (url, init) => {
    calls.push({ url, headers: init.headers, body: init.body });
    const next = answers.shift() ?? { status: 500, body: {} };
    return { ok: next.status >= 200 && next.status < 300, status: next.status, json: async () => next.body ?? {} };
  };
  return { fn, calls };
}
const tokenOk = { status: 200, body: { access_token: "access-1", expires_in: 3600 } };

describe("FCM settings", () => {
  it("is off without FCM_SERVICE_ACCOUNT", () => {
    expect(fcmAccountFromEnv({})).toBeNull();
    expect(fcmAccountFromEnv({ FCM_SERVICE_ACCOUNT: "  " })).toBeNull();
  });

  it("reads the key JSON as is or base64-encoded, with escaped line breaks", () => {
    const escaped = JSON.stringify({ ...KEY_JSON, private_key: PEM.replace(/\n/g, "\\n") });
    for (const raw of [JSON.stringify(KEY_JSON), Buffer.from(JSON.stringify(KEY_JSON)).toString("base64"), escaped]) {
      expect(fcmAccountFromEnv({ FCM_SERVICE_ACCOUNT: raw })).toEqual({ projectId: "eco-test", clientEmail: KEY_JSON.client_email, privateKey: PEM, tokenUri: KEY_JSON.token_uri });
    }
    expect(fcmAccountFromEnv({ FCM_SERVICE_ACCOUNT: JSON.stringify(KEY_JSON), FCM_PROJECT_ID: "other" })!.projectId).toBe("other");
  });

  it("accepts the same key under FIREBASE_SERVICE_ACCOUNT_JSON, or as three FIREBASE_* variables", () => {
    const expected = { projectId: "eco-test", clientEmail: KEY_JSON.client_email, privateKey: PEM, tokenUri: KEY_JSON.token_uri };
    expect(fcmAccountFromEnv({ FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify(KEY_JSON) })).toEqual(expected);
    expect(fcmAccountFromEnv({ FIREBASE_SERVICE_ACCOUNT_JSON: Buffer.from(JSON.stringify(KEY_JSON)).toString("base64") })).toEqual(expected);
    const quoted = `"${PEM.replace(/\n/g, "\\n")}"`;
    const three = fcmAccountFromEnv({ FIREBASE_PROJECT_ID: "eco-test", FIREBASE_CLIENT_EMAIL: KEY_JSON.client_email, FIREBASE_PRIVATE_KEY: quoted })!;
    expect(three).toMatchObject({ projectId: "eco-test", clientEmail: KEY_JSON.client_email, privateKey: PEM });
    // FCM_SERVICE_ACCOUNT wins when both are set.
    const both = { FCM_SERVICE_ACCOUNT: JSON.stringify(KEY_JSON), FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({ ...KEY_JSON, project_id: "ignored" }) };
    expect(fcmAccountFromEnv(both)!.projectId).toBe("eco-test");
  });

  it("PUSH_ENABLED=false turns push off even with a key", () => {
    expect(fcmAccountFromEnv({ FCM_SERVICE_ACCOUNT: JSON.stringify(KEY_JSON), PUSH_ENABLED: "false" })).toBeNull();
  });

  it("names the variable that is wrong", () => {
    expect(() => fcmAccountFromEnv({ FIREBASE_SERVICE_ACCOUNT_JSON: "{nope" })).toThrow(/FIREBASE_SERVICE_ACCOUNT_JSON is neither JSON/);
  });

  it("reports a key it cannot use", () => {
    expect(() => fcmAccountFromEnv({ FCM_SERVICE_ACCOUNT: "{not json" })).toThrow(/neither JSON/);
    expect(() => fcmAccountFromEnv({ FCM_SERVICE_ACCOUNT: JSON.stringify({ project_id: "x" }) })).toThrow(/client_email and private_key/);
  });
});

describe("FcmClient", () => {
  it("signs a one-hour RS256 assertion for the messaging scope", () => {
    const jwt = new FcmClient(ACCOUNT).assertion(1_700_000_000);
    const [header, claims, signature] = jwt.split(".");
    expect(JSON.parse(fromBase64url(header))).toEqual({ alg: "RS256", typ: "JWT" });
    expect(JSON.parse(fromBase64url(claims))).toEqual({
      iss: KEY_JSON.client_email,
      scope: "https://www.googleapis.com/auth/firebase.messaging",
      aud: KEY_JSON.token_uri,
      iat: 1_700_000_000,
      exp: 1_700_003_600,
    });
    const sig = Buffer.from(signature.replace(/-/g, "+").replace(/_/g, "/"), "base64");
    expect(createVerify("RSA-SHA256").update(`${header}.${claims}`).verify(publicKey, sig)).toBe(true);
  });

  it("signs in once, then sends each message to the project's v1 endpoint with the cached token", async () => {
    const { fn, calls } = fakeFetch(tokenOk, { status: 200 }, { status: 200 });
    const client = new FcmClient(ACCOUNT, fn);
    expect(await client.send("device-a", { title: "New job", body: "Complaint CMP-1", data: { entityId: "c1" } })).toEqual({ ok: true });
    expect(await client.send("device-b", { title: "Hi", body: "" })).toEqual({ ok: true });
    expect(calls.map((c) => c.url)).toEqual([KEY_JSON.token_uri, "https://fcm.googleapis.com/v1/projects/eco-test/messages:send", "https://fcm.googleapis.com/v1/projects/eco-test/messages:send"]);
    expect(new URLSearchParams(calls[0].body).get("grant_type")).toBe("urn:ietf:params:oauth:grant-type:jwt-bearer");
    expect(calls[1].headers.Authorization).toBe("Bearer access-1");
    expect(JSON.parse(calls[1].body)).toEqual({
      message: {
        token: "device-a",
        notification: { title: "New job", body: "Complaint CMP-1" },
        data: { entityId: "c1" },
        android: { priority: "HIGH", notification: { sound: "default" } },
        apns: { payload: { aps: { sound: "default" } } },
      },
    });
  });

  it("signs in again once when Firebase refuses the access token", async () => {
    const { fn, calls } = fakeFetch(tokenOk, { status: 401, body: { error: { status: "UNAUTHENTICATED" } } }, { status: 200, body: { access_token: "access-2" } }, { status: 200 });
    expect(await new FcmClient(ACCOUNT, fn).send("device-a", { title: "t", body: "b" })).toEqual({ ok: true });
    expect(calls[3].headers.Authorization).toBe("Bearer access-2");
  });

  it("marks tokens Firebase no longer knows, and only those, for deletion", async () => {
    const unregistered = { status: 404, body: { error: { status: "NOT_FOUND", message: "Requested entity was not found.", details: [{ "@type": "type.googleapis.com/google.firebase.fcm.v1.FcmError", errorCode: "UNREGISTERED" }] } } };
    const badToken = { status: 400, body: { error: { status: "INVALID_ARGUMENT", message: "The registration token is not a valid FCM registration token" } } };
    const badPayload = { status: 400, body: { error: { status: "INVALID_ARGUMENT", message: "Invalid value at 'message.data'" } } };
    const busy = { status: 503, body: { error: { status: "UNAVAILABLE", message: "try later" } } };
    const { fn } = fakeFetch(tokenOk, unregistered, badToken, badPayload, busy);
    const client = new FcmClient(ACCOUNT, fn);
    expect(await client.send("a", { title: "t", body: "b" })).toMatchObject({ ok: false, invalidToken: true });
    expect(await client.send("b", { title: "t", body: "b" })).toMatchObject({ ok: false, invalidToken: true });
    expect(await client.send("c", { title: "t", body: "b" })).toMatchObject({ ok: false, invalidToken: false });
    expect(await client.send("d", { title: "t", body: "b" })).toEqual({ ok: false, invalidToken: false, error: "503 UNAVAILABLE try later", unavailable: true });
  });

  it("never throws: a failed sign-in or network error becomes a result", async () => {
    const refused = fakeFetch({ status: 400, body: { error: "invalid_grant", error_description: "Invalid JWT Signature." } });
    expect(await new FcmClient(ACCOUNT, refused.fn).send("a", { title: "t", body: "b" })).toEqual({ ok: false, error: "Firebase sign-in failed (400): Invalid JWT Signature." });
    const offline: FetchLike = async () => {
      throw new Error("getaddrinfo ENOTFOUND fcm.googleapis.com");
    };
    expect(await new FcmClient(ACCOUNT, offline).send("a", { title: "t", body: "b" })).toEqual({ ok: false, error: "getaddrinfo ENOTFOUND fcm.googleapis.com", unavailable: true });
  });
});
