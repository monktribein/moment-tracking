/**
 * Pharma edition rules that need no database: who sees whom, how a Daily Call Report counts
 * the day's calls, how far back a DCR may be filed, and planned-against-actual for a tour plan.
 */
import { PHARMA_SEE_ALL_ROLES } from "../../../backend/src/modules/rbac/domain/rbac.constants";

export const PARTY_TYPES = ["doctor", "chemist", "stockist"] as const;
export type PartyType = (typeof PARTY_TYPES)[number];

export const WORK_TYPES = ["field", "meeting", "training", "admin", "transit", "leave", "holiday", "other"] as const;
export type WorkType = (typeof WORK_TYPES)[number];

export const STOCKIST_KINDS = ["stockist", "super_stockist", "distributor", "cnf"] as const;

export const DOSAGE_FORMS = ["tablet", "capsule", "syrup", "suspension", "injection", "ointment", "cream", "gel", "drops", "powder", "sachet", "inhaler", "spray", "other"] as const;

/** A DCR can be filed for today or up to this many days back. */
export const DCR_BACKDATE_DAYS = 3;

/** A visit whose GPS fix is better than this (metres) may set a party's missing location. */
export const LOCATION_LEARN_ACCURACY_M = 100;

/**
 * Whose records the caller sees. Admin, HR and the NSM see the whole company; every other
 * pharma role sees their reporting line (themselves and everyone below them).
 */
export type Scope = { all: true } | { all: false; ids: string[] };

export const seesWholeCompany = (role: string, permissions: readonly string[]): boolean =>
  permissions.includes("*") || PHARMA_SEE_ALL_ROLES.includes(role);

export const inScope = (scope: Scope, employeeId: string | null | undefined): boolean =>
  scope.all || (!!employeeId && scope.ids.includes(employeeId));

export interface DayCounts {
  doctorCalls: number;
  chemistCalls: number;
  stockistCalls: number;
}

export function countCalls(visits: readonly { partyType: string }[]): DayCounts {
  const counts: DayCounts = { doctorCalls: 0, chemistCalls: 0, stockistCalls: 0 };
  for (const v of visits) {
    if (v.partyType === "doctor") counts.doctorCalls++;
    else if (v.partyType === "chemist") counts.chemistCalls++;
    else if (v.partyType === "stockist") counts.stockistCalls++;
  }
  return counts;
}

/** Days between two YYYY-MM-DD dates (b - a). */
export function daysBetween(a: string, b: string): number {
  return Math.round((Date.parse(`${b}T00:00:00Z`) - Date.parse(`${a}T00:00:00Z`)) / 86_400_000);
}

/** Why a DCR for `date` cannot be filed on `today`, or null when it can. */
export function dcrDateProblem(date: string, today: string): string | null {
  const back = daysBetween(date, today);
  if (back < 0) return "A Daily Call Report cannot be filed for a future date";
  if (back > DCR_BACKDATE_DAYS) return `A Daily Call Report can be filed only for today or the last ${DCR_BACKDATE_DAYS} days`;
  return null;
}

/** Every YYYY-MM-DD in a YYYY-MM month. */
export function daysOfMonth(month: string): string[] {
  const [y, m] = month.split("-").map(Number);
  const count = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return Array.from({ length: count }, (_, i) => `${month}-${String(i + 1).padStart(2, "0")}`);
}

/** A tour plan can be prepared for the current month or a later one. */
export const monthOpenForPlanning = (month: string, today: string): boolean => month >= today.slice(0, 7);

export interface PlanDay {
  planDate: string;
  workType: string;
  doctorIds: string[];
  chemistIds: string[];
  stockistIds: string[];
}

export interface VisitRef {
  visitDate: string;
  partyType: string;
  doctorId: string | null;
  chemistId: string | null;
  stockistId: string | null;
}

export interface DayAdherence {
  date: string;
  planned: number;
  met: number;
  unplanned: number;
  missedDoctorIds: string[];
  missedChemistIds: string[];
  missedStockistIds: string[];
}

export interface Adherence {
  days: DayAdherence[];
  planned: number;
  met: number;
  unplanned: number;
  /** met / planned as a whole percentage; null when nothing was planned. */
  percent: number | null;
}

const partyId = (v: VisitRef): string | null => (v.partyType === "doctor" ? v.doctorId : v.partyType === "chemist" ? v.chemistId : v.stockistId);

/**
 * Planned against actual: for each planned day, which planned calls were made that day and
 * which visits were not in the plan. Only days up to `today` count (the rest have not happened).
 */
export function tourPlanAdherence(days: readonly PlanDay[], visits: readonly VisitRef[], today: string): Adherence {
  const byDate = new Map<string, VisitRef[]>();
  for (const v of visits) byDate.set(v.visitDate, [...(byDate.get(v.visitDate) ?? []), v]);
  const out: DayAdherence[] = [];
  for (const d of [...days].sort((a, b) => a.planDate.localeCompare(b.planDate))) {
    if (d.planDate > today) continue;
    const done = byDate.get(d.planDate) ?? [];
    const visited = { doctor: new Set<string>(), chemist: new Set<string>(), stockist: new Set<string>() };
    for (const v of done) {
      const id = partyId(v);
      if (id && v.partyType in visited) visited[v.partyType as PartyType].add(id);
    }
    const missedDoctorIds = d.doctorIds.filter((id) => !visited.doctor.has(id));
    const missedChemistIds = d.chemistIds.filter((id) => !visited.chemist.has(id));
    const missedStockistIds = d.stockistIds.filter((id) => !visited.stockist.has(id));
    const planned = d.doctorIds.length + d.chemistIds.length + d.stockistIds.length;
    const met = planned - missedDoctorIds.length - missedChemistIds.length - missedStockistIds.length;
    const plannedSet = new Set([...d.doctorIds, ...d.chemistIds, ...d.stockistIds]);
    const unplanned = done.filter((v) => !plannedSet.has(partyId(v) ?? "")).length;
    out.push({ date: d.planDate, planned, met, unplanned, missedDoctorIds, missedChemistIds, missedStockistIds });
  }
  // Calls on a day the plan did not cover at all are unplanned too.
  const plannedDates = new Set(days.map((d) => d.planDate));
  for (const [date, done] of byDate)
    if (!plannedDates.has(date) && date <= today) out.push({ date, planned: 0, met: 0, unplanned: done.length, missedDoctorIds: [], missedChemistIds: [], missedStockistIds: [] });
  out.sort((a, b) => a.date.localeCompare(b.date));
  const planned = out.reduce((s, d) => s + d.planned, 0);
  const met = out.reduce((s, d) => s + d.met, 0);
  const unplanned = out.reduce((s, d) => s + d.unplanned, 0);
  return { days: out, planned, met, unplanned, percent: planned ? Math.round((met / planned) * 100) : null };
}
