/** WhatsApp events (SRS section 14). The template name sent to the provider defaults to the event key. */
export const WHATSAPP_EVENTS = [
  "distributor_account_activated",
  "request_submitted",
  "request_received",
  "payment_verified",
  "payment_rejected",
  "correction_required",
  "request_approved",
  "request_rejected",
  "request_processed",
  "complaint_registered",
  "complaint_status_changed",
  "complaint_closed",
  // Variables: customer name, complaint number, rating link.
  "complaint_rating_request",
  // Variables: shop owner's name, field agent's name, review link.
  "lead_review_request",
  // One-time codes for a field agent's visit: the customer tells it to the agent / types it in the customer app.
  "lead_visit_otp",
  "lead_review_otp",
  "engineer_assigned",
  "service_otp",
  "registration_otp",
  "password_reset_otp",
] as const;
export type WhatsAppEvent = (typeof WHATSAPP_EVENTS)[number];

/** Events for staff in the apps only (in-app notification and push, never WhatsApp). */
export const IN_APP_EVENTS = [
  "job_assigned",
  // The customer rated the service and has the closing OTP: the engineer, distributor or dealer enters it.
  "complaint_rated",
  "visit_assigned",
  "lead_assigned",
  "leave_message",
  // Pharma edition: a manager reviewed a DCR or tour plan.
  "pharma_dcr_approved",
  "pharma_dcr_rejected",
  "pharma_tour_plan_approved",
  "admin_alert",
  "lead_created",
  "warranty_started",
  "warranty_bill_submitted",
  "warranty_reviewed",
  "warranty_expiring",
  "warranty_expired",
  "pharma_tour_plan_rejected",
  // Movement Tracking and HR: staff hear about leads, leave decisions, announcements and reminders.
  "lead_assigned",
  "lead_reassigned",
  "lead_completed",
  // The company decided about the field agent's lead.
  "lead_approved",
  "lead_rejected",
  "lead_reopened",
  // The customer reviewed the field agent's visit.
  "lead_reviewed",
  "leave_approved",
  "leave_rejected",
  // A leave or expense waits for the manager and HR; the employee hears what was decided, and about the salary slip.
  "leave_requested",
  "expense_requested",
  "expense_approved",
  "expense_rejected",
  "payslip_ready",
  // Sales staff: follow-ups whose date is today.
  "followup_due",
  // Support managers: the customer was not satisfied.
  "complaint_reopened",
  // The customer cancelled it: its engineer, the distributor or dealer, and the support managers.
  "complaint_cancelled",
  "admin_announcement",
  "attendance_reminder",
  // Logistics: a shipment to handle (new or transferred), and the distributor hears it was dispatched or delivered.
  "shipment_assigned",
  "order_dispatched",
  "order_delivered",
  // The distributor: the delivery failed or its shipment was cancelled, and the invoice of the order was made.
  "shipment_rejected",
  "shipment_cancelled",
  "invoice_ready",
] as const;
export type InAppEvent = (typeof IN_APP_EVENTS)[number];

export interface OutboundMessage {
  /** Digits with country code, no plus sign (e.g. 919876543210). */
  to: string;
  template: string;
  language: string;
  /** Ordered template variables ({{1}}, {{2}} ...). */
  params: string[];
  /** The secret code in an OTP/authentication template (never stored in whatsapp_logs). */
  otp?: string;
}

export interface SendResult {
  ok: boolean;
  providerMsgId?: string;
  error?: string;
  /** The service itself did not work (no answer, 5xx, too many requests), as opposed to refusing this message. */
  unavailable?: boolean;
}

/** A WhatsApp Business provider adapter. */
export interface WhatsAppProvider {
  readonly name: string;
  send(message: OutboundMessage): Promise<SendResult>;
}
