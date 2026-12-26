import { hash as argonHash, verify as argonVerify } from "@node-rs/argon2";
import { compare as bcryptCompare } from "bcryptjs";

/** Algorithm.Argon2id of @node-rs/argon2 (a const enum, which isolated modules cannot import). */
const ARGON2ID = 2;

export interface Argon2Settings {
  /** Memory per hash, in KiB. */
  memoryCost: number;
  timeCost: number;
  parallelism: number;
}

const atLeast = (value: string | undefined, fallback: number, min: number): number => {
  const n = Number(value);
  return Number.isInteger(n) && n >= min ? n : fallback;
};

/** ARGON2_* settings. The defaults are OWASP's minimum for Argon2id: 19 MiB, 2 passes, 1 lane. */
export const argon2Settings = (env: NodeJS.ProcessEnv = process.env): Argon2Settings => ({
  memoryCost: atLeast(env.ARGON2_MEMORY_KIB, 19_456, 8_192),
  timeCost: atLeast(env.ARGON2_TIME_COST, 2, 1),
  parallelism: atLeast(env.ARGON2_PARALLELISM, 1, 1),
});

/** Hashes a password with Argon2id. The salt and the settings are part of the returned text. */
export const hashPassword = (password: string): Promise<string> => argonHash(password, { algorithm: ARGON2ID, ...argon2Settings() });

const isBcrypt = (stored: string): boolean => /^\$2[aby]\$\d{2}\$/.test(stored);

/** Checks a password against an Argon2id hash, or a bcrypt hash from before Argon2id. Anything else never matches. */
export async function verifyPassword(password: string, stored: string | null | undefined): Promise<boolean> {
  if (!stored) return false;
  try {
    if (stored.startsWith("$argon2")) return await argonVerify(stored, password);
    if (isBcrypt(stored)) return await bcryptCompare(password, stored);
  } catch {
    // A damaged hash is a wrong password, not a server error.
  }
  return false;
}

/** True for a bcrypt hash, and for an Argon2id hash made with weaker settings than today's. */
export function needsRehash(stored: string | null | undefined): boolean {
  if (!stored) return false;
  const match = /^\$argon2id\$v=\d+\$m=(\d+),t=(\d+),p=(\d+)\$/.exec(stored);
  if (!match) return isBcrypt(stored) || stored.startsWith("$argon2");
  const now = argon2Settings();
  return Number(match[1]) < now.memoryCost || Number(match[2]) < now.timeCost;
}

let decoy: Promise<string> | undefined;

/** The same work as a real check, for an account that does not exist, so the response time does not give it away. */
export async function verifyNobody(password: string): Promise<false> {
  decoy ??= hashPassword("no account has this password");
  await verifyPassword(password, await decoy);
  return false;
}

/**
 * After a correct password: stores a fresh Argon2id hash when the saved one is older or weaker.
 * `save` gets the new hash and the one it replaces, so it can skip the write if the password was
 * changed meanwhile. A failure here never stops the sign-in.
 *
 * PASSWORD_UPGRADE_ON_LOGIN=false leaves old hashes as they are. Releases from before Argon2id cannot
 * read the new ones, so this keeps a rollback to such a release possible until the new one has proven itself.
 */
export async function upgradePasswordHash(password: string, stored: string, save: (next: string, previous: string) => Promise<unknown>): Promise<void> {
  if (process.env.PASSWORD_UPGRADE_ON_LOGIN === "false" || !needsRehash(stored)) return;
  try {
    await save(await hashPassword(password), stored);
  } catch (error) {
    console.warn(`Password hash not upgraded: ${(error as Error).message}`);
  }
}
