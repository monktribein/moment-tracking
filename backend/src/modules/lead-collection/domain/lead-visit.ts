import type { LeadVisit } from "./lead-collection.types";

type Fix = { lat: number; lng: number; accuracy?: number | null };

/** Straight-line distance in metres between two positions (haversine). */
export function distanceMetres(a: { lat: number; lng: number }, b: { lat: number; lng: number }): number {
  const rad = (d: number) => (d * Math.PI) / 180;
  const h =
    Math.sin(rad(b.lat - a.lat) / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(rad(b.lng - a.lng) / 2) ** 2;
  return 6371000 * 2 * Math.atan2(Math.sqrt(h), Math.sqrt(1 - h));
}

/** A visit is open while the agent has checked in and not yet out. */
export function visitIsOpen(visit: LeadVisit | null | undefined): boolean {
  return Boolean(visit?.checkedInAt) && !visit?.checkedOutAt;
}

/** A visit nobody checked out of stops counting after this long, so a forgotten check-out never blocks the next visit. */
export const VISIT_MAX_HOURS = 12;

/** Whether this agent is at the shop now: their own check-in, not out yet, and not one they forgot about hours ago. */
export function visitIsRunning(visit: LeadVisit | null | undefined, agentId: string, now: Date = new Date()): boolean {
  return visitIsOpen(visit) && visit!.agentId === agentId && now.getTime() - new Date(visit!.checkedInAt).getTime() < VISIT_MAX_HOURS * 3_600_000;
}

/** The visit that starts when the agent checks in. [shop] is the lead's saved position, if it has one. */
export function startVisit(agent: { id: string; name: string }, fix: Fix, shop: { lat?: number | null; lng?: number | null } | undefined, now: Date): LeadVisit {
  const hasShop = typeof shop?.lat === "number" && typeof shop?.lng === "number";
  return {
    checkedInAt: now.toISOString(),
    checkedOutAt: null,
    agentId: agent.id,
    agentName: agent.name,
    checkInLocation: { lat: fix.lat, lng: fix.lng, accuracy: fix.accuracy ?? null },
    checkOutLocation: null,
    distanceFromShopM: hasShop ? Math.round(distanceMetres(fix, { lat: shop!.lat as number, lng: shop!.lng as number })) : null,
    otpVerifiedAt: null,
  };
}

/** How long a finished visit took; null while it is open, or when there was none. */
export function visitMinutes(visit: LeadVisit | null | undefined): number | null {
  if (!visit?.checkedInAt || !visit.checkedOutAt) return null;
  return Math.max(0, Math.round((new Date(visit.checkedOutAt).getTime() - new Date(visit.checkedInAt).getTime()) / 60_000));
}

/** The same visit, ended. */
export function endVisit(visit: LeadVisit, fix: Fix, now: Date): LeadVisit {
  return { ...visit, checkedOutAt: now.toISOString(), checkOutLocation: { lat: fix.lat, lng: fix.lng, accuracy: fix.accuracy ?? null } };
}
