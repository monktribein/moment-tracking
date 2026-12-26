import { Logger } from "@nestjs/common";
import type { NextFunction, Request, Response } from "express";
import { BlockList, isIP } from "node:net";

/** Addresses inside a data centre or an office network: never a caller from the internet. */
const internal = new BlockList();
for (const [address, bits] of [["10.0.0.0", 8], ["172.16.0.0", 12], ["192.168.0.0", 16], ["100.64.0.0", 10], ["169.254.0.0", 16], ["127.0.0.0", 8]] as const) internal.addSubnet(address, bits);
for (const [address, bits] of [["fc00::", 7], ["fe80::", 10], ["::1", 128]] as const) internal.addSubnet(address, bits, "ipv6");

const isInternal = (address: string): boolean => {
  const version = isIP(address);
  return version > 0 && internal.check(address, version === 6 ? "ipv6" : "ipv4");
};

interface Addressed {
  ip?: string;
  socket?: { remoteAddress?: string };
  headers?: Record<string, unknown>;
}

const addressOf = (request: Addressed): string => (request.ip || request.socket?.remoteAddress || "unknown").replace(/^::ffff:(?=\d+\.)/i, "");

/** False when all we see is a proxy's own address: then many callers look like one, and a limit for that address would hit all of them. */
export const callerIsKnown = (request: Addressed): boolean => !(request.headers?.["x-forwarded-for"] && isInternal(addressOf(request)));

/**
 * What the rate limits count an address as. One IPv6 connection owns a whole /64 network, so it counts
 * as that network; else a new address for every try would get around the limit.
 */
export function addressKey(request: Addressed): string {
  const address = addressOf(request).split("%")[0];
  if (isIP(address) !== 6) return address;
  const [front, back] = address.toLowerCase().split("::");
  const groups = front ? front.split(":") : [];
  const rest = back ? back.split(":") : [];
  if (back !== undefined) groups.push(...Array<string>(Math.max(0, 8 - groups.length - rest.length)).fill("0"), ...rest);
  return `${groups.slice(0, 4).map((g) => g.replace(/^0+(?=.)/, "")).join(":")}::/64`;
}

/**
 * The header in which the host's own entrance writes the caller's address, over anything the caller sent
 * there. On Render, which sets RENDER=true, that is CF-Connecting-IP; its X-Forwarded-For keeps what the
 * caller sent and ends with Render's own proxies. CLIENT_IP_HEADER names the header of another host. Only
 * name one that the host always overwrites: else a caller can choose their own address.
 */
export const clientIpHeader = (env: NodeJS.ProcessEnv = process.env): string => (env.CLIENT_IP_HEADER ?? (env.RENDER === "true" ? "cf-connecting-ip" : "")).trim().toLowerCase();

/** Gives request.ip the caller's real address, for the rate limits, the audit log and the request log. */
export function clientAddressMiddleware(header = clientIpHeader()) {
  let warned = false;
  return (request: Request, _response: Response, next: NextFunction): void => {
    const given = header ? request.headers[header] : undefined;
    const address = typeof given === "string" ? given.trim() : "";
    if (isIP(address)) Object.defineProperty(request, "ip", { value: address, configurable: true, enumerable: true });
    else if (!warned && !callerIsKnown(request)) {
      warned = true;
      new Logger("ClientAddress").warn(`Callers cannot be told apart: requests come from ${addressOf(request)}, a proxy. Set TRUST_PROXY=true or CLIENT_IP_HEADER (see .env.example); until then sign-ins are limited per account only.`);
    }
    next();
  };
}
