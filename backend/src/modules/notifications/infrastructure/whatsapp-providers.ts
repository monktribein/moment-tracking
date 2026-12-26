import { Logger } from "@nestjs/common";
import type { OutboundMessage, SendResult, WhatsAppProvider } from "../domain/whatsapp.types";

export interface WhatsAppEnv {
  provider: string;
  apiUrl: string;
  apiKey: string;
  phoneNumberId: string;
  /** AK Nexus Instance ID. */
  instanceId: string;
  sender: string;
  appName: string;
  timeoutMs: number;
}

export const whatsappEnv = (env: NodeJS.ProcessEnv = process.env): WhatsAppEnv => ({
  provider: (env.WHATSAPP_PROVIDER ?? "log").trim().toLowerCase(),
  apiUrl: env.WHATSAPP_API_URL ?? "",
  apiKey: env.WHATSAPP_API_KEY ?? "",
  phoneNumberId: env.WHATSAPP_PHONE_NUMBER_ID ?? "",
  instanceId: (env.WHATSAPP_INSTANCE_ID ?? "").trim(),
  sender: env.WHATSAPP_SENDER ?? "",
  appName: env.WHATSAPP_APP_NAME ?? "",
  timeoutMs: Number(env.WHATSAPP_TIMEOUT_MS) > 0 ? Number(env.WHATSAPP_TIMEOUT_MS) : 10_000,
});

const failure = (error: unknown): SendResult => ({ ok: false, error: String((error as Error)?.message ?? error).slice(0, 300), unavailable: true });
const refused = (status: number, error: string): SendResult => ({ ok: false, error: error.slice(0, 300), ...(status >= 500 || status === 429 ? { unavailable: true } : {}) });

async function post(url: string, init: RequestInit, timeoutMs: number): Promise<{ status: number; body: any }> {
  const response = await fetch(url, { ...init, signal: AbortSignal.timeout(timeoutMs) });
  const text = await response.text();
  let body: any = text;
  try {
    body = JSON.parse(text);
  } catch {
    /* keep text */
  }
  return { status: response.status, body };
}

/** Development provider: writes the message to the log and reports success. The OTP is hidden unless WHATSAPP_LOG_OTP=true (never in production). */
export class LogProvider implements WhatsAppProvider {
  readonly name = "log";
  private readonly logger = new Logger("WhatsApp[log]");
  async send(m: OutboundMessage): Promise<SendResult> {
    const showOtp = process.env.WHATSAPP_LOG_OTP === "true" && process.env.NODE_ENV !== "production";
    const line = `to=${m.to} template=${m.template} params=${JSON.stringify(m.params)}${m.otp ? ` otp=${showOtp ? m.otp : "[hidden]"}` : ""}`;
    // Local runs print warnings only: someone trying the OTP steps has to see the line.
    if (showOtp) this.logger.warn(line);
    else this.logger.log(line);
    return { ok: true, providerMsgId: `log-${Date.now().toString(36)}` };
  }
}

/** Meta WhatsApp Cloud API. Authentication templates get the code in the body and the copy-code button. */
export class MetaCloudProvider implements WhatsAppProvider {
  readonly name = "meta";
  constructor(private readonly env: WhatsAppEnv) {}
  async send(m: OutboundMessage): Promise<SendResult> {
    try {
      const base = this.env.apiUrl || "https://graph.facebook.com/v20.0";
      const texts = m.otp ? [m.otp] : m.params;
      const components: unknown[] = [{ type: "body", parameters: texts.map((text) => ({ type: "text", text })) }];
      if (m.otp) components.push({ type: "button", sub_type: "url", index: "0", parameters: [{ type: "text", text: m.otp }] });
      const r = await post(
        `${base}/${this.env.phoneNumberId}/messages`,
        {
          method: "POST",
          headers: { Authorization: `Bearer ${this.env.apiKey}`, "Content-Type": "application/json" },
          body: JSON.stringify({ messaging_product: "whatsapp", to: m.to, type: "template", template: { name: m.template, language: { code: m.language }, components } }),
        },
        this.env.timeoutMs,
      );
      if (r.status >= 200 && r.status < 300) return { ok: true, providerMsgId: r.body?.messages?.[0]?.id };
      return refused(r.status, `Meta ${r.status}: ${r.body?.error?.message ?? "request failed"}`);
    } catch (error) {
      return failure(error);
    }
  }
}

