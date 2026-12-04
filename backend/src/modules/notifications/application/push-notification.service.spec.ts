import { firebaseServiceAccount } from "../infrastructure/firebase-credentials";
import { PushNotificationService, toFcmData } from "./push-notification.service";

const ACCOUNT = { project_id: "demo-project", client_email: "svc@demo-project.iam.gserviceaccount.com", private_key: "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n" };

describe("firebaseServiceAccount", () => {
  it("reads raw JSON, base64 JSON, or the three separate variables, and turns \n into newlines", () => {
    const raw = firebaseServiceAccount({ FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify(ACCOUNT) });
    expect(raw).toEqual({ projectId: "demo-project", clientEmail: ACCOUNT.client_email, privateKey: "-----BEGIN PRIVATE KEY-----\nabc\n-----END PRIVATE KEY-----\n" });
    expect(firebaseServiceAccount({ FIREBASE_SERVICE_ACCOUNT_JSON: Buffer.from(JSON.stringify(ACCOUNT)).toString("base64") })).toEqual(raw);
    expect(firebaseServiceAccount({ FIREBASE_PROJECT_ID: "demo-project", FIREBASE_CLIENT_EMAIL: ACCOUNT.client_email, FIREBASE_PRIVATE_KEY: ACCOUNT.private_key })).toEqual(raw);
  });

  it("returns null when nothing usable is set", () => {
    expect(firebaseServiceAccount({})).toBeNull();
    expect(firebaseServiceAccount({ FIREBASE_SERVICE_ACCOUNT_JSON: "not json" })).toBeNull();
    expect(firebaseServiceAccount({ FIREBASE_SERVICE_ACCOUNT_JSON: JSON.stringify({ project_id: "x" }) })).toBeNull();
    expect(firebaseServiceAccount({ FIREBASE_PROJECT_ID: "x" })).toBeNull();
  });
});

describe("toFcmData", () => {
  it("keeps strings, stringifies other values and drops null/undefined", () => {
    expect(toFcmData({ a: "x", b: 2, c: null, d: undefined, e: { f: 1 } })).toEqual({ a: "x", b: "2", e: '{"f":1}' });
  });
});

describe("PushNotificationService.sendToUsers", () => {
  const sqlWith = (tokens: { userId: string; fcmToken: string }[]) => {
    const exec = jest.fn(async () => 1);
    return { sql: { all: jest.fn(async () => tokens), exec } as any, exec };
  };

  it("reports disabled for everyone when Firebase is not configured", async () => {
    const { sql } = sqlWith([]);
    const service = new PushNotificationService(sql);
    const out = await service.sendToUsers([{ userId: "u1", message: { title: "t" } }]);
    expect(out.get("u1")).toEqual({ status: "disabled", sent: 0 });
    expect(sql.all).not.toHaveBeenCalled();
  });

  it("sends to every device, deletes tokens FCM rejects, and reports users without devices", async () => {
    const { sql, exec } = sqlWith([
      { userId: "u1", fcmToken: "good-token" },
      { userId: "u1", fcmToken: "dead-token" },
      { userId: "u3", fcmToken: "dead-only" },
    ]);
    const sendEach = jest.fn(async (messages: { token: string }[]) => ({
      responses: messages.map((m) => (m.token.includes("dead") ? { success: false, error: { code: "messaging/registration-token-not-registered" } } : { success: true })),
    }));
    const service = new PushNotificationService(sql);
    service.useMessaging({ sendEach } as never);
    const out = await service.sendToUsers([
      { userId: "u1", message: { title: "Hello", data: { event: "lead_assigned" } } },
      { userId: "u2", message: { title: "Hello" } },
      { userId: "u3", message: { title: "Hello" } },
    ]);
    expect(out.get("u1")).toMatchObject({ status: "sent", sent: 1 });
    expect(out.get("u2")).toEqual({ status: "no_device", sent: 0 });
    expect(out.get("u3")).toMatchObject({ status: "no_device", sent: 0 });
    const messages = sendEach.mock.calls[0][0] as any[];
    expect(messages.map((m) => m.token)).toEqual(["good-token", "dead-token", "dead-only"]);
    expect(messages[0]).toMatchObject({ notification: { title: "Hello", body: "" }, data: { event: "lead_assigned" }, android: { priority: "high", notification: { channelId: "high_importance_channel" } } });
    expect(exec).toHaveBeenCalledWith(expect.stringContaining("DELETE FROM leads.device_tokens WHERE fcm_token = ANY"), [["dead-token", "dead-only"]]);
  });

  it("never throws when FCM itself fails", async () => {
    const { sql } = sqlWith([{ userId: "u1", fcmToken: "t" }]);
    const service = new PushNotificationService(sql);
    service.useMessaging({ sendEach: async () => { throw new Error("network down"); } } as never);
    const out = await service.sendToUsers([{ userId: "u1", message: { title: "x" } }]);
    expect(out.get("u1")).toMatchObject({ status: "failed", sent: 0, error: "network down" });
  });
});
