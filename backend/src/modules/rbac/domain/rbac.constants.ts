/** Eco Sor roles, the permission catalogue and each role's default grants. */
import type { Industry } from "../../platform/domain/company-modules";

export const ECO_ROLES = [
  "admin",
  "sales_manager",
  "tele_sales",
  "field_sales",
  "support_manager",
  "field_support",
  "hr",
  "logistics",
  "distributor",
  "customer",
  // Pharma edition: the field sales hierarchy, top to bottom.
  "nsm",
  "zsm",
  "rsm",
  "asm",
  "mr",
] as const;
export type EcoRole = (typeof ECO_ROLES)[number];

export const ROLE_DEFS: Record<EcoRole, { name: string; description: string }> = {
  admin: { name: "Admin", description: "Full access to everything in the company." },
  sales_manager: { name: "Sales Manager", description: "Assigns distributor visits, reviews purchase requests and sales reports." },
  tele_sales: { name: "Tele-Sales", description: "Calls distributors, logs calls and follow-ups, raises purchase requests." },
  field_sales: { name: "Field Sales", description: "Visits distributors with GPS check-in, files reports, raises purchase requests." },
  support_manager: { name: "Support Manager", description: "Reviews complaints, assigns engineers and monitors service work." },
  field_support: { name: "Field Support Engineer", description: "Handles assigned complaints on site and files service reports." },
  hr: { name: "HR", description: "Manages employees, attendance corrections, expenses, leave and payroll." },
  logistics: { name: "Logistics", description: "Dispatches approved orders, records delivery or rejection, transfers and cancels shipments." },
  distributor: { name: "Distributor", description: "Portal login for distributors and dealers: own orders and payments, and complaints for their customers." },
  customer: { name: "Customer", description: "Customer app: own products and complaints only." },
  nsm: { name: "National Sales Manager", description: "Sees the whole field force: doctors, chemists, stockists, visits, DCRs and tour plans." },
  zsm: { name: "Zonal Sales Manager", description: "Manages the managers and MRs reporting to them in their zone." },
  rsm: { name: "Regional Sales Manager", description: "Manages the area managers and MRs reporting to them in their region." },
  asm: { name: "Area Sales Manager", description: "Approves the DCRs and tour plans of the MRs reporting to them and works jointly with them." },
  mr: { name: "Medical Representative", description: "Visits doctors, chemists and stockists with GPS, submits the Daily Call Report and the monthly tour plan." },
};

/** The roles each industry's companies get. Admin and HR are in both. */
export const INDUSTRY_ROLES: Record<Industry, readonly EcoRole[]> = {
  marketing: ["admin", "sales_manager", "tele_sales", "field_sales", "support_manager", "field_support", "hr", "logistics", "distributor", "customer"],
  pharma: ["admin", "hr", "nsm", "zsm", "rsm", "asm", "mr"],
};

/**
 * The default chain of command: the role each built-in role reports to. Admin is the top; distributors
 * and customers are outside the hierarchy (portal logins, not staff). The Super Admin can change it on
 * the Roles & hierarchy page; migration 0023 applied the same defaults to existing companies.
 */
export const DEFAULT_PARENT_ROLE: Partial<Record<EcoRole, EcoRole>> = {
  sales_manager: "admin",
  tele_sales: "sales_manager",
  field_sales: "sales_manager",
  support_manager: "admin",
  field_support: "support_manager",
  hr: "admin",
  logistics: "admin",
  nsm: "admin",
  zsm: "nsm",
  rsm: "zsm",
  asm: "rsm",
  mr: "asm",
};

/** Roles that are not staff: they have no employee record and no place in the hierarchy. */
export const NON_STAFF_ROLES: readonly string[] = ["distributor", "customer"];

/** Codes a custom role can never take (the built-in ones, even those of the other industry). */
export const RESERVED_ROLE_CODES: readonly string[] = [...ECO_ROLES, "super_admin", "platform_owner"];

/** True for a role the Super Admin added: what it may do is decided by its permissions, not its name. */
export const isCustomRole = (code: string): boolean => !RESERVED_ROLE_CODES.includes(code);