/** Interakt public API. */
export class InteraktProvider implements WhatsAppProvider {
  readonly name = "interakt";
  constructor(private readonly env: WhatsAppEnv) {}
  async send(m: OutboundMessage): Promise<SendResult> {
    try {
      const digits = m.to;
      const r = await post(
        this.env.apiUrl || "https://api.interakt.ai/v1/public/message/",
        {
          method: "POST",
          headers: { Authorization: `Basic ${this.env.apiKey}`, "Content-Type": "application/json" },
          body: JSON.stringify({
            countryCode: `+${digits.slice(0, digits.length - 10)}`,
            phoneNumber: digits.slice(-10),
            type: "Template",
            template: { name: m.template, languageCode: m.language, bodyValues: m.otp ? [m.otp] : m.params, ...(m.otp ? { buttonValues: { "0": [m.otp] } } : {}) },
          }),
        },
        this.env.timeoutMs,
      );
      if (r.status >= 200 && r.status < 300 && r.body?.result !== false) return { ok: true, providerMsgId: r.body?.id };
      return refused(r.status, `Interakt ${r.status}: ${r.body?.message ?? "request failed"}`);
    } catch (error) {
      return failure(error);
    }
  }
}

/** Gupshup template API. `template.id` is the approved template id (WHATSAPP template names map to ids). */
export class GupshupProvider implements WhatsAppProvider {
  readonly name = "gupshup";
  constructor(private readonly env: WhatsAppEnv) {}
  async send(m: OutboundMessage): Promise<SendResult> {
    try {
      const form = new URLSearchParams({
        source: this.env.sender,
        destination: m.to,
        "src.name": this.env.appName,
        template: JSON.stringify({ id: m.template, params: m.otp ? [m.otp] : m.params }),
      });
      const r = await post(
        this.env.apiUrl || "https://api.gupshup.io/wa/api/v1/template/msg",
        { method: "POST", headers: { apikey: this.env.apiKey, "Content-Type": "application/x-www-form-urlencoded" }, body: form.toString() },
        this.env.timeoutMs,
      );
      if (r.status >= 200 && r.status < 300 && r.body?.status !== "error") return { ok: true, providerMsgId: r.body?.messageId };
      return refused(r.status, `Gupshup ${r.status}: ${r.body?.message ?? "request failed"}`);
    } catch (error) {
      return failure(error);
    }
  }
}

/**
 * The words of each WhatsApp message for providers that send plain text (AK Nexus), by template name.
 * The {{n}} variables are the same, in the same order, as the approved templates of the other providers.
 * A template renamed with WHATSAPP_TEMPLATE_<EVENT> falls back to its variables on separate lines.
 */
