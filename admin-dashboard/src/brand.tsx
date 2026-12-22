import { useEffect, useState } from "react";
import { useLocation, useSearchParams } from "react-router-dom";
import { apiRequest } from "./api";

/**
 * White label: a company's people see their company's name and logo, never the platform's.
 *
 * Before sign-in the page cannot know the company, so each company gets its own sign-in link
 * made from its name: /<web name>, e.g. /indopride-pharma (shown in the platform owner's
 * Companies page, where the logo is set). The brand is also
 * remembered in this browser at every sign-in, so the sign-in page after a logout, the password
 * reset pages and the tab title stay the company's. The platform owner's sign-in clears it.
 *
 * A company can also have its own domain (e.g. indopride.com) pointed at this dashboard: opened
 * there, the whole site is the company's and only its own accounts may sign in.
 */
export interface Brand {
  id: string;
  name: string;
  /** A data: URL, or "" for none. */
  logo: string;
  /** The web name in the company's sign-in link. */
  slug?: string;
  /** The company's own domain, or "" for none. */
  domain?: string;
}

const KEY = "company-brand";

export function storedBrand(): Brand | null {
  try {
    const b = JSON.parse(localStorage.getItem(KEY) ?? "null") as Brand | null;
    return b && typeof b.name === "string" ? b : null;
  } catch {
    return null;
  }
}

export function rememberBrand(company: { id: string; name: string; logo?: string | null } | null | undefined) {
  if (!company) localStorage.removeItem(KEY);
  else {
    // Keep the web name when the signed-in profile does not carry one (it only has id, name, logo).
    const slug = (company as Brand).slug ?? (storedBrand()?.id === company.id ? storedBrand()?.slug : undefined);
    localStorage.setItem(KEY, JSON.stringify({ id: company.id, name: company.name, logo: company.logo ?? "", slug }));
  }
}

// ── Web names (keep in step with the backend's platform/domain/company-slug.ts) ──

/** Words the dashboard uses for its own pages: never a company's web name. */
export const RESERVED_SLUGS = new Set([
  "account", "admin", "agents", "api", "attendance", "audit-logs", "c", "complaints", "distributors", "eco", "employees",
  "field-reports", "forgot-password", "help", "hr", "leads", "login", "logout", "my-account", "orders", "payments", "pharma",
  "platform", "portal", "products", "rate", "regions", "reports", "reset-password", "sales", "service", "settings", "signin", "signup",
  "staff", "support", "tracking", "www",
]);

/** "Indopride Pharma Pvt. Ltd." -> "indopride-pharma-pvt-ltd". */
export function slugFromName(name: string): string {
  const base = name
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .toLowerCase()
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 60)
    .replace(/-+$/g, "");
  if (base.length < 2) return name.trim() ? "company" : "";
  return RESERVED_SLUGS.has(base) ? `${base}-company` : base;
}

/** Why a typed web name cannot be used, or "" (the server also checks it is free). */
export function slugProblem(slug: string): string {
  if (slug.length < 2 || slug.length > 60 || !/^[a-z0-9]+(?:-[a-z0-9]+)*$/.test(slug)) return "Lower-case letters, digits and hyphens, 2 to 60 characters.";
  if (RESERVED_SLUGS.has(slug)) return "This word is used by the dashboard itself. Choose another.";
  return "";
}

/** The link a company's staff sign in with: its own domain when it has one, else the dashboard address + /<web name>. */
export function companySignInLink(slug: string, domain?: string): string {
  return domain ? `https://${domain}` : `${window.location.origin}/${slug}`;
}

// ── A company's own domain ──

/**
 * Addresses of the platform itself (not a company's domain): localhost, *.vercel.app, and any
 * listed in VITE_PLATFORM_HOSTS (comma separated) once the platform has a domain of its own.
 */
const PLATFORM_HOSTS = String(import.meta.env.VITE_PLATFORM_HOSTS ?? "")
  .split(",")
  .map((h) => h.trim().toLowerCase())
  .filter(Boolean);

function isPlatformHost(host: string): boolean {
  const h = host.toLowerCase();
  return h === "localhost" || /^[0-9.]+$/.test(h) || h.endsWith(".vercel.app") || PLATFORM_HOSTS.includes(h);
}

/** The company domain this dashboard is opened on, or null on the platform's own address. */
export const COMPANY_DOMAIN: string | null = isPlatformHost(window.location.hostname) ? null : window.location.hostname.toLowerCase().replace(/^www\./, "");

