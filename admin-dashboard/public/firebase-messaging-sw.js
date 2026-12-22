importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-app-compat.js");
importScripts("https://www.gstatic.com/firebasejs/10.14.1/firebase-messaging-compat.js");

const params = new URL(self.location.href).searchParams;
const apiKey = params.get("apiKey");
const projectId = params.get("projectId");
const messagingSenderId = params.get("messagingSenderId");
const appId = params.get("appId");

if (apiKey && projectId && messagingSenderId && appId) {
  firebase.initializeApp({
    apiKey,
    authDomain: params.get("authDomain") || undefined,
    projectId,
    storageBucket: params.get("storageBucket") || undefined,
    messagingSenderId,
    appId,
  });

  const messaging = firebase.messaging();
  messaging.onBackgroundMessage((payload) => {
    const title = payload.notification?.title || payload.data?.title || "Eco Sor Notification";
    const body = payload.notification?.body || payload.data?.body || "";
    self.registration.showNotification(title, { body, data: payload.data || {} });
  });
}
