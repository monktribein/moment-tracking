import type { Db } from "../../../database/sql/sql.service";
import { domainOfOrigin } from "../domain/company-domain";

/**
 * Browser origins on companies' own domains (https://indopride.com, https://www.indopride.com):
 * the API allows them without listing each in CORS_ORIGINS. The list is read from the database
 * at most once a minute, so a domain the platform owner just saved works within a minute.
 */
export function companyDomainOrigins(db: Db, ttlMs = 60_000) {
  let domains = new Set<string>();
  let loadedAt = 0;
  let loading: Promise<void> | null = null;

  const load = async () => {
    const rows = await db.all<{ d: string }>(`SELECT custom_domain AS d FROM leads.companies WHERE custom_domain IS NOT NULL AND custom_domain <> ''`);
    domains = new Set(rows.map((r) => r.d));
    loadedAt = Date.now();
  };

  return async function allowed(origin: string): Promise<boolean> {
    // Only https: a company domain is always served over TLS.
    if (!/^https:\/\//i.test(origin.trim())) return false;
    const domain = domainOfOrigin(origin);
    if (!domain) return false;
    if (Date.now() - loadedAt > ttlMs) {
      loading ??= load().finally(() => (loading = null));
      await loading.catch(() => undefined);
    }
    return domains.has(domain);
  };
}