/** What a new custom role may do until the Super Admin edits it: the basics every employee has. */
export const CUSTOM_ROLE_BASE_GRANTS = ["attendance.own", "expenses.submit", "leaves.apply", "notifications.view", "dashboard.view"];

/** Staff roles an employee record may carry (distributors and customers have their own tables). */
export const EMPLOYEE_ROLES: readonly EcoRole[] = ["admin", "sales_manager", "tele_sales", "field_sales", "support_manager", "field_support", "hr", "logistics", "nsm", "zsm", "rsm", "asm", "mr"];

/** Pharma roles that see every doctor, visit, DCR and tour plan of the company (with admin and HR); the others see their reporting line. */
export const PHARMA_SEE_ALL_ROLES: readonly string[] = ["admin", "hr", "nsm"];

export const PERMISSIONS: Record<string, string> = {
  "users.manage": "Create and disable staff logins",
  "roles.manage": "Edit roles and their permissions",
  "settings.manage": "Change company settings",
  "audit.view": "Read the audit log",
  "dashboard.view": "Open the dashboard for your role",
  "reports.view": "Open operational reports",
  "reports.export": "Export reports to CSV",
  "products.view": "See active products",
  "products.manage": "Add and edit products",
  "distributors.view": "See distributors",
  "distributors.manage": "Add, edit and assign distributors",
  "distributors.import": "Bulk import distributors from CSV",
  "visits.view": "See sales visits",
  "visits.assign": "Assign and reschedule sales visits",
  "visits.checkin": "GPS check-in to an assigned visit",
  "visits.report": "Submit a visit report",
  "calls.log": "Log distributor calls",
  "dialer.use": "Use the sales dialer queue, place permitted calls and save dispositions",
  "dialer.manage": "Manage dialer campaigns, import/assign dialer leads and DNC list",
  "followups.manage": "Create and complete follow-ups",
  "leads.view": "See sales and distributor leads",
  "leads.create": "Generate leads",
  "leads.assign": "Assign leads to a sales agent",
  "targets.view": "See monthly sales targets and order progress",
  "targets.manage": "Set and edit monthly sales and order targets",
  "purchases.view": "See purchase requests",
  "purchases.create": "Create and submit purchase requests",
  "purchases.review": "Review requests and ask for correction",
  "purchases.approve": "Approve or reject requests",
  "purchases.process": "Mark requests processed after external invoicing",
  "payments.verify": "Verify or reject payments",
  "logistics.view": "See shipments of approved orders",
  "logistics.manage": "Dispatch, deliver, reject, transfer and cancel shipments",
  "complaints.view": "See complaints",
  "complaints.create": "Raise a complaint (customer, distributor or dealer)",
  "complaints.raise": "Raise a service complaint from leads or distributors",
  "complaints.assign": "Assign engineers to complaints",
  "complaints.service": "Check in, report and enter the customer's OTP on assigned jobs",
  "complaints.close": "Close a complaint with the customer's rating and OTP",
  "customers.manage": "Manage customers and their products",
  "customers.self": "Manage own customer profile and products",
  "attendance.own": "Check in/out and see own attendance",
  "attendance.view": "See everyone's attendance",
  "attendance.correct": "Correct attendance with a reason",
  "expenses.submit": "Submit expenses",
  "expenses.approve": "Approve, reject and reimburse expenses",
  "leaves.apply": "Apply for leave",
  "leaves.approve": "Approve or reject leave",
  "holidays.manage": "Maintain the holiday calendar",
  "employees.manage": "Manage employee records",
  "payroll.manage": "Generate, approve and finalize payroll",
  "notifications.view": "See own notifications",
  // Pharma edition
  "doctors.view": "See doctors (your own, or your team's)",
  "doctors.manage": "Add and edit doctors",
  "chemists.view": "See chemists (medical stores)",
  "chemists.manage": "Add and edit chemists",
  "stockists.view": "See stockists and distributors",
  "stockists.manage": "Add and edit stockists and distributors",
  "pharma_products.manage": "Add and edit the pharmaceutical product master",
  "pharma_visits.view": "See doctor, chemist and stockist visits",
  "pharma_visits.record": "Record a GPS visit to a doctor, chemist or stockist",
  "dcr.submit": "Submit your Daily Call Report",
  "dcr.approve": "Approve or reject the Daily Call Reports of your team",
  "tour_plans.submit": "Prepare and submit your monthly tour plan",
  "tour_plans.approve": "Approve or reject the tour plans of your team",
};

