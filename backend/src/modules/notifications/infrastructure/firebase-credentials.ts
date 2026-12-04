export interface FirebaseServiceAccount {
  projectId: string;
  clientEmail: string;
  privateKey: string;
}

/** Undo what env editors do to a PEM key: wrapping quotes and \n escapes. */
const key = (value: string): string => {
  const unquoted = value.trim().replace(/^(["'])([\s\S]*)\1$/, "$2");
  const pem = unquoted.replace(/\\n/g, "\n").trim();
  return pem.endsWith("\n") ? pem : `${pem}\n`;
};

/**
 * The Firebase service account, from the environment only (never from a file in the repo):
 *  - FIREBASE_SERVICE_ACCOUNT_JSON: the downloaded JSON, raw or base64-encoded; or
 *  - FIREBASE_PROJECT_ID + FIREBASE_CLIENT_EMAIL + FIREBASE_PRIVATE_KEY (\n escapes allowed).
 * Returns null when nothing (or something unusable) is set.
 */
export const firebaseServiceAccount = (env: NodeJS.ProcessEnv = process.env): FirebaseServiceAccount | null => {
  const raw = env.FIREBASE_SERVICE_ACCOUNT_JSON?.trim();
  if (raw) {
    try {
      const json = JSON.parse(raw.startsWith("{") ? raw : Buffer.from(raw, "base64").toString("utf8")) as Record<string, unknown>;
      const projectId = String(json.project_id ?? "");
      const clientEmail = String(json.client_email ?? "");
      const privateKey = String(json.private_key ?? "");
      return projectId && clientEmail && privateKey ? { projectId, clientEmail, privateKey: key(privateKey) } : null;
    } catch {
      return null;
    }
  }
  const projectId = env.FIREBASE_PROJECT_ID?.trim();
  const clientEmail = env.FIREBASE_CLIENT_EMAIL?.trim();
  const privateKey = env.FIREBASE_PRIVATE_KEY;
  return projectId && clientEmail && privateKey ? { projectId, clientEmail, privateKey: key(privateKey) } : null;
};
