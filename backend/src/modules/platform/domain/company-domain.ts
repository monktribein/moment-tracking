/**
 * A company's own domain (e.g. "indopride.com"): the dashboard opened there is entirely the
 * company's. Stored lower case, without scheme, port, path or a leading "www.".
 */
export const DOMAIN_INVALID_MESSAGE = "Enter a domain like indopride.com (no https:// and no path)";

const HOSTNAME = /^(?=.{4,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/;

/** "https://www.Indopride.com/login" -> "indopride.com". Returns "" for an empty value. */
export function normalizeDomain(value: string): string {
  return value
    .trim()
    .toLowerCase()
    .replace(/^[a-z]+:\/\//, "")
    .replace(/[/?#].*$/, "")
    .replace(/:\d+$/, "")
    .replace(/\.$/, "")
    .replace(/^www\./, "");
}

/** Why a (normalized) domain cannot be used, or null when it is fine (uniqueness is checked separately). */
export function domainProblem(domain: string): string | null {
  if (!HOSTNAME.test(domain)) return DOMAIN_INVALID_MESSAGE;
  // Hosting addresses everyone shares: not a company's own domain.
  if (/(^|\.)(vercel\.app|netlify\.app|onrender\.com|herokuapp\.com|localhost)$/.test(domain))
    return "Use a domain the company owns, not a shared hosting address";
  return null;
}

/** The domain a browser Origin or a Host header is for, as stored ("" when it cannot be read). */
export function domainOfOrigin(origin: string): string {
  try {
    return normalizeDomain(new URL(origin.includes("://") ? origin : `https://${origin}`).hostname);
  } catch {
    return "";
  }
}
