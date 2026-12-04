/** Events that create an in-app notification and a push. WhatsApp events reuse the same path. */
export const PUSH_EVENTS = ["lead_assigned", "task_assigned", "attendance_reminder", "leave_approved", "leave_rejected", "admin_announcement"] as const;
export type PushEvent = (typeof PUSH_EVENTS)[number];

export const DEVICE_PLATFORMS = ["android", "ios", "web"] as const;
export type DevicePlatform = (typeof DEVICE_PLATFORMS)[number];

/** Android notification channel created by the mobile app (NotificationService). */
export const ANDROID_CHANNEL_ID = "high_importance_channel";

export interface PushMessage {
  title: string;
  body?: string;
  /** FCM data values must be strings; others are stringified, null/undefined dropped. */
  data?: Record<string, unknown>;
}

export interface UserPush {
  userId: string;
  message: PushMessage;
}

export type PushOutcome = "sent" | "failed" | "no_device" | "disabled";

export interface UserPushResult {
  status: PushOutcome;
  sent: number;
  error?: string;
}

/** FCM error codes meaning the token is permanently dead and must be deleted. */
export const INVALID_TOKEN_CODES: ReadonlySet<string> = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
  "messaging/mismatched-credential",
]);
