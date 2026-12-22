import { apiRequest, requestPage, type Query } from "../../admin-dashboard/src/api";
import type { Row } from "../../admin-dashboard/src/eco/api";

/** The pharma edition's /api/v1/pharma endpoints (see the backend's pharma.controller.ts). */
const P = "/v1/pharma";
const get = <T = Row>(path: string, query?: Query) => apiRequest<T>(`${P}${path}`, { query });
const list = <T = Row>(path: string, query?: Query) => requestPage<T>(`${P}${path}`, { query });
const post = <T = Row>(path: string, body: unknown = {}) => apiRequest<T>(`${P}${path}`, { method: "POST", body });
const put = <T = Row>(path: string, body: unknown) => apiRequest<T>(`${P}${path}`, { method: "PUT", body });

export type MasterKind = "doctors" | "chemists" | "stockists" | "products";
export type PartyType = "doctor" | "chemist" | "stockist";

export const pharma = {
  dashboard: (date?: string) => get("/dashboard", { date }),
  team: () => get<Row[]>("/team"),
  jointPartners: () => get<Row[]>("/joint-partners"),

  masters: (kind: MasterKind, q: Query) => list(`/${kind}`, q),
  master: (kind: MasterKind, id: string) => get(`/${kind}/${id}`),
  createMaster: (kind: MasterKind, body: Row) => post(`/${kind}`, body),
  updateMaster: (kind: MasterKind, id: string, body: Row) => put(`/${kind}/${id}`, body),

  visits: (q: Query) => list("/visits", q),
  visit: (id: string) => get(`/visits/${id}`),
  recordVisit: (body: Row) => post("/visits", body),

  dcrDay: (q: Query) => get("/dcr/day", q),
  dcrs: (q: Query) => list("/dcr", q),
  submitDcr: (body: Row) => post("/dcr", body),
  approveDcr: (id: string, note?: string) => post(`/dcr/${id}/approve`, note ? { note } : {}),
  rejectDcr: (id: string, note: string) => post(`/dcr/${id}/reject`, { note }),

  tourPlans: (q: Query) => list("/tour-plans", q),
  tourPlan: (id: string) => get(`/tour-plans/${id}`),
  myTourPlan: (month?: string) => get("/tour-plans/mine", { month }),
  saveTourPlan: (month: string, days: Row[]) => put("/tour-plans/mine", { month, days }),
  submitTourPlan: (id: string) => post(`/tour-plans/${id}/submit`),
  approveTourPlan: (id: string, note?: string) => post(`/tour-plans/${id}/approve`, note ? { note } : {}),
  rejectTourPlan: (id: string, note: string) => post(`/tour-plans/${id}/reject`, { note }),
};

export const WORK_TYPES = ["field", "meeting", "training", "admin", "transit", "leave", "holiday", "other"] as const;
export const DOSAGE_FORMS = ["tablet", "capsule", "syrup", "suspension", "injection", "ointment", "cream", "gel", "drops", "powder", "sachet", "inhaler", "spray", "other"] as const;
export const STOCKIST_KINDS = [
  { value: "stockist", label: "Stockist" },
  { value: "super_stockist", label: "Super stockist" },
  { value: "distributor", label: "Distributor" },
  { value: "cnf", label: "C&F agent" },
] as const;

/** The browser's GPS fix, or a clear error (location must be allowed; HTTPS is required outside localhost). */
export function currentFix(): Promise<{ lat: number; lng: number; accuracy: number; timestamp: string }> {
  return new Promise((resolve, reject) => {
    if (!("geolocation" in navigator)) return reject(new Error("This browser cannot read your location."));
    navigator.geolocation.getCurrentPosition(
      (p) => resolve({ lat: p.coords.latitude, lng: p.coords.longitude, accuracy: Math.round(p.coords.accuracy), timestamp: new Date(p.timestamp).toISOString() }),
      (e) => reject(new Error(e.code === e.PERMISSION_DENIED ? "Location access is blocked. Allow it for this site and try again." : "Could not get your location. Move to an open area and try again.")),
      { enableHighAccuracy: true, timeout: 20_000, maximumAge: 30_000 },
    );
  });
}

/** A random id for an idempotent retry of the same visit. */
export const clientRef = (): string => `web-${Date.now().toString(36)}-${Math.random().toString(36).slice(2, 10)}`;
