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
import { uuid } from "./eco/format";

/** The backend API base URL, e.g. http://localhost:5100/api (set VITE_API_URL to change it). "/api" is this same address. */
export const API_URL = String(import.meta.env.VITE_API_URL || "http://localhost:5100/api").replace(/\/+$/, "");
const API_BASE = new URL(API_URL, window.location.origin).href.replace(/\/+$/, "");

/**
 * With the API on the dashboard's own address (VITE_API_URL=/api) the session is kept in a cookie that no
 * script on the page can read. On another address the browser would not send such a cookie, so the token is
 * kept in this browser's storage.
 */
const COOKIE_SESSION = new URL(API_BASE).origin === window.location.origin;

/** admin: console (platform owner, Super Admin). staff: lead executives. eco: Eco Sor users (/api/v1). */
export type SessionKind = "admin" | "staff" | "eco";
interface StoredSession {
  kind: SessionKind;
  /** Empty when the session is in the cookie. */
  token: string;
  /** Tells one sign-in from another. */
  id: string;
}

const SESSION_KEY = "mt-dashboard-session";
/** Set while a sign-out has not reached the server yet. */
const SIGN_OUT_KEY = "mt-sign-out-pending";

export class ApiError extends Error {
  constructor(
    message: string,
    /** The HTTP status, or 0 when no answer came. */
    readonly status: number,
    /** The API's error code, e.g. "MODULE_DISABLED". */
    readonly code?: string,
  ) {
    super(message);
  }
}

/** The 403 code for a module the platform owner switched off for the company. */
export const MODULE_DISABLED = "MODULE_DISABLED";

function readSession(raw: string | null): StoredSession | null {
  try {
    const parsed = raw ? (JSON.parse(raw) as Partial<StoredSession>) : null;
    if (!parsed || !(parsed.token || COOKIE_SESSION) || !["admin", "staff", "eco"].includes(String(parsed.kind))) return null;
    return { kind: parsed.kind as SessionKind, token: parsed.token ?? "", id: parsed.id ?? "" };
  } catch {
    return null;
  }
}

let session: StoredSession | null = readSession(localStorage.getItem(SESSION_KEY));
// Signed in before sessions had an id.
if (session && !session.id) setSession(session);

let onSessionEnded: ((reason?: string) => void) | null = null;

export const getSession = (): StoredSession | null => session;

/** Remembers a sign-in (no `token` when the server put it in the cookie), or forgets it. */
export function setSession(next: { kind: SessionKind; token?: string } | null): void {
  session = next && { kind: next.kind, token: next.token ?? "", id: uuid() };
  if (session) localStorage.setItem(SESSION_KEY, JSON.stringify(session));
  else localStorage.removeItem(SESSION_KEY);
}

let cookieRemoved: Promise<unknown> = Promise.resolve();

/** Signs out in this browser. `first` is a last call that still needs the session, such as telling the server. */
export function endSession(first: Promise<unknown> = Promise.resolve()): void {
  setSession(null);
  if (!COOKIE_SESSION) return;
  localStorage.setItem(SIGN_OUT_KEY, "1");
  cookieRemoved = first
    .catch(() => undefined)
    .then(() => attempt(address("/session/end"), { method: "POST" }, null))
    .then(() => localStorage.removeItem(SIGN_OUT_KEY))
    .catch(() => undefined);
}
// A sign-out that could not reach the server is finished the next time the dashboard opens.
if (COOKIE_SESSION && !session && localStorage.getItem(SIGN_OUT_KEY)) endSession();

/**
 * Called when someone signed in or out, or switched company, in another tab. With the session in a cookie all
 * tabs share it, so this tab must not go on showing the previous person's or company's pages.
 */
export function onSessionChangedElsewhere(handler: () => void): () => void {
  const listen = (event: StorageEvent) => {
    if (COOKIE_SESSION && event.key === SESSION_KEY && readSession(event.newValue)?.id !== session?.id) handler();
  };
  window.addEventListener("storage", listen);
  return () => window.removeEventListener("storage", listen);
}

/**
 * Called when the API rejects the stored session (expired, password changed, account suspended, or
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

type Payload<T = unknown> = { success?: boolean; data?: T; message?: string | string[]; code?: string } & Record<string, unknown>;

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

function address(path: string, query: Query = {}): URL {
  const url = new URL(API_BASE + path);
  for (const [key, value] of Object.entries(query)) if (value !== undefined && value !== null && value !== "") url.searchParams.set(key, String(value));
  return url;
}

async function send<T>(path: string, options: RequestOptions = {}): Promise<Payload<T>> {
  const { method = "GET", auth = true } = options;
  const url = address(path, options.query);
  const caller = auth ? session : null;
  if (method === "GET") return read(url, options, caller) as Promise<Payload<T>>;
  // Signing in waits for a sign-out that is still removing the old cookie.
  if (!caller) await cookieRemoved;
  return (caller ? save(url, options, caller) : attempt(url, options, null)) as Promise<Payload<T>>;
}

const pause = (ms: number) => new Promise((resolve) => setTimeout(resolve, ms));

/** A read. Tried once more when the connection dropped or the server was just restarting. */
async function read(url: URL, options: RequestOptions, caller: StoredSession | null): Promise<Payload> {
  try {
    return await attempt(url, options, caller);
  } catch (err) {
    const passing = err instanceof ApiError && (err.code === "NETWORK" || err.status === 502 || err.status === 503);
    if (!passing || !navigator.onLine) throw err;
    await pause(600 + Math.random() * 600);
    return attempt(url, options, caller);
  }
}

