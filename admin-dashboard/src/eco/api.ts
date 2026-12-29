import { apiDownload, apiRequest, requestPage, type Query } from "../api";
import type { Industry } from "../modules";

/** A row from an /api/v1 list or detail (camelCase keys, as the API returns them). */
// eslint-disable-next-line @typescript-eslint/no-explicit-any
export type Row = Record<string, any>;

export interface EcoUser {
  id: string;
  kind: "user" | "admin";
  name: string;
  email: string;
  phone: string;
  /** A built-in role code, or a custom role the Super Admin added (see roleName). */
  role: EcoRole;
  /** The role's display name; missing from an older server. */
  roleName?: string;
  permissions: string[];
  /** The modules the company may use (see modules.ts); missing from an older server = every module. */
  modules?: string[];
  companyId: string;
  /** industry decides the menus; logo is a data: URL ("" = none). Missing from an older server. */
  company: { id: string; name: string; industry?: Industry; logo?: string } | null;
  industry?: Industry;
  employeeId: string | null;
  distributorId: string | null;
  customerId: string | null;
}

export type EcoRole =
  | "admin"
  | "sales_manager"
  | "tele_sales"
  | "field_sales"
  | "support_manager"
  | "field_support"
  | "hr"
  | "logistics"
  | "distributor"
  | "customer"
  // Pharma edition
  | "nsm"
  | "zsm"
  | "rsm"
  | "asm"
  | "mr";

export interface EcoSession {
  token: string;
  expiresIn: string;
  user: EcoUser;
}

const V = "/v1";
const enc = encodeURIComponent;
const get = <T = Row>(path: string, query?: Query) => apiRequest<T>(`${V}${path}`, { query });
const list = <T = Row>(path: string, query?: Query) => requestPage<T>(`${V}${path}`, { query });
const post = <T = Row>(path: string, body: unknown = {}, headers?: Record<string, string>) => apiRequest<T>(`${V}${path}`, { method: "POST", body, headers });
const patch = <T = Row>(path: string, body: unknown) => apiRequest<T>(`${V}${path}`, { method: "PATCH", body });
const put = <T = Row>(path: string, body: unknown) => apiRequest<T>(`${V}${path}`, { method: "PUT", body });
const del = <T = Row>(path: string) => apiRequest<T>(`${V}${path}`, { method: "DELETE" });
const upload = <T = Row>(path: string, fields: Record<string, string | number | undefined>, file?: File | null) => {
  const form = new FormData();
  for (const [k, v] of Object.entries(fields)) if (v !== undefined && v !== "") form.append(k, String(v));
  if (file) form.append("file", file);
  return apiRequest<T>(`${V}${path}`, { method: "POST", form });
};