let domainBrandPromise: Promise<Brand | null> | null = null;
/** The company that owns this domain (asked once per page load); null on the platform's address. */
export function domainBrand(): Promise<Brand | null> {
  if (!COMPANY_DOMAIN) return Promise.resolve(null);
  domainBrandPromise ??= apiRequest<Brand>(`/v1/auth/brand/${encodeURIComponent(COMPANY_DOMAIN)}`, { auth: false }).catch(() => null);
  return domainBrandPromise;
}

/** Normalize what the owner typed: "https://www.Indopride.com/login" -> "indopride.com". */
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

/** Why a domain cannot be used, or "" (the server checks it again, and that no other company has it). */
export function domainProblem(domain: string): string {
  if (!/^(?=.{4,253}$)(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$/.test(domain)) return "Enter a domain like indopride.com.";
  if (/(^|\.)(vercel\.app|netlify\.app|onrender\.com|herokuapp\.com|localhost)$/.test(domain)) return "Use a domain the company owns.";
  return "";
}

/** The company web name in the current address (/<web name>), or null for a dashboard page. */
function slugInPath(pathname: string): string | null {
  const m = /^\/([a-z0-9-]{2,60})\/?$/i.exec(pathname);
  const slug = m?.[1].toLowerCase();
  return slug && !RESERVED_SLUGS.has(slug) ? slug : null;
}

const PLATFORM_TITLE = document.title;
const PLATFORM_ICON = document.querySelector<HTMLLinkElement>("link[rel='icon']")?.href ?? "";

/** The tab title and icon: the company's when there is one, the platform's otherwise. */
export function applyDocumentBrand(brand: Brand | null) {
  document.title = brand ? brand.name : PLATFORM_TITLE;
  const icon = document.querySelector<HTMLLinkElement>("link[rel='icon']");
  if (icon) {
    icon.removeAttribute("type");
    icon.href = brand?.logo || (brand ? "data:," : PLATFORM_ICON);
  }
}

/**
 * The brand for the signed-out pages: from the company link /<web name> (or ?c=<id>), checked
 * with the server and then remembered; else the one remembered in this browser; else none (the
 * platform's own page).
 */
export function useSignInBrand(): { brand: Brand | null; loading: boolean } {
  const [params] = useSearchParams();
  const { pathname } = useLocation();
  // On a company's own domain the domain decides; elsewhere the link's /<web name> (or ?c=<id>).
  const fromLink = COMPANY_DOMAIN ?? slugInPath(pathname) ?? params.get("c") ?? new URLSearchParams(window.location.search).get("c");
  const matches = (b: Brand | null) => Boolean(b && fromLink && (b.slug === fromLink || b.id === fromLink || (b.domain && b.domain === fromLink)));
  const [brand, setBrand] = useState<Brand | null>(() => {
    const stored = storedBrand();
    return !fromLink || matches(stored) ? stored : null;
  });
  const [loading, setLoading] = useState(Boolean(fromLink) && !matches(brand));

  useEffect(() => {
    if (!fromLink) return;
    let live = true;
    (COMPANY_DOMAIN ? domainBrand() : apiRequest<Brand>(`/v1/auth/brand/${encodeURIComponent(fromLink)}`, { auth: false }))
      .then((b) => {
        if (!live) return;
        if (!b) throw new Error("unknown");
        rememberBrand(b);
        setBrand(b);
      })
      // Not a company link after all: keep the brand remembered in this browser.
      .catch(() => live && setBrand(storedBrand()))
      .finally(() => live && setLoading(false));
    return () => {
      live = false;
    };
  }, [fromLink]);

  useEffect(() => applyDocumentBrand(brand), [brand]);
  return { brand, loading };
}

/** The platform's own wordmark (only where no company is known). */
export function PlatformMark({ style }: { style?: React.CSSProperties }) {
  return (
    <span className="eco-wordmark" aria-label="Eco Sor" style={style}>
      <span className="eco-bolt" aria-hidden="true">⚡</span>ECO <span className="eco-accent">SOR</span>
    </span>
  );
}

/** The company's logo and name, or just its name when it has no logo. */
export function CompanyMark({ brand, light }: { brand: { name: string; logo?: string | null }; light?: boolean }) {
  return (
    <span className="company-brand" title={brand.name}>
      {brand.logo && <img className="company-logo" src={brand.logo} alt={`${brand.name} logo`} />}
      <span className="company-brand-name" style={light ? { color: "#fff" } : undefined}>{brand.name}</span>
    </span>
  );
}

/** Company mark when a company is known, platform wordmark otherwise. */
export function BrandMark({ brand, light }: { brand: { name: string; logo?: string | null } | null | undefined; light?: boolean }) {
  return brand ? <CompanyMark brand={brand} light={light} /> : <PlatformMark style={light ? { color: "#fff", fontSize: 20 } : undefined} />;
}
