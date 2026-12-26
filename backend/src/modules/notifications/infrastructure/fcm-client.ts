import { createSign } from "node:crypto";

/** The parts of a Firebase service account key the sender needs. */
export interface FcmServiceAccount {
  projectId: string;
  clientEmail: string;
  privateKey: string;
  tokenUri: string;
}

/**
 * Reads the Firebase service account key (Project settings > Service accounts > Generate new
 * private key). Accepted, first one set wins:
 *  - FCM_SERVICE_ACCOUNT, or FIREBASE_SERVICE_ACCOUNT_JSON (the same key, pasted as is or base64-encoded);
 *  - FIREBASE_PROJECT_ID + FIREBASE_CLIENT_EMAIL + FIREBASE_PRIVATE_KEY.
 * FCM_PROJECT_ID overrides the project id. Null when push is not set up (or PUSH_ENABLED=false).
 * Throws when it is set but not usable, so the mistake is reported at start-up.
 */
export function fcmAccountFromEnv(env: NodeJS.ProcessEnv = process.env): FcmServiceAccount | null {
  if (String(env.PUSH_ENABLED ?? "").trim().toLowerCase() === "false") return null;
  const fcm = String(env.FCM_SERVICE_ACCOUNT ?? "").trim();
  const raw = fcm || String(env.FIREBASE_SERVICE_ACCOUNT_JSON ?? "").trim();
  const name = fcm ? "FCM_SERVICE_ACCOUNT" : "FIREBASE_SERVICE_ACCOUNT_JSON";
  if (!raw) {
    const parts = { project_id: env.FIREBASE_PROJECT_ID, client_email: env.FIREBASE_CLIENT_EMAIL, private_key: env.FIREBASE_PRIVATE_KEY };
    if (!parts.project_id && !parts.client_email && !parts.private_key) return null;
    return accountFrom(parts, env, "FIREBASE_PROJECT_ID / FIREBASE_CLIENT_EMAIL / FIREBASE_PRIVATE_KEY");
  }
  let json: Record<string, unknown>;
  try {
    json = JSON.parse(raw.startsWith("{") ? raw : Buffer.from(raw, "base64").toString("utf8"));
  } catch {
    throw new Error(`${name} is neither JSON nor base64-encoded JSON`);
  }
  return accountFrom(json, env, name);
}