/** Every Eco Sor endpoint the dashboard uses (see the backend's /api/docs). */
export const eco = {
  // auth
  login: (identifier: string, password: string) => apiRequest<EcoSession>(`${V}/auth/login`, { method: "POST", body: { identifier, password }, auth: false }),
  me: () => get<EcoUser>("/auth/me"),
  logout: () => post("/auth/logout"),
  changePassword: (currentPassword: string, newPassword: string) => post<{ token: string }>("/auth/change-password", { currentPassword, newPassword }),
  forgotPassword: (identifier: string) => apiRequest<Row>(`${V}/auth/forgot-password`, { method: "POST", body: { identifier }, auth: false }),
  resetPassword: (identifier: string, otp: string, newPassword: string) => apiRequest<Row>(`${V}/auth/reset-password`, { method: "POST", body: { identifier, otp, newPassword }, auth: false }),

  dashboard: (kind: "admin" | "sales-manager" | "tele-sales" | "support-manager" | "hr" | "distributor" | "orders") => get(`/dashboard/${kind}`),

  // people
  employees: (q: Query) => list("/employees", q),
  employee: (id: string) => get(`/employees/${enc(id)}`),
  createEmployee: (body: Row) => post<{ employee: Row; temporaryPassword?: string }>("/employees", body),
  updateEmployee: (id: string, body: Row) => patch(`/employees/${enc(id)}`, body),
  setEmployeeActive: (id: string, active: boolean, reason?: string) => post(`/employees/${enc(id)}/${active ? "activate" : "deactivate"}`, reason ? { reason } : {}),
  resetEmployeePassword: (id: string) => post<{ temporaryPassword: string }>(`/employees/${enc(id)}/reset-password`),

  // roles and the chain of command (Super Admin)
  roles: () => get<{ roles: Row[]; catalogue: Record<string, string> }>("/roles"),
  roleHierarchy: () => get<{ roles: Row[]; employees: Row[]; catalogue: Record<string, string> }>("/roles/hierarchy"),
  createRole: (body: { name: string; description?: string; parentRoleId?: string | null; copyFromRoleId?: string; permissions?: string[] }) => post("/roles", body),
  updateRole: (id: string, body: { name?: string; description?: string; parentRoleId?: string | null }) => patch(`/roles/${enc(id)}`, body),
  deleteRole: (id: string) => del(`/roles/${enc(id)}`),
  setRolePermissions: (id: string, permissions: string[]) => put(`/roles/${enc(id)}/permissions`, { permissions }),
  assignRole: (id: string, employeeIds: string[]) => post<{ roleId: string; assigned: number }>(`/roles/${enc(id)}/members`, { employeeIds }),
  setReportingLine: (employeeId: string, managerId: string | null) => post("/roles/reporting-line", { employeeId, managerId }),

  // products
  products: (q: Query) => list("/products", q),
  createProduct: (body: Row) => post("/products", body),
  updateProduct: (id: string, body: Row) => patch(`/products/${enc(id)}`, body),
  setProductActive: (id: string, isActive: boolean) => patch(`/products/${enc(id)}/active`, { isActive }),
  productImage: (id: string, file: File) => upload(`/products/${enc(id)}/image`, {}, file),

  // distributors
  distributors: (q: Query) => list("/distributors", q),
  distributor: (id: string) => get(`/distributors/${enc(id)}`),
  distributorHistory: (id: string) => get(`/distributors/${enc(id)}/history`),
  createDistributor: (body: Row) => post("/distributors", body),
  updateDistributor: (id: string, body: Row) => patch(`/distributors/${enc(id)}`, body),
  assignExecutive: (id: string, employeeId: string, reason?: string) => post(`/distributors/${enc(id)}/assign`, { employeeId, ...(reason ? { reason } : {}) }),
  portalAccess: (id: string, enabled: boolean, role?: "distributor" | "dealer") => post<{ distributor: Row; temporaryPassword?: string }>(`/distributors/${enc(id)}/portal-access`, role ? { enabled, role } : { enabled }),
  importDistributors: (file: File, dryRun: boolean) => {
    const form = new FormData();
    form.append("file", file);
    return apiRequest<Row>(`${V}/distributors/import`, { method: "POST", form, query: { dryRun } });
  },

  // sales
  visits: (q: Query) => list("/sales/visits", q),
  visit: (id: string) => get(`/sales/visits/${enc(id)}`),
  createVisit: (body: Row) => post("/sales/visits", body),
  visitAction: (id: string, action: "complete" | "cancel" | "reschedule", body: Row = {}) => post(`/sales/visits/${enc(id)}/${action}`, body),
  followups: (q: Query) => list("/sales/followups", q),
  createFollowup: (body: Row) => post("/sales/followups", body),
  followupAction: (id: string, action: "complete" | "cancel") => post(`/sales/followups/${enc(id)}/${action}`),
  calls: (q: Query) => list("/sales/call-logs", q),
  createCall: (body: Row) => post("/sales/call-logs", body),
  salesLeadAgents: () => get<Row[]>("/sales/leads/agents"),
  salesLeads: (q: Query) => list("/sales/leads", q),
  createSalesLead: (body: Row) => post("/sales/leads", body),
  assignSalesLead: (id: string, employeeId: string, notes?: string) => post(`/sales/leads/${enc(id)}/assign`, { employeeId, ...(notes ? { notes } : {}) }),
  updateSalesLeadStatus: (id: string, status: string, notes?: string) => patch(`/sales/leads/${enc(id)}/status`, { status, ...(notes ? { notes } : {}) }),
  raiseLeadServiceComplaint: (id: string, body: Row) => post<{ complaintId: string; complaintNo: string; lead: Row }>(`/sales/leads/${enc(id)}/service-request`, body),
  salesTargets: (q: Query) => get<Row>("/sales/targets", q),
  saveSalesTarget: (body: Row) => post("/sales/targets", body),

  // dialer (P0)
  dialerSummary: () => get<Row>("/dialer/summary"),
  dialerCampaigns: () => get<Row[]>("/dialer/campaigns"),
  createDialerCampaign: (body: Row) => post("/dialer/campaigns", body),
  updateDialerCampaign: (id: string, body: Row) => patch(`/dialer/campaigns/${enc(id)}`, body),
  dialerLeads: (q: Query) => list("/dialer/leads", q),
  importDialerLeads: (body: { campaignId: string; leads: Row[] }) => post("/dialer/leads/import", body),
  assignDialerLeads: (body: { leadIds: string[]; mode: "manual" | "round_robin"; employeeIds: string[] }) => post("/dialer/leads/assign", body),
  dialerCalls: (q: Query) => list("/dialer/calls", q),
  dialerDnc: () => get<Row[]>("/dialer/dnc"),
  addDialerDnc: (body: { phone: string; reason?: string }) => post("/dialer/dnc", body),
  removeDialerDnc: (id: string) => del(`/dialer/dnc/${enc(id)}`),
  dialerPresence: () => get<Row[]>("/dialer/presence"),
  dialerPipelines: () => get<Row[]>("/dialer/pipelines"),
  dialerOpportunities: () => get<Row[]>("/dialer/opportunities"),
  createDialerOpportunity: (body: Row) => post("/dialer/opportunities", body),
  updateDialerOpportunityStage: (id: string, body: Row) => patch(`/dialer/opportunities/${enc(id)}/stage`, body),

  weeklyPerformance: (to?: string) => get<WeeklyPerformance>("/performance/weekly", { to }),
  savePerformanceTarget: (body: Row) => post("/performance/targets", body),

  // purchases and payments
  requests: (q: Query) => list("/purchase-requests", q),
  request: (id: string) => get(`/purchase-requests/${enc(id)}`),
  requestHistory: (id: string) => get(`/purchase-requests/${enc(id)}/history`),
  createRequest: (body: Row, idempotencyKey: string) => post<{ request: Row; replayed: boolean }>("/purchase-requests", body, { "Idempotency-Key": idempotencyKey }),
  updateDraft: (id: string, body: Row) => patch(`/purchase-requests/${enc(id)}/draft`, body),
  paymentProof: (id: string, fields: { amount: number; method: string; paymentDate: string; utr: string }, file: File) => upload(`/purchase-requests/${enc(id)}/payment-proof`, fields, file),
  requestAction: (id: string, action: "submit" | "resubmit" | "approve" | "reject" | "cancel" | "process" | "verify-payment" | "reject-payment", body: Row = {}, idempotencyKey?: string) =>
    post(`/purchase-requests/${enc(id)}/${action}`, body, idempotencyKey ? { "Idempotency-Key": idempotencyKey } : undefined),
  paymentQueue: (q: Query) => list("/payments/verification-queue", q),
  makeInvoice: (id: string) => post(`/purchase-requests/${enc(id)}/invoice`),
  invoiceLink: (id: string) => get<{ path: string; expiresAt: string }>(`/purchase-requests/${enc(id)}/invoice`),
  invoiceSettings: () => get("/purchase-invoices/settings"),
  saveInvoiceSettings: (body: Row) => put("/purchase-invoices/settings", body),
  proofUrl: (paymentId: string) => get<{ url: string; expiresAt: string }>(`/payments/${enc(paymentId)}/proof-url`),

  // logistics
  logisticsSummary: () => get<{ counts: Record<string, number>; trend: Row[] }>("/logistics/summary"),
  logisticsStaff: () => get<Row[]>("/logistics/staff"),
  logisticsAwaiting: () => get<Row[]>("/logistics/awaiting"),
  shipments: (q: Query) => list("/logistics/shipments", q),
  shipment: (id: string) => get(`/logistics/shipments/${enc(id)}`),
  createShipment: (requestId: string, note?: string) => post("/logistics/shipments", { requestId, ...(note ? { note } : {}) }),
  shipmentAction: (id: string, action: "dispatch" | "deliver" | "reject" | "redispatch" | "transfer" | "cancel", body: Row = {}) => post(`/logistics/shipments/${enc(id)}/${action}`, body),
  updateDispatch: (id: string, body: Row) => patch(`/logistics/shipments/${enc(id)}/dispatch`, body),

  // service
  customers: (q: Query) => list("/customers", q),
  createCustomer: (body: Row) => post("/customers", body),
  customerProducts: (q: Query) => list("/customer-products", q),
  soldProducts: (q: Query) => list("/customer-products/sold", q),
  reviewWarranty: (id: string, body: Row) => post(`/customer-products/${enc(id)}/warranty`, body),
  complaints: (q: Query) => list("/complaints", q),
  complaint: (id: string) => get(`/complaints/${enc(id)}`),
  /** A distributor or dealer raises a complaint for their customer. */
  createCustomerComplaint: (body: Row, idempotencyKey: string) => post("/complaints/for-customer", body, { "Idempotency-Key": idempotencyKey }),
  requestRating: (id: string) => post(`/complaints/${enc(id)}/request-rating`),
  sendComplaintOtp: (id: string) => post(`/complaints/${enc(id)}/send-otp`),
  verifyComplaintOtp: (id: string, otp: string) => post(`/complaints/${enc(id)}/verify-otp`, { otp }),
  closeComplaint: (id: string) => post(`/complaints/${enc(id)}/close`),
  // The public page where a customer deletes their account (no sign-in).
  deleteCustomerAccount: (mobile: string, password: string) => apiRequest<Row>(`${V}/customers/delete-account`, { method: "POST", body: { mobile, password }, auth: false }),
  // The public page behind the rating link (no sign-in).
  ratingPage: (token: string) => apiRequest<Row>(`${V}/complaint-ratings/${enc(token)}`, { auth: false }),
  submitRating: (token: string, rating: number, comment: string) => apiRequest<Row>(`${V}/complaint-ratings/${enc(token)}`, { method: "POST", body: { rating, ...(comment ? { comment } : {}) }, auth: false }),
  resendRatingOtp: (token: string) => apiRequest<Row>(`${V}/complaint-ratings/${enc(token)}/resend-otp`, { method: "POST", body: {}, auth: false }),
  complaintAction: (id: string, action: "assign" | "reassign" | "reopen", body: Row) => post(`/complaints/${enc(id)}/${action}`, body),

  // HR
  attendance: (q: Query) => list("/attendance", q),
  correctAttendance: (body: Row) => post("/attendance/corrections", body),
  /** One shift's recorded route: distance, stops, timeline and the points (check-in to check-out). */
  attendanceRoute: (attendanceId: string) => get(`/attendance/${enc(attendanceId)}/route`),
  /** Everyone on duty now with their latest point. */
  liveStaff: () => get<Row[]>("/attendance/live"),
  expenses: (q: Query) => list("/expenses", q),
  expenseAction: (id: string, action: "approve" | "reject" | "reimburse", body: Row = {}) => post(`/expenses/${enc(id)}/${action}`, body),
  leaves: (q: Query) => list("/leaves", q),
  leaveAction: (id: string, action: "approve" | "reject", body: Row = {}) => post(`/leaves/${enc(id)}/${action}`, body),
  leaveMessages: (id: string) => get<Row[]>(`/leaves/${enc(id)}/messages`),
  messageLeave: (id: string, message: string) => post(`/leaves/${enc(id)}/message`, { message }),
  holidays: (year?: string) => get<Row[]>("/holidays", { year }),
  createHoliday: (body: Row) => post("/holidays", body),
  deleteHoliday: (id: string) => del(`/holidays/${enc(id)}`),
  payroll: (q: Query) => list("/payroll", q),
  generatePayroll: (month: string) => apiRequest<Row>(`${V}/payroll/generate`, { method: "POST", query: { month }, body: {} }),
  adjustPayroll: (id: string, adjustments: number, note?: string) => patch(`/payroll/${enc(id)}/adjustment`, { adjustments, ...(note ? { note } : {}) }),
  payrollAction: (id: string, action: "approve" | "finalize") => post(`/payroll/${enc(id)}/${action}`),

  // reports, audit, files
  report: (kind: string, q: Query) => list(`/reports/${kind}`, q),
  reportCsv: (kind: string, q: Query) => apiDownload(`${V}/reports/${kind}`, { ...q, format: "csv" }, `${kind}-${q.section ?? "report"}-${new Date().toISOString().slice(0, 10)}.csv`),
  auditLogs: (q: Query) => list("/audit-logs", q),
  uploadPhoto: (file: File) => upload<{ key: string }>("/uploads", { scope: "photo" }, file),
  fileUrl: (key: string) => get<{ url: string; expiresAt: string }>("/uploads/url", { key }),
  registerPushDevice: (token: string) => post("/notifications/devices", { token, platform: "web", app: "web" }),
  removePushDevice: (token: string) => post("/notifications/devices/remove", { token }),
  put,
};

export type PerformanceMetric = "units" | "amount" | "visits" | "leads" | "calls" | "jobs" | "attendance";

/** One employee's 7 days: `pct` is the average of `results` (each capped at 100), null without a target. */
export interface PerformanceRow {
  employeeId: string;
  employeeName: string;
  employeeCode: string;
  role: string;
  roleName: string;
  hasTarget: boolean;
  pct: number | null;
  low: boolean;
  results: { metric: PerformanceMetric; target: number; actual: number; pct: number }[];
  process: { daysPresent: number; leaveDays: number; workingMinutes: number; visitsPlanned: number; visitsDone: number; calls: number; followupsDue: number; followupsDone: number };
  output: { orders: number; units: number; amount: number; leads: number; jobs: number };
  metrics: PerformanceMetric[];
  monthlyTarget: Partial<Record<PerformanceMetric, number>>;
}

export interface WeeklyPerformance {
  from: string;
  to: string;
  threshold: number;
  lowCount: number;
  noTargetCount: number;
  rows: PerformanceRow[];
}
