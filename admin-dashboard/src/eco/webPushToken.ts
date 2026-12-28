import { eco } from "./api";

// Apart from webPush.ts, so signing out does not load the large Firebase library.
let registeredToken: string | null = null;

export function rememberWebPush(token: string): void {
  registeredToken = token;
}

/** Call before signing out, while the session is still there: this browser stops getting pushes. */
export function forgetWebPush(): Promise<unknown> | undefined {
  const token = registeredToken;
  registeredToken = null;
  return token ? eco.removePushDevice(token) : undefined;
}
