import type {
  AdminProfile,
  AdminSession,
  AgentAttendance,
  AttendanceSummary,
  Company,
  CompanyAdmin,
  CompanyDetail,
  Lead,
  LeadReviewPage,
  LeadStats,
  LiveFix,
  Paged,
  Region,
  SaveLead,
  ShiftRoute,
  Staff,
  StaffSession,
  StaffUser,
  SuperAdminChoice,
  TrackedDay,
  TrackingConsent,
  TrackingDay,
} from "./types";
import type { Industry, ModuleKey } from "./modules";

/** The backend API base URL, e.g. http://localhost:5100/api (set VITE_API_URL to change it). */
export const API_URL = String(import.meta.env.VITE_API_URL || "http://localhost:5100/api").replace(/\/+$/, "");

/** admin: console (platform owner, Super Admin). staff: lead executives. eco: Eco Sor users (/api/v1). */
export type SessionKind = "admin" | "staff" | "eco";
interface StoredSession {
  kind: SessionKind;
  token: string;
}

const SESSION_KEY = "mt-dashboard-session";

export class ApiError extends Error {
  constructor(
    message: string,
    readonly status: number,
    /** The API's error code, e.g. "MODULE_DISABLED". */
    readonly code?: string,
  ) {
    super(message);
  }
}

/** The 403 code for a module the platform owner switched off for the company. */
export const MODULE_DISABLED = "MODULE_DISABLED";

let session: StoredSession | null = (() => {
  try {
    const raw = localStorage.getItem(SESSION_KEY);
    const parsed = raw ? (JSON.parse(raw) as StoredSession) : null;
    return parsed?.token && (parsed.kind === "admin" || parsed.kind === "staff" || parsed.kind === "eco") ? parsed : null;
  } catch {
    return null;
  }
})();

let onSessionEnded: ((reason?: string) => void) | null = null;

export const getSession = (): StoredSession | null => session;

export function setSession(next: StoredSession | null): void {
  session = next;
  if (next) localStorage.setItem(SESSION_KEY, JSON.stringify(next));
  else localStorage.removeItem(SESSION_KEY);
}

/**
 * Called when the API rejects the stored token (expired, password changed, account suspended, or
 * the company's module for this kind of account switched off), with the server's reason.
 */
export function onUnauthorized(handler: ((reason?: string) => void) | null): void {
  onSessionEnded = handler;
}

let onModuleSwitchedOff: (() => void) | null = null;

/**
 * Called when the API refuses a request because the platform owner switched that module off
 * for the company, so the signed-in profile (and with it the sidebar) can be reloaded.
 */
export function onModuleDisabled(handler: (() => void) | null): void {
  onModuleSwitchedOff = handler;
}

export type Query = Record<string, string | number | boolean | null | undefined>;

export interface RequestOptions {
  method?: string;
  body?: unknown;
  /** multipart/form-data body (file uploads). */
  form?: FormData;
  query?: Query;
  auth?: boolean;
  headers?: Record<string, string>;
}

export interface PageMeta {
  page: number;
  limit: number;
  total: number;
  pages: number;
}

async function request<T>(path: string, options: RequestOptions = {}): Promise<T> {
  return (await send<T>(path, options)).data as T;
}

/** A paged /api/v1 list: the rows plus page, limit and total. */
export async function requestPage<T>(path: string, options: RequestOptions = {}): Promise<{ items: T[]; meta: PageMeta } & Record<string, unknown>> {
  const payload = await send<T[]>(path, options);
  const { data, meta, success: _s, ...rest } = payload as unknown as { data: T[]; meta: PageMeta; success: boolean } & Record<string, unknown>;
  return { ...rest, items: data ?? [], meta: meta ?? { page: 1, limit: data?.length ?? 0, total: data?.length ?? 0, pages: 1 } };
}

/** Any API call (data only). */
export const apiRequest = request;

