/**
 * A company's web name (slug): its sign-in page is the dashboard address + /<slug>.
 * Lower-case letters, digits and single hyphens, 2-60 characters.
 */
export const SLUG_PATTERN = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;
export const SLUG_MIN = 2;
export const SLUG_MAX = 60;
export const SLUG_INVALID_MESSAGE = "The web name may use lower-case letters, digits and hyphens (2 to 60 characters)";

/**
 * Words the dashboard uses for its own pages (/leads, /hr, ...): a company cannot take one,
 * or its link would open that page instead of its sign-in page.
 */
export const RESERVED_SLUGS = new Set([
  "account", "admin", "agents", "api", "attendance", "audit-logs", "c", "complaints", "distributors", "eco", "employees",
  "field-reports", "forgot-password", "help", "hr", "leads", "login", "logout", "my-account", "orders", "payments", "pharma",
  "platform", "portal", "products", "rate", "regions", "reports", "reset-password", "sales", "service", "settings", "signin", "signup",
  "staff", "support", "tracking", "www",
]);

/** "Indopride Pharma Pvt. Ltd." -> "indopride-pharma-pvt-ltd" (or "company" when nothing is left). */
export function slugFromName(name: string): string {
  const base = name
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, SLUG_MAX)
    .replace(/-+$/g, "");
  if (base.length < SLUG_MIN) return "company";
  return RESERVED_SLUGS.has(base) ? `${base}-company` : base;
}

/** Why a slug cannot be used, or null when it is fine (uniqueness is checked separately). */
export function slugProblem(slug: string): string | null {
  if (slug.length < SLUG_MIN || slug.length > SLUG_MAX || !SLUG_PATTERN.test(slug)) return SLUG_INVALID_MESSAGE;
  if (RESERVED_SLUGS.has(slug)) return `"${slug}" is used by the dashboard itself. Choose another web name.`;
  return null;
}
