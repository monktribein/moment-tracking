import { clientIpHeader } from "../common/throttling/client-address";

/** Settings that work, but not for the way the server is being run. Written to the log at every start. */
export function productionWarnings(env: NodeJS.ProcessEnv = process.env): string[] {
  const set = (name: string) => Boolean(env[name]?.trim());
  const warnings: string[] = [];
  if ((env.STORAGE_DRIVER ?? "local").toLowerCase() === "local")
    warnings.push("STORAGE_DRIVER=local keeps private photos (payment proofs, receipts) on this server's disk: a second server cannot see them, and hosts such as Render delete them at every deploy. Use STORAGE_DRIVER=s3.");
  if (!set("REDIS_URL")) warnings.push("REDIS_URL is not set: rate limits and the cache are kept per server. That is fine for one server; set it before running several.");
  if (env.TRUST_PROXY !== "true" && !clientIpHeader(env)) warnings.push("TRUST_PROXY is not true: behind a load balancer every caller has the balancer's address, so they share one rate limit.");
  return warnings;
}