// ── Saves happen once ──
//
// Every save carries a key, and the server does a save it has already done under that key only once. So a
// second click while the first is on its way shares its answer, and pressing the button again after the
// answer was lost (a weak connection, a restart) repeats the same key instead of saving a second copy.

/** The save on its way for each address. */
const sending = new Map<string, { what: string; answer: Promise<Payload> }>();
/** Saves whose answer never came, by what they save. */
const unanswered = new Map<string, { key: string; at: number }>();
const REMEMBER_MS = 30 * 60_000;

/** What a save holds, as text: the same text is the same save. */
const contentOf = (options: RequestOptions): string =>
  options.form
    ? [...options.form.entries()].map(([name, value]) => `${name}=${typeof value === "string" ? value : `${value.name}|${value.size}|${value.lastModified}`}`).join("&")
    : JSON.stringify(options.body ?? null);

/** No answer, or the server broke off: the save may have been done or not. */
const unsure = (err: unknown) => err instanceof ApiError && (err.status === 0 || err.status >= 500 || err.code === "SAVE_IN_PROGRESS");

function save(url: URL, options: RequestOptions, caller: StoredSession): Promise<Payload> {
  const place = `${caller.id} ${options.method} ${url.pathname}${url.search}`;
  const what = `${place} ${contentOf(options)}`;
  const running = sending.get(place);
  if (running?.what === what) return running.answer;

  const before = unanswered.get(what);
  const key = before && Date.now() - before.at < REMEMBER_MS ? before.key : uuid();
  const answer = attempt(url, { ...options, headers: { "Idempotency-Key": key, ...options.headers } }, caller)
    .then(
      (payload) => (unanswered.delete(what), payload),
      (err: unknown) => {
        if (unsure(err)) unanswered.set(what, { key, at: Date.now() });
        else unanswered.delete(what);
        throw err;
      },
    )
    .finally(() => sending.get(place)?.answer === answer && sending.delete(place));
  sending.set(place, { what, answer });
  return answer;
}

// ── One HTTP call ──

/** The server gives up after 45 seconds (files: up to 4 minutes) and says so; these limits end a dead connection. */
const WAIT_MS = 60_000;
const WAIT_FOR_FILES_MS = 5 * 60_000;

/** Sends one request and hands its answer to `use`, all within the time limit. */
async function call<R>(url: URL, options: RequestOptions, caller: StoredSession | null, waitMs: number, use: (response: Response) => Promise<R>): Promise<R> {
  const { method = "GET", body, form } = options;
  const headers: Record<string, string> = { Accept: "application/json" };
  if (body !== undefined && !form) headers["Content-Type"] = "application/json";
  if (COOKIE_SESSION) headers["X-Session"] = "cookie";
  if (caller?.token) headers.Authorization = `Bearer ${caller.token}`;
  Object.assign(headers, options.headers);

  const limit = new AbortController();
  let late = false;
  const timer = setTimeout(() => ((late = true), limit.abort()), waitMs);
  try {
    const response = await fetch(url, { method, headers, body: form ?? (body === undefined ? undefined : JSON.stringify(body)), cache: "no-store", signal: limit.signal });
    return await use(response);
  } catch (err) {
    if (err instanceof ApiError) throw err;
    const again = method === "GET" ? "Try again." : "Try again: if it was saved already, it is not saved twice.";
    if (late) throw new ApiError(`The server took too long to answer. ${again}`, 0, "TIMEOUT");
    if (!navigator.onLine) throw new ApiError("You are offline. Check your internet connection and try again.", 0, "NETWORK");
    throw new ApiError(import.meta.env.DEV ? `Cannot reach the server (${API_URL}). Check that the backend is running.` : `Cannot reach the server. Check your internet connection. ${again}`, 0, "NETWORK");
  } finally {
    clearTimeout(timer);
  }
}