async function send<T>(path: string, options: RequestOptions = {}): Promise<{ success?: boolean; data?: T; message?: string | string[] } & Record<string, unknown>> {
  const { method = "GET", body, form, query, auth = true } = options;
  const url = new URL(API_URL + path);
  for (const [key, value] of Object.entries(query ?? {}))
    if (value !== undefined && value !== null && value !== "") url.searchParams.set(key, String(value));

  const headers: Record<string, string> = { Accept: "application/json" };
  if (body !== undefined && !form) headers["Content-Type"] = "application/json";
  Object.assign(headers, options.headers ?? {});
  const sent = auth ? session : null;
  if (sent) headers.Authorization = `Bearer ${sent.token}`;

  let response: Response;
  try {
    response = await fetch(url, {
      method,
      headers,
      body: form ?? (body === undefined ? undefined : JSON.stringify(body)),
      cache: "no-store",
    });
  } catch {
    throw new ApiError(`Cannot reach the server (${API_URL}). Check that the backend is running.`, 0);
  }

  let payload: ({ success?: boolean; data?: T; message?: string | string[] } & Record<string, unknown>) | null = null;
  try {
    payload = await response.json();
  } catch {
    /* empty or non-JSON body */
  }

  if (response.status === 401 && sent) {
    const reason = typeof payload?.message === "string" && payload.message.trim() ? payload.message : undefined;
    // Only end the session that made this call (a newer sign-in may have replaced it).
    if (session?.token === sent.token) {
      setSession(null);
      onSessionEnded?.(reason);
    }
    throw new ApiError(reason ?? "Your session has ended. Please sign in again.", 401, typeof payload?.code === "string" ? payload.code : undefined);
  }
  if (!response.ok || payload?.success === false) {
    const raw = payload?.message;
    const message = Array.isArray(raw) ? raw.join(". ") : raw;
    const code = typeof payload?.code === "string" ? payload.code : undefined;
    if (response.status === 403 && code === MODULE_DISABLED && sent && session?.token === sent.token) onModuleSwitchedOff?.();
    throw new ApiError(message || `Request failed (${response.status})`, response.status, code);
  }
  return payload ?? {};
}

/** Downloads a file (e.g. a CSV report) with the signed-in token and saves it. */
export async function apiDownload(path: string, query: Query, filename: string): Promise<void> {
  const url = new URL(API_URL + path);
  for (const [key, value] of Object.entries(query)) if (value !== undefined && value !== null && value !== "") url.searchParams.set(key, String(value));
  const response = await fetch(url, { headers: session ? { Authorization: `Bearer ${session.token}` } : {}, cache: "no-store" });
  if (response.status === 401) {
    setSession(null);
    onSessionEnded?.();
    throw new ApiError("Your session has ended. Please sign in again.", 401);
  }
  if (!response.ok) {
    let message = `Download failed (${response.status})`;
    try {
      message = (await response.json()).message ?? message;
    } catch {
      /* not JSON */
    }
    throw new ApiError(message, response.status);
  }
  const blob = await response.blob();
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}

const enc = encodeURIComponent;

/** Loads every page of a paged list (100 per request). */
async function everyPage<T>(load: (page: number) => Promise<Paged<T>>): Promise<T[]> {
  const all: T[] = [];
  for (let page = 1; page <= 100; page += 1) {
    const data = await load(page);
    all.push(...(data?.items ?? []));
    if (!data?.items?.length || all.length >= Number(data.total ?? 0)) break;
  }
  return all;
}

export type LeadQuery = {
  status?: string;
  interest?: string;
  search?: string;
  capturedBy?: string;
  page?: number;
  limit?: number;
};

export type LeadDecision = "approve" | "reject" | "convert" | "reopen";

export interface StaffInput {
  name?: string;
  phone?: string;
  email?: string;
  password?: string;
  role?: string;
  status?: string;
  state?: string;
  district?: string;
  employeeCode?: string;
  notes?: string;
}

const A = "/lead-collection/admin";

