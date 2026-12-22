import { initializeApp, getApps } from "firebase/app";
import { getMessaging, getToken, isSupported, onMessage } from "firebase/messaging";
import { eco } from "./api";

const env = import.meta.env;

const config = {
  apiKey: env.VITE_FIREBASE_API_KEY as string | undefined,
  authDomain: env.VITE_FIREBASE_AUTH_DOMAIN as string | undefined,
  projectId: env.VITE_FIREBASE_PROJECT_ID as string | undefined,
  storageBucket: env.VITE_FIREBASE_STORAGE_BUCKET as string | undefined,
  messagingSenderId: env.VITE_FIREBASE_MESSAGING_SENDER_ID as string | undefined,
  appId: env.VITE_FIREBASE_APP_ID as string | undefined,
};
const vapidKey = env.VITE_FIREBASE_VAPID_KEY as string | undefined;

let registeredToken: string | null = null;
let unsubscribeForeground: (() => void) | null = null;

/** Registers browser FCM web push for signed-in Eco Sor users when VITE_FIREBASE_* env vars are configured. */
export async function initWebPush(onForeground?: (title: string, body: string) => void): Promise<void> {
  if (!config.apiKey || !config.projectId || !config.messagingSenderId || !config.appId || !vapidKey) return;
  if (typeof window === "undefined" || !("Notification" in window) || !("serviceWorker" in navigator)) return;
  if (Notification.permission === "denied") return;
  if (!(await isSupported().catch(() => false))) return;

  const perm = Notification.permission === "granted" ? "granted" : await Notification.requestPermission();
  if (perm !== "granted") return;

  const swParams = new URLSearchParams({
    apiKey: config.apiKey,
    projectId: config.projectId,
    messagingSenderId: config.messagingSenderId,
    appId: config.appId,
    ...(config.authDomain ? { authDomain: config.authDomain } : {}),
    ...(config.storageBucket ? { storageBucket: config.storageBucket } : {}),
  });

  const registration = await navigator.serviceWorker.register(`/firebase-messaging-sw.js?${swParams.toString()}`);
  const app = getApps().length ? getApps()[0] : initializeApp(config);
  const messaging = getMessaging(app);

  const token = await getToken(messaging, { vapidKey, serviceWorkerRegistration: registration }).catch(() => null);
  if (!token) return;

  if (token !== registeredToken) {
    await eco.registerPushDevice(token).catch(() => undefined);
    registeredToken = token;
  }

  if (!unsubscribeForeground && onForeground) {
    unsubscribeForeground = onMessage(messaging, (payload: { notification?: { title?: string; body?: string }; data?: Record<string, string> }) => {
      const title = payload.notification?.title || payload.data?.title || "Notification";
      const body = payload.notification?.body || payload.data?.body || "";
      onForeground(title, body);
    });
  }
}