/** Turns a refusal into an ApiError with the server's own words, and ends a session the server no longer accepts. */
function refuse(response: Response, payload: Payload | null, caller: StoredSession | null): never {
  const text = Array.isArray(payload?.message) ? payload.message.join(". ") : payload?.message?.trim();
  const code = typeof payload?.code === "string" ? payload.code : undefined;
  // Only for the session that made this call (a newer sign-in may have replaced it).
  const current = Boolean(caller && session?.id === caller.id);
  if (response.status === 401 && caller) {
    if (current) {
      endSession();
      // "Unauthorized" alone tells nobody what to do: the sign-in page then has words of its own.
      onSessionEnded?.(text && !/^unauthorized$/i.test(text) ? text : undefined);
    }
    throw new ApiError(text || "Your session has ended. Please sign in again.", 401, code);
  }
  if (response.status === 403 && code === MODULE_DISABLED && current) onModuleSwitchedOff?.();
  // The first part of the request's id finds a server fault in the logs.
  const reference = response.status >= 500 ? response.headers.get("X-Request-Id")?.slice(0, 8) : undefined;
  throw new ApiError((text || `Request failed (${response.status})`) + (reference ? ` (reference ${reference})` : ""), response.status, code);
}

const attempt = (url: URL, options: RequestOptions, caller: StoredSession | null): Promise<Payload> =>
  call(url, options, caller, options.form ? WAIT_FOR_FILES_MS : WAIT_MS, async (response) => {
    const text = await response.text();
    let payload: Payload | null = null;
    try {
      payload = text ? (JSON.parse(text) as Payload) : null;
    } catch {
      /* not JSON, e.g. a page of the host while the server restarts */
    }
    if (!response.ok || payload?.success === false) refuse(response, payload, caller);
    return payload ?? {};
  });

/** Downloads a file (e.g. a CSV report) with the signed-in session and saves it. */
export async function apiDownload(path: string, query: Query, filename: string): Promise<void> {
  const caller = session;
  const blob = await call(address(path, query), {}, caller, WAIT_FOR_FILES_MS, async (response) => {
    if (!response.ok) refuse(response, (await response.json().catch(() => null)) as Payload | null, caller);
    return response.blob();
  });
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}

const enc = encodeURIComponent;

/** Loads every page of a paged list (100 per request): the first tells how many there are, the rest load side by side. */
async function everyPage<T>(load: (page: number) => Promise<Paged<T>>): Promise<T[]> {
  const first = await load(1);
  const items = first?.items ?? [];
  const pages = items.length ? Math.min(100, Math.ceil(Number(first.total ?? 0) / items.length)) : 1;
  const rest = await mapLimit(Array.from({ length: Math.max(0, pages - 1) }, (_, i) => i + 2), 4, load);
  return items.concat(...rest.map((page) => page?.items ?? []));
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
  /** Leads added and kilometres travelled by the field team, per day, oldest first (today is the last one). */
  trends: (days: number) => request<{ date: string; leads: number; km: number }[]>(`${A}/trends`, { query: { days } }),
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
  agentDays: (id: string, range: { startDate?: string; endDate?: string; routes?: "1" } = {}) =>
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
/** Numbers over every company of the platform. */
export interface PlatformTotals {
  companies: number;
  active: number;
  staff: number;
  leads: number;
}

/** How long some requests took: 95 of 100 were answered within `p95Ms`. */
export interface Speed {
  requests: number;
  errors: number;
  p50Ms: number | null;
  p95Ms: number | null;
  maxMs: number;
}

export interface SpeedReport {
  hours: number;
  overall: Speed;
  stepMinutes: number;
  timeline: { at: string; requests: number; p95Ms: number | null }[];
  routes: (Speed & { method: string; route: string })[];
  targetP95Ms: number;
  jobs: { waiting: number; running: number; failed: number };
  services: { name: string; state: "closed" | "open" | "half_open"; failures: number; opened: number }[];
  cache: { enabled: boolean; shared: boolean; redisConfigured: boolean };
}

export const platformApi = {
  /** How fast the server answered in the last hours. */
  speed: (hours: number) => request<SpeedReport>("/platform/performance", { query: { hours } }),
  /** One page of companies, with the totals of all of them. */
  companies: async (query: { page: number; limit: number; search?: string; status?: string }): Promise<Paged<Company> & { totals: PlatformTotals }> => {
    const { items, meta, totals } = await requestPage<Company>("/platform/companies", { query });
    if (totals) return { items, total: meta.total, page: meta.page, limit: meta.limit, totals: totals as PlatformTotals };
    // A server from before paging sends every company: search and page are done here.
    const q = (query.search ?? "").toLowerCase();
    const found = items.filter(
      (c) => (!query.status || c.status === query.status) && (!q || [c.name, c.contactPerson, c.contactEmail, c.contactPhone].some((v) => String(v ?? "").toLowerCase().includes(q))),
    );
    const sum = (key: "staff" | "leads") => items.reduce((n, c) => n + c.counts[key], 0);
    return {
      items: found.slice((query.page - 1) * query.limit, query.page * query.limit),
      total: found.length,
      page: query.page,
      limit: query.limit,
      totals: { companies: items.length, active: items.filter((c) => c.status === "active").length, staff: sum("staff"), leads: sum("leads") },
    };
  },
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