/** Super Admin routes (/api/auth and /api/lead-collection/admin). */
export const adminApi = {
  login: (email: string, password: string) =>
    request<AdminSession>("/auth/login", { method: "POST", body: { email, password }, auth: false }),
  me: () => request<AdminProfile>("/auth/me"),
  /** A Super Admin with more than one company: a new session in another of them. */
  switchCompany: (companyId: string) =>
    request<AdminSession>("/auth/switch-company", { method: "POST", body: { companyId } }),
  changePassword: (currentPassword: string, newPassword: string) =>
    request<AdminSession>("/auth/change-password", { method: "POST", body: { currentPassword, newPassword } }),

  leadStats: () => request<LeadStats>(`${A}/leads/stats`),
  leads: (query: LeadQuery) => request<Paged<Lead>>(`${A}/leads`, { query }),
  /** Every lead created since `since`. The list is newest first, so paging stops at the first older one. */
  leadsSince: async (since: Date): Promise<Lead[]> => {
    const all: Lead[] = [];
    for (let page = 1; page <= 50; page += 1) {
      const data = await request<Paged<Lead>>(`${A}/leads`, { query: { page, limit: 100 } });
      const items = data?.items ?? [];
      all.push(...items);
      const oldest = items[items.length - 1];
      if (!oldest || new Date(oldest.createdAt ?? oldest.capturedAt).getTime() < since.getTime() || all.length >= Number(data.total ?? 0)) break;
    }
    return all;
  },
  lead: (id: string) => request<Lead>(`${A}/leads/${enc(id)}`),
  createLead: (body: SaveLead) => request<Lead>(`${A}/leads`, { method: "POST", body }),
  updateLead: (id: string, body: SaveLead) => request<Lead>(`${A}/leads/${enc(id)}`, { method: "PUT", body }),
  assignLead: (id: string, agentId: string | null) =>
    request<Lead>(`${A}/leads/${enc(id)}/assign`, { method: "POST", body: { agentId } }),
  decideLead: (id: string, decision: LeadDecision, note: string) =>
    request<Lead>(`${A}/leads/${enc(id)}/${decision}`, { method: "POST", body: note.trim() ? { note: note.trim() } : {} }),
  deleteLead: (id: string) => request<{ id: string }>(`${A}/leads/${enc(id)}`, { method: "DELETE" }),

  regions: () => request<Region[]>(`${A}/regions`),
  addRegion: (state: string, district: string) =>
    request<Region>(`${A}/regions`, { method: "POST", body: { state, district } }),
  removeRegion: (state: string, district: string) =>
    request<{ deleted: boolean }>(`${A}/regions`, { method: "DELETE", query: { state, district } }),

  allStaff: () => everyPage((page) => request<Paged<Staff>>(`${A}/users`, { query: { page, limit: 100 } })),
  staff: (id: string) => request<Staff>(`${A}/users/${enc(id)}`),
  createStaff: (body: StaffInput) => request<Staff>(`${A}/users`, { method: "POST", body }),
  updateStaff: (id: string, body: StaffInput) => request<Staff>(`${A}/users/${enc(id)}`, { method: "PUT", body }),
  resetPassword: (id: string, password?: string) =>
    request<{ id: string; temporaryPassword?: string }>(`${A}/users/${enc(id)}/reset-password`, {
      method: "POST",
      body: password ? { password } : {},
    }),
  deleteStaff: (id: string) =>
    request<{ id: string; leadsRetained: number }>(`${A}/users/${enc(id)}`, { method: "DELETE" }),

  attendanceSummary: () => request<AttendanceSummary>(`${A}/attendance/summary`),
  agentAttendance: (id: string, limit = 31) =>
    request<AgentAttendance>(`${A}/attendance/agent/${enc(id)}`, { query: { limit } }),

  live: () => request<LiveFix[]>(`${A}/tracking/live`),
  agentDay: (id: string, date: string) =>
    request<{ agent: { id: string; consent: TrackingConsent }; day: TrackingDay }>(
      `${A}/agents/${enc(id)}/tracking`,
      { query: { date } },
    ),
  /** Per-day totals for days with GPS points, newest first (at most 90 days). */
  agentDays: (id: string, range: { startDate?: string; endDate?: string } = {}) =>
    request<TrackedDay[]>(`${A}/agents/${enc(id)}/tracking/history`, { query: range }),
  shiftRoute: (agentId: string, attendanceId: string) =>
    request<{ shift: ShiftRoute }>(`${A}/agents/${enc(agentId)}/shifts/${enc(attendanceId)}/route`),
};

export interface CompanyInput {
  name?: string;
  status?: "active" | "suspended";
  contactPerson?: string;
  contactEmail?: string;
  contactPhone?: string;
  notes?: string;
  /** Every module the company may use; one left out is switched off for its Super Admins and staff. */
  modules?: ModuleKey[];
  /** The logo as a data: URL (PNG, JPEG or WEBP); "" removes it. */
  logo?: string;
  /** The web name: the company's sign-in page is the dashboard address + /<slug>. */
  slug?: string;
  /** The company's own domain, e.g. indopride.com; "" removes it. */
  customDomain?: string;
}