function accountFrom(json: Record<string, unknown>, env: NodeJS.ProcessEnv, name: string): FcmServiceAccount {
  const projectId = String(env.FCM_PROJECT_ID ?? "").trim() || String(json.project_id ?? "");
  const clientEmail = String(json.client_email ?? "");
  // A key pasted into a one-line setting often carries "\n" instead of line breaks, or wrapping quotes.
  const pem = String(json.private_key ?? "")
    .trim()
    .replace(/^(["'])([\s\S]*)\1$/, "$2")
    .replace(/\\n/g, "\n");
  const privateKey = pem.endsWith("\n") ? pem : `${pem}\n`;
  if (!projectId || !clientEmail || !privateKey.includes("PRIVATE KEY"))
    throw new Error(`${name} needs project_id, client_email and private_key`);
  return { projectId, clientEmail, privateKey, tokenUri: String(json.token_uri ?? "") || "https://oauth2.googleapis.com/token" };
}

export interface PushMessage {
  title: string;
  body: string;
  /** Extra keys for the app (FCM data values are strings). */
  data?: Record<string, string>;
}

/** The outcome of one send. `invalidToken`: FCM no longer knows the token, so it should be deleted. */
export interface PushResult {
  ok: boolean;
  invalidToken?: boolean;
  error?: string;
  /** Firebase itself did not work (no answer, 5xx, too many requests): worth trying again later. */
  unavailable?: boolean;
}

/** What the sender needs from fetch (the global one by default; a fake in tests). */
export type FetchLike = (
  url: string,
  init: { method: string; headers: Record<string, string>; body: string; signal: AbortSignal },
) => Promise<{ ok: boolean; status: number; json(): Promise<unknown> }>;

const SCOPE = "https://www.googleapis.com/auth/firebase.messaging";
const TIMEOUT_MS = 10_000;
const base64url = (input: Buffer | string) =>
  Buffer.from(input).toString("base64").replace(/=+$/, "").replace(/\+/g, "-").replace(/\//g, "_");

/** FCM v1 puts the reason in error.details[].errorCode, otherwise in error.status. */
function errorCode(body: any): string | undefined {
  const details: any[] = Array.isArray(body?.error?.details) ? body.error.details : [];
  return details.find((d) => typeof d?.errorCode === "string")?.errorCode ?? body?.error?.status;
}

/**
 * Firebase Cloud Messaging HTTP v1 with a service account: an OAuth2 access token from a signed
 * JWT (cached until shortly before it expires), then one request per device token.
 */
export class FcmClient {
  private access: { token: string; expiresAt: number } | null = null;

  constructor(
    private readonly account: FcmServiceAccount,
    private readonly fetchImpl: FetchLike = fetch as unknown as FetchLike,
    private readonly apiBase = "https://fcm.googleapis.com",
  ) {}

  get projectId(): string {
    return this.account.projectId;
  }

  /** The signed JWT for Google's jwt-bearer grant (RS256, valid one hour). */
  assertion(nowSeconds = Math.floor(Date.now() / 1000)): string {
    const header = base64url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
    const claims = base64url(
      JSON.stringify({ iss: this.account.clientEmail, scope: SCOPE, aud: this.account.tokenUri, iat: nowSeconds, exp: nowSeconds + 3600 }),
    );
    const signature = createSign("RSA-SHA256").update(`${header}.${claims}`).sign(this.account.privateKey);
    return `${header}.${claims}.${base64url(signature)}`;
  }

  private async accessToken(renew: boolean): Promise<string> {
    if (!renew && this.access && this.access.expiresAt > Date.now() + 60_000) return this.access.token;
    const res = await this.fetchImpl(this.account.tokenUri, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: this.assertion() }).toString(),
      signal: AbortSignal.timeout(TIMEOUT_MS),
    });
    const body = (await res.json().catch(() => ({}))) as { access_token?: string; expires_in?: number; error?: string; error_description?: string };
    if (!res.ok || !body.access_token)
      throw new Error(`Firebase sign-in failed (${res.status}): ${body.error_description ?? body.error ?? "no access token"}`);
    this.access = { token: body.access_token, expiresAt: Date.now() + (Number(body.expires_in) || 3600) * 1000 };
    return this.access.token;
  }

  /** Sends one notification to one device. Never throws. */
  async send(token: string, message: PushMessage): Promise<PushResult> {
    const payload = JSON.stringify({
      message: {
        token,
        notification: { title: message.title, body: message.body },
        data: message.data ?? {},
        android: { priority: "HIGH", notification: { sound: "default" } },
        apns: { payload: { aps: { sound: "default" } } },
      },
    });
    try {
      for (let attempt = 0; attempt < 2; attempt++) {
        const access = await this.accessToken(attempt > 0);
        const res = await this.fetchImpl(`${this.apiBase}/v1/projects/${encodeURIComponent(this.account.projectId)}/messages:send`, {
          method: "POST",
          headers: { Authorization: `Bearer ${access}`, "Content-Type": "application/json" },
          body: payload,
          signal: AbortSignal.timeout(TIMEOUT_MS),
        });
        if (res.ok) return { ok: true };
        const body = (await res.json().catch(() => ({}))) as any;
        // The cached access token was refused: sign in again once.
        if (res.status === 401 && attempt === 0) continue;
        const code = errorCode(body);
        const text = String(body?.error?.message ?? "");
        const invalidToken = res.status === 404 || code === "UNREGISTERED" || (code === "INVALID_ARGUMENT" && /registration token/i.test(text));
        const unavailable = res.status >= 500 || res.status === 429;
        return { ok: false, invalidToken, error: [res.status, code, text].filter(Boolean).join(" "), ...(unavailable ? { unavailable } : {}) };
      }
      return { ok: false, error: "Firebase refused the access token" };
    } catch (error) {
      // A refused key (sign-in failed) is not an outage; no answer at all is.
      const refused = /^Firebase sign-in failed \(4/.test((error as Error).message);
      return { ok: false, error: (error as Error).message, ...(refused ? {} : { unavailable: true }) };
    }
  }
}
