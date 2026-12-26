import { AknexusProvider, TEXT_MESSAGES, createProvider, messageText, whatsappEnv } from "./whatsapp-providers";
import { WHATSAPP_EVENTS } from "../domain/whatsapp.types";

const env = whatsappEnv({ WHATSAPP_PROVIDER: "aknexus", WHATSAPP_INSTANCE_ID: " INST123 ", WHATSAPP_API_KEY: "secret-token" });

function reply(status: number, body: unknown) {
  return jest.fn().mockResolvedValue({ status, text: async () => (typeof body === "string" ? body : JSON.stringify(body)) });
}

describe("AK Nexus WhatsApp", () => {
  const realFetch = global.fetch;
  afterEach(() => {
    global.fetch = realFetch;
  });

  it("is picked by WHATSAPP_PROVIDER=aknexus and reads the instance id", () => {
    expect(createProvider(env)).toBeInstanceOf(AknexusProvider);
    expect(env.instanceId).toBe("INST123");
  });

  it("has words for every WhatsApp event", () => {
    for (const event of WHATSAPP_EVENTS) expect(TEXT_MESSAGES[event]).toBeTruthy();
  });

  it("fills the variables in order, and the code for OTP messages", () => {
    expect(messageText({ template: "complaint_rating_request", params: ["Asha", "CMP-0007", "https://x.in/rate/abc"] })).toBe(
      "Hello Asha, the service for complaint CMP-0007 is done. Please rate it here: https://x.in/rate/abc\nAfter your rating you will receive an OTP. Share it only if you are satisfied.",
    );
    expect(messageText({ template: "service_otp", params: [], otp: "482913" })).toContain("is 482913.");
    expect(messageText({ template: "engineer_assigned", params: ["Asha", "CMP-0007", "reassigned"] })).toBe("Hello Asha, an engineer has been reassigned for your complaint CMP-0007.");
    expect(messageText({ template: "renamed_template", params: ["a", "b"] })).toBe("a\nb");
  });

  it("posts one JSON text message with the token in the body, not the URL", async () => {
    const fetch = reply(200, { status: "success", message: { key: { id: "MSG1" } } });
    global.fetch = fetch as any;
    const out = await new AknexusProvider(env).send({ to: "919876543210", template: "service_otp", language: "en", params: [], otp: "123456" });
    expect(out).toEqual({ ok: true, providerMsgId: "MSG1" });
    const [url, init] = fetch.mock.calls[0];
    expect(url).toBe("https://app.aknexus.in/api/send");
    expect(url).not.toContain("secret-token");
    expect(init.method).toBe("POST");
    const body = JSON.parse(init.body);
    expect(body).toMatchObject({ number: "919876543210", type: "text", instance_id: "INST123", access_token: "secret-token" });
    expect(body.message).toContain("123456");
  });

  it("reports a refusal as failed, without the token in the error", async () => {
    global.fetch = reply(200, { status: "error", message: "Instance secret-token is not connected" }) as any;
    const out = await new AknexusProvider(env).send({ to: "919876543210", template: "complaint_closed", language: "en", params: ["Asha", "CMP-1"] });
    expect(out.ok).toBe(false);
    expect(out.error).toBe("AK Nexus 200: Instance [token] is not connected");
  });

  it("fails on an HTTP error or a reply that is not JSON", async () => {
    global.fetch = reply(500, "Server error") as any;
    expect(await new AknexusProvider(env).send({ to: "91", template: "complaint_closed", language: "en", params: [] })).toEqual({ ok: false, error: "AK Nexus 500: Server error", unavailable: true });
    global.fetch = reply(200, "<html>login</html>") as any;
    expect((await new AknexusProvider(env).send({ to: "91", template: "complaint_closed", language: "en", params: [] })).ok).toBe(false);
  });

  it("sends nothing without the instance id or token", async () => {
    const fetch = jest.fn();
    global.fetch = fetch as any;
    const out = await new AknexusProvider(whatsappEnv({ WHATSAPP_PROVIDER: "aknexus", WHATSAPP_API_KEY: "t" })).send({ to: "91", template: "x", language: "en", params: [] });
    expect(out.ok).toBe(false);
    expect(fetch).not.toHaveBeenCalled();
  });
});