export interface NewCompanyInput extends CompanyInput {
  name: string;
  /** "marketing" (default) or "pharma"; cannot be changed later. */
  industry?: Industry;
  /** An existing Super Admin who runs this company too (instead of a new one from adminName/adminEmail). */
  existingAdminId?: string;
  adminName?: string;
  adminEmail?: string;
  adminPassword?: string;
}

/** Platform owner routes (/api/platform): companies and their Super Admins. */
export const platformApi = {
  companies: () => request<Company[]>("/platform/companies"),
  company: (id: string) => request<CompanyDetail>(`/platform/companies/${enc(id)}`),
  createCompany: (body: NewCompanyInput) =>
    request<{ company: Company; admin: CompanyAdmin; temporaryPassword?: string }>("/platform/companies", {
      method: "POST",
      body,
    }),
  updateCompany: (id: string, body: CompanyInput) =>
    request<Company>(`/platform/companies/${enc(id)}`, { method: "PUT", body }),
  addAdmin: (companyId: string, body: { name: string; email: string; password?: string }) =>
    request<{ admin: CompanyAdmin; temporaryPassword?: string }>(`/platform/companies/${enc(companyId)}/admins`, {
      method: "POST",
      body,
    }),
  /** Every Super Admin, with the companies they run. */
  superAdmins: () => request<SuperAdminChoice[]>("/platform/admins"),
  /** Gives an existing Super Admin (of another company) this company too. */
  linkAdmin: (companyId: string, adminId: string) =>
    request<CompanyAdmin>(`/platform/companies/${enc(companyId)}/admins/link`, { method: "POST", body: { adminId } }),
  /** Takes this company away from a Super Admin who was given it later. */
  unlinkAdmin: (companyId: string, adminId: string) =>
    request<CompanyAdmin>(`/platform/companies/${enc(companyId)}/admins/${enc(adminId)}/link`, { method: "DELETE" }),
  updateAdmin: (adminId: string, body: { name?: string; email?: string; status?: "active" | "suspended" }) =>
    request<CompanyAdmin>(`/platform/admins/${enc(adminId)}`, { method: "PUT", body }),
  resetAdminPassword: (adminId: string, password?: string) =>
    request<{ id: string; temporaryPassword?: string }>(`/platform/admins/${enc(adminId)}/reset-password`, {
      method: "POST",
      body: password ? { password } : {},
    }),
};

const reviewPath = (token: string) => `/lead-collection/public/reviews/${encodeURIComponent(token)}`;

/** The page behind a customer's review link: no sign-in, the signed link is the key. */
export const leadReviewApi = {
  page: (token: string) => request<LeadReviewPage>(reviewPath(token), { auth: false }),
  submit: (token: string, rating: number, comment: string) =>
    request<Omit<LeadReviewPage, "visitedAt">>(reviewPath(token), { method: "POST", body: { rating, ...(comment ? { comment } : {}) }, auth: false }),
};

const S = "/lead-collection/agent/leads";

/** Lead executive / supervisor routes (/api/lead-collection/auth and /agent/leads). */
export const staffApi = {
  login: (phone: string, password: string) =>
    request<StaffSession>("/lead-collection/auth/login", { method: "POST", body: { phone, password }, auth: false }),
  me: () => request<StaffUser>("/lead-collection/auth/me"),

  stats: () => request<LeadStats>(`${S}/stats`),
  leads: (query: LeadQuery) => request<Paged<Lead>>(S, { query }),
  lead: (id: string) => request<Lead>(`${S}/${enc(id)}`),
  createLead: (body: SaveLead) => request<Lead>(S, { method: "POST", body }),
  updateLead: (id: string, body: SaveLead) => request<Lead>(`${S}/${enc(id)}`, { method: "PUT", body }),
  assignLead: (id: string, agentId: string | null) =>
    request<Lead>(`${S}/${enc(id)}/assign`, { method: "POST", body: { agentId } }),
  /** Field agents of the signed-in user's district. */
  fieldAgents: () => request<Staff[]>(`${S}/field-agents`),
};

/** Runs `work` over `items`, at most `limit` at a time, keeping the input order. */
export async function mapLimit<T, R>(items: T[], limit: number, work: (item: T) => Promise<R>): Promise<R[]> {
  const results = new Array<R>(items.length);
  let next = 0;
  const worker = async () => {
    while (next < items.length) {
      const i = next++;
      results[i] = await work(items[i]);
    }
  };
  await Promise.all(Array.from({ length: Math.min(limit, items.length) }, worker));
  return results;
}