const COMMON = ["attendance.own", "expenses.submit", "leaves.apply", "notifications.view", "dashboard.view"];

/** A Medical Representative: their own doctors, chemists, visits, DCR and tour plan. */
const PHARMA_FIELD = [...COMMON, "products.view", "doctors.view", "doctors.manage", "chemists.view", "chemists.manage", "stockists.view", "pharma_visits.view", "pharma_visits.record", "dcr.submit", "tour_plans.submit"];
/** ASM, RSM, ZSM and NSM: their team's field work and approvals, plus their own visits (joint working). */
const PHARMA_MANAGER = [...PHARMA_FIELD, "stockists.manage", "dcr.approve", "tour_plans.approve", "attendance.view", "expenses.approve", "leaves.approve", "reports.view", "reports.export"];

/** admin holds every permission ("*"); the others are listed. */
export const DEFAULT_GRANTS: Record<Exclude<EcoRole, "admin">, string[]> = {
  sales_manager: [...COMMON, "products.view", "distributors.view", "distributors.manage", "visits.view", "visits.assign", "followups.manage", "calls.log", "dialer.use", "dialer.manage", "leads.view", "leads.create", "leads.assign", "targets.view", "targets.manage", "complaints.raise", "purchases.view", "purchases.create", "purchases.review", "reports.view", "reports.export", "expenses.approve", "leaves.approve", "attendance.view"],
  tele_sales: [...COMMON, "products.view", "distributors.view", "distributors.manage", "calls.log", "dialer.use", "followups.manage", "visits.view", "leads.view", "leads.create", "leads.assign", "targets.view", "complaints.raise", "purchases.view", "purchases.create"],
  field_sales: [...COMMON, "products.view", "distributors.view", "visits.view", "visits.checkin", "visits.report", "followups.manage", "calls.log", "dialer.use", "leads.view", "leads.create", "targets.view", "purchases.view", "purchases.create"],
  support_manager: [...COMMON, "complaints.view", "complaints.assign", "complaints.close", "complaints.raise", "customers.manage", "leads.view", "reports.view", "reports.export", "expenses.approve", "leaves.approve", "attendance.view"],
  field_support: [...COMMON, "complaints.view", "complaints.service", "complaints.close"],
  logistics: [...COMMON, "logistics.view", "logistics.manage", "purchases.view", "products.view", "distributors.view", "reports.view"],
  hr: [...COMMON, "employees.manage", "users.manage", "attendance.view", "attendance.correct", "expenses.approve", "leaves.approve", "holidays.manage", "payroll.manage", "reports.view", "reports.export"],
  distributor: ["products.view", "distributors.view", "purchases.view", "purchases.create", "complaints.view", "complaints.create", "complaints.assign", "complaints.close", "notifications.view", "dashboard.view"],
  customer: ["complaints.view", "complaints.create", "customers.self", "notifications.view"],
  mr: PHARMA_FIELD,
  asm: PHARMA_MANAGER,
  rsm: PHARMA_MANAGER,
  zsm: PHARMA_MANAGER,
  nsm: [...PHARMA_MANAGER, "pharma_products.manage"],
};

/** Bump when DEFAULT_GRANTS gains entries, and list the new ones in GRANTS_ADDED: companies get them added once (nothing is removed). */
export const GRANTS_VERSION = 9;

/**
 * What each version after 7 added. A company that already had version 7 gets only these, so a permission its
 * admin took away from a role stays away.
 */
export const GRANTS_ADDED: Record<number, Partial<Record<EcoRole, string[]>>> = {
  // Distributors and dealers choose the engineer for their own customers' complaints (assertCanSeeComplaint limits it).
  8: { distributor: ["complaints.assign"] },
  9: {
    sales_manager: ["dialer.use", "dialer.manage"],
    tele_sales: ["dialer.use"],
    field_sales: ["dialer.use"],
  },
};

export const ALL_PERMISSIONS = "*";