export const TEXT_MESSAGES: Record<string, string> = {
  distributor_account_activated: "Hello {{1}}, your distributor account is now active. You can sign in to the app.",
  request_submitted: "Hello {{1}}, your purchase request {{2}} has been submitted.",
  request_received: "Hello {{1}}, we have received purchase request {{2}}.",
  payment_verified: "Hello {{1}}, the payment for request {{2}} has been verified.",
  payment_rejected: "Hello {{1}}, the payment for request {{2}} was rejected. Reason: {{3}}",
  correction_required: "Hello {{1}}, request {{2}} needs a correction: {{3}}",
  request_approved: "Hello {{1}}, your purchase request {{2}} has been approved.",
  request_rejected: "Hello {{1}}, your purchase request {{2}} was rejected. Reason: {{3}}",
  request_processed: "Hello {{1}}, your purchase request {{2}} has been processed. Invoice: {{3}}",
  complaint_registered: "Your complaint {{1}} has been registered. We will update you here.",
  complaint_status_changed: "Hello {{1}}, your complaint {{2}} is now: {{3}}.",
  complaint_closed: "Hello {{1}}, your complaint {{2}} has been closed. Thank you.",
  complaint_rating_request: "Hello {{1}}, the service for complaint {{2}} is done. Please rate it here: {{3}}\nAfter your rating you will receive an OTP. Share it only if you are satisfied.",
  lead_review_request: "Hello {{1}}, {{2}} visited you today. Please give your review of the visit here: {{3}}",
  lead_visit_otp: "Your OTP for the field agent's visit is {{1}}. Tell it to the agent only if they are with you now. It is valid for 10 minutes.",
  lead_review_otp: "Your OTP to confirm your review of the visit is {{1}}. It is valid for 10 minutes. Do not share it with anyone.",
  engineer_assigned: "Hello {{1}}, an engineer has been {{3}} for your complaint {{2}}.",
  service_otp: "Your OTP to close the service request is {{1}}. Share it with the engineer only if you are satisfied. It is valid for 10 minutes.",
  registration_otp: "Your registration OTP is {{1}}. It is valid for 10 minutes. Do not share it with anyone.",
  password_reset_otp: "Your password reset OTP is {{1}}. It is valid for 10 minutes. Do not share it with anyone.",
};

/** The text for one message: the template's words with its variables filled in. */
export function messageText(m: Pick<OutboundMessage, "template" | "params" | "otp">): string {
  const values = m.otp ? [m.otp] : m.params;
  const words = TEXT_MESSAGES[m.template];
  if (!words) return values.join("\n");
  return words.replace(/\{\{(\d+)\}\}/g, (_, n: string) => values[Number(n) - 1] ?? "").replace(/ +([.,:])/g, "$1").trim();
}

/**
 * AK Nexus (app.aknexus.in): a number linked like WhatsApp Web, so no Meta templates: each message is
 * plain text from TEXT_MESSAGES. WHATSAPP_INSTANCE_ID is the Instance ID and WHATSAPP_API_KEY the
 * Access Token (WhatsApp Hub > Number Details). The token goes in the JSON body, never in the URL.
 */
export class AknexusProvider implements WhatsAppProvider {
  readonly name = "aknexus";
  constructor(private readonly env: WhatsAppEnv) {}
  async send(m: OutboundMessage): Promise<SendResult> {
    if (!this.env.apiKey || !this.env.instanceId) return { ok: false, error: "AK Nexus: WHATSAPP_INSTANCE_ID or WHATSAPP_API_KEY is empty" };
    try {
      const r = await post(
        this.env.apiUrl || "https://app.aknexus.in/api/send",
        {
          method: "POST",
          headers: { "Content-Type": "application/json", Accept: "application/json" },
          body: JSON.stringify({ number: m.to, type: "text", message: messageText(m), instance_id: this.env.instanceId, access_token: this.env.apiKey }),
        },
        this.env.timeoutMs,
      );
      const b = r.body && typeof r.body === "object" ? r.body : {};
      const rejected = b.status === false || b.success === false || /^(error|failed|fail)$/i.test(String(b.status ?? ""));
      if (r.status >= 200 && r.status < 300 && typeof r.body === "object" && !rejected) {
        const id = b.message?.key?.id ?? b.data?.key?.id ?? b.data?.id ?? b.id;
        return { ok: true, providerMsgId: typeof id === "string" ? id : undefined };
      }
      const said = typeof b.message === "string" ? b.message : typeof r.body === "string" ? r.body : "request failed";
      return refused(r.status, `AK Nexus ${r.status}: ${said}`.replaceAll(this.env.apiKey, "[token]"));
    } catch (error) {
      return failure(error);
    }
  }
}

/** Picks the provider from WHATSAPP_PROVIDER (log | meta | interakt | gupshup | aknexus). Credentials come from env only. */
export function createProvider(env: WhatsAppEnv): WhatsAppProvider {
  switch (env.provider) {
    case "meta":
      return new MetaCloudProvider(env);
    case "interakt":
      return new InteraktProvider(env);
    case "gupshup":
      return new GupshupProvider(env);
    case "aknexus":
      return new AknexusProvider(env);
    default:
      return new LogProvider();
  }
}
