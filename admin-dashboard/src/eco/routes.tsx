import type { ReactElement, ReactNode } from "react";
import {
  BarChart3,
  CalendarCheck,
  CalendarRange,
  ClipboardCheck,
  FlaskConical,
  Pill,
  Stethoscope,
  Warehouse,
  CalendarDays,
  ClipboardList,
  CreditCard,
  FileClock,
  LayoutDashboard,
  ListChecks,
  MapPin,
  Network,
  Package,
  PhoneCall,
  PieChart,
  Receipt,
  ReceiptText,
  ScrollText,
  Store,
  Target,
  Truck,
  FileCheck2,
  Trophy,
  UserCog,
  Users,
  Wallet,
  Wrench,
  ShieldCheck,
} from "lucide-react";
import type { NavItem } from "../components/Layout";
import { can, hasMod, homeFor, isCustomRole, type Viewer } from "./access";
import { customReports } from "./reportKinds";
import { PHARMA_MODULES, type Industry, type ModuleKey } from "../modules";
import { lazyPage as page, type LazyPage } from "../lazyPage";
const EcoDashboard = page(() => import("../pages/admin/EcoDashboard"), "default");
const Employees = page(() => import("../pages/admin/Employees"), "default");
const Products = page(() => import("../pages/admin/Products"), "default");
const Distributors = page(() => import("../pages/admin/Distributors"), "default");
const DistributorDetail = page(() => import("../pages/admin/DistributorDetail"), "default");
const InvoiceDetails = page(() => import("../pages/admin/InvoiceDetails"), "default");
const PaymentQueue = page(() => import("../pages/admin/PaymentQueue"), "default");
const OrdersSummary = page(() => import("../pages/admin/OrdersSummary"), "default");
const AuditLogs = page(() => import("../pages/admin/AuditLogs"), "default");
const WeeklyPerformance = page(() => import("../pages/admin/WeeklyPerformance"), "default");
const RolesHierarchy = page(() => import("../pages/admin/RolesHierarchy"), "default");
const PurchaseRequests = page(() => import("../pages/admin/PurchaseRequests"), "default");
const PurchaseRequestDetail = page(() => import("../pages/admin/PurchaseRequestDetail"), "default");
const logistics = () => import("../pages/logistics/Logistics");
const LogisticsHome = page(logistics, "default");
const ShipmentDetail = page(logistics, "ShipmentDetail");
const Visits = page(() => import("../pages/sales/Visits"), "default");
const VisitDetail = page(() => import("../pages/sales/VisitDetail"), "default");
const SalesLeads = page(() => import("../pages/sales/SalesLeads"), "default");
const Dialer = page(() => import("../pages/sales/Dialer"), "default");
const TargetsOrders = page(() => import("../pages/sales/TargetsOrders"), "default");
const sales = () => import("../pages/sales/SalesWork");
const CallLogs = page(sales, "CallLogs");
const Followups = page(sales, "Followups");
const salesDash = () => import("../pages/sales/SalesDashboards");
const MyDistributors = page(salesDash, "MyDistributors");
const SalesManagerHome = page(salesDash, "SalesManagerHome");
const TeamPage = page(sales, "TeamPage");
const support = () => import("../pages/support/Support");
const ComplaintDetail = page(support, "ComplaintDetail");
const Complaints = page(support, "Complaints");
const Engineers = page(support, "Engineers");
const Customers = page(support, "Customers");
const WarrantyClaims = page(() => import("../pages/support/WarrantyClaims"), "default");
const SupportHome = page(() => import("../pages/support/SupportHome"), "SupportHome");
const hr = () => import("../pages/hr/Hr");
const Expenses = page(hr, "Expenses");
const HrAttendance = page(hr, "HrAttendance");
const HrHome = page(() => import("../pages/hr/HrHome"), "HrHome");
const LiveTracking = page(() => import("../pages/hr/LiveTracking"), "LiveTracking");
const Leaves = page(hr, "Leaves");
const Payroll = page(hr, "Payroll");
const Reports = page<typeof import("../pages/reports/Reports"), { fixedKind?: "sales" | "purchases" | "service" | "hr" }>(() => import("../pages/reports/Reports"), "default");
const PharmaDashboard = page(() => import("../../../pharma/dashboard/pages/PharmaDashboard"), "default");
const pharmaMasters = () => import("../../../pharma/dashboard/pages/Masters");
const Doctors = page(pharmaMasters, "Doctors");
const Chemists = page(pharmaMasters, "Chemists");
const Stockists = page(pharmaMasters, "Stockists");
const PharmaProducts = page(pharmaMasters, "PharmaProducts");
const PharmaVisits = page(() => import("../../../pharma/dashboard/pages/Visits"), "default");
const DcrPage = page(() => import("../../../pharma/dashboard/pages/Dcr"), "default");
const TourPlans = page(() => import("../../../pharma/dashboard/pages/TourPlans"), "default");

export interface EcoRoute {
  path: string;
  element: ReactElement;
  /** Any one of these permissions opens the page (admin opens everything). */
  perms?: string[];
  /** Only these roles (admin always passes). */
  roles?: string[];
  /** Who opens it among custom roles, instead of `roles` and `perms` (a custom role has no built-in name to match). */
  custom?: (v: Viewer) => boolean;
  /** Only companies of this industry (the page is hidden from the other). */
  industry?: Industry;
  /** The company must have ANY ONE of these modules on (the admin too). */
  modules?: ModuleKey[];
  nav?: { label: string; icon: ReactNode; section: string; end?: boolean };
}

const SECTION = { logistics: "Logistics", home: "Home", pharmaHome: "Home", field: "Field work", crm: "Doctors & trade", sales: "Sales", fieldAgent: "Field agent", orders: "Orders & payments", service: "Service", hr: "HR", admin: "Administration" };

/** Every Eco Sor page with who may open it. The sidebar and the route guards are both built from this. */
export const ECO_ROUTES: EcoRoute[] = [
  { path: "/eco", element: <EcoDashboard />, industry: "marketing", roles: ["admin"], nav: { label: "Dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.home } },
  { path: "/sales", element: <SalesManagerHome />, modules: ["sales"], roles: ["sales_manager"], nav: { label: "Sales dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.home, end: true } },
  { path: "/support", element: <SupportHome />, modules: ["service"], perms: ["complaints.assign"], custom: () => false, nav: { label: "Service dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.home } },
  { path: "/hr", element: <HrHome />, modules: ["hr"], roles: ["hr"], nav: { label: "HR dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.home, end: true } },

  // Pharma edition
  { path: "/pharma", element: <PharmaDashboard />, industry: "pharma", modules: PHARMA_MODULES, perms: ["dashboard.view"], roles: ["nsm", "zsm", "rsm", "asm", "mr"], custom: (v) => can(v, "dashboard.view") && can(v, "doctors.view", "chemists.view", "stockists.view", "pharma_visits.view", "dcr.approve", "tour_plans.approve"), nav: { label: "Dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.pharmaHome, end: true } },
  { path: "/pharma/visits", element: <PharmaVisits />, industry: "pharma", modules: ["pharma_visits"], perms: ["pharma_visits.view"], nav: { label: "Visits", icon: <MapPin size={18} />, section: SECTION.field } },
  { path: "/pharma/dcr", element: <DcrPage />, industry: "pharma", modules: ["pharma_dcr"], perms: ["dcr.submit", "dcr.approve"], nav: { label: "Daily Call Reports", icon: <ClipboardCheck size={18} />, section: SECTION.field } },
  { path: "/pharma/tour-plans", element: <TourPlans />, industry: "pharma", modules: ["pharma_tour_plans"], perms: ["tour_plans.submit", "tour_plans.approve"], nav: { label: "Tour plans", icon: <CalendarRange size={18} />, section: SECTION.field } },
  { path: "/pharma/doctors", element: <Doctors />, industry: "pharma", modules: ["pharma_doctors"], perms: ["doctors.view"], nav: { label: "Doctors", icon: <Stethoscope size={18} />, section: SECTION.crm } },
  { path: "/pharma/chemists", element: <Chemists />, industry: "pharma", modules: ["pharma_trade"], perms: ["chemists.view"], nav: { label: "Chemists", icon: <Pill size={18} />, section: SECTION.crm } },
  { path: "/pharma/stockists", element: <Stockists />, industry: "pharma", modules: ["pharma_trade"], perms: ["stockists.view"], nav: { label: "Stockists", icon: <Warehouse size={18} />, section: SECTION.crm } },
  { path: "/pharma/products", element: <PharmaProducts />, industry: "pharma", modules: ["pharma_products"], perms: ["products.view", "pharma_products.manage"], nav: { label: "Products", icon: <FlaskConical size={18} />, section: SECTION.crm } },

  { path: "/sales/team", element: <TeamPage />, modules: ["sales"], perms: ["visits.assign"], nav: { label: "Team performance", icon: <Trophy size={18} />, section: SECTION.sales } },
  { path: "/distributors", element: <Distributors />, modules: ["sales", "orders"], perms: ["distributors.view", "distributors.manage"], nav: { label: "Distributors", icon: <Store size={18} />, section: SECTION.sales } },
  { path: "/distributors/:id", element: <DistributorDetail />, modules: ["sales", "orders"], perms: ["distributors.view", "distributors.manage"] },
  { path: "/sales/leads", element: <SalesLeads />, modules: ["sales"], roles: ["sales_manager", "tele_sales", "field_sales"], perms: ["leads.view"], custom: (v) => can(v, "leads.view"), nav: { label: "Leads", icon: <ClipboardList size={18} />, section: SECTION.sales } },
  { path: "/sales/dialer", element: <Dialer />, modules: ["sales"], roles: ["sales_manager", "tele_sales", "field_sales"], perms: ["dialer.use", "dialer.manage"], custom: (v) => can(v, "dialer.use", "dialer.manage"), nav: { label: "Dialer", icon: <PhoneCall size={18} />, section: SECTION.sales } },
  { path: "/sales/targets", element: <TargetsOrders />, modules: ["sales"], roles: ["sales_manager", "tele_sales", "field_sales"], perms: ["targets.view"], custom: (v) => can(v, "targets.view"), nav: { label: "Targets & orders", icon: <Target size={18} />, section: SECTION.sales } },
  { path: "/reports/sales", element: <Reports fixedKind="sales" />, modules: ["sales"], roles: ["sales_manager"], perms: ["reports.view"], custom: customReports("sales"), nav: { label: "Reports", icon: <BarChart3 size={18} />, section: SECTION.sales } },

  { path: "/sales/my-distributors", element: <MyDistributors />, modules: ["sales"], roles: ["tele_sales", "field_sales"], nav: { label: "My distributors", icon: <Store size={18} />, section: SECTION.fieldAgent } },
  { path: "/sales/visits", element: <Visits />, modules: ["sales"], perms: ["visits.view"], nav: { label: "Visits", icon: <CalendarCheck size={18} />, section: SECTION.fieldAgent } },
  { path: "/sales/visits/:id", element: <VisitDetail />, modules: ["sales"], perms: ["visits.view"] },
  { path: "/sales/followups", element: <Followups />, modules: ["sales"], perms: ["followups.manage"], nav: { label: "Follow-ups", icon: <ListChecks size={18} />, section: SECTION.fieldAgent } },
  { path: "/sales/calls", element: <CallLogs />, modules: ["sales"], perms: ["calls.log"], nav: { label: "Call log", icon: <PhoneCall size={18} />, section: SECTION.fieldAgent } },

  // New orders: the Super Admin approves them here; an approved order goes to logistics.
  { path: "/purchase-requests", element: <PurchaseRequests />, modules: ["orders"], roles: ["admin"], perms: ["purchases.approve"], custom: (v) => can(v, "purchases.view"), nav: { label: "Order approvals", icon: <FileCheck2 size={18} />, section: SECTION.orders } },
  { path: "/purchase-requests/:id", element: <PurchaseRequestDetail />, modules: ["orders"], perms: ["purchases.view"] },
  { path: "/payments", element: <PaymentQueue />, modules: ["orders"], perms: ["payments.verify"], nav: { label: "Payment verification", icon: <CreditCard size={18} />, section: SECTION.orders } },
  { path: "/products", element: <Products />, modules: ["orders"], perms: ["products.manage"], nav: { label: "Products", icon: <Package size={18} />, section: SECTION.orders } },
  { path: "/invoice-details", element: <InvoiceDetails />, modules: ["orders"], perms: ["settings.manage"], nav: { label: "Invoice details", icon: <ReceiptText size={18} />, section: SECTION.orders } },
  { path: "/orders/summary", element: <OrdersSummary />, modules: ["orders"], roles: ["sales_manager"], perms: ["purchases.view"], custom: (v) => can(v, "purchases.view"), nav: { label: "Summary", icon: <PieChart size={18} />, section: SECTION.orders } },
  { path: "/reports/purchases", element: <Reports fixedKind="purchases" />, modules: ["orders"], roles: ["sales_manager"], perms: ["reports.view"], custom: customReports("purchases"), nav: { label: "Reports", icon: <BarChart3 size={18} />, section: SECTION.orders } },
  { path: "/logistics", element: <LogisticsHome />, modules: ["orders"], perms: ["logistics.view"], nav: { label: "Logistics", icon: <Truck size={18} />, section: SECTION.logistics, end: true } },
  { path: "/logistics/shipments/:id", element: <ShipmentDetail />, modules: ["orders"], perms: ["logistics.view"] },

  { path: "/complaints", element: <Complaints />, modules: ["service"], perms: ["complaints.assign"], custom: (v) => can(v, "complaints.view"), nav: { label: "Complaints", icon: <Wrench size={18} />, section: SECTION.service } },
  { path: "/complaints/:id", element: <ComplaintDetail />, modules: ["service"], perms: ["complaints.view"] },
  { path: "/service/engineers", element: <Engineers />, modules: ["service"], roles: ["support_manager"], perms: ["complaints.assign", "reports.view"], custom: (v) => can(v, "complaints.assign") && can(v, "reports.view"), nav: { label: "Engineers", icon: <UserCog size={18} />, section: SECTION.service } },
  { path: "/service/customers", element: <Customers />, modules: ["service"], perms: ["customers.manage"], nav: { label: "Customers", icon: <Users size={18} />, section: SECTION.service } },
  { path: "/service/warranty", element: <WarrantyClaims />, modules: ["service"], perms: ["customers.manage"], nav: { label: "Warranty", icon: <ShieldCheck size={18} />, section: SECTION.service } },
  { path: "/reports/service", element: <Reports fixedKind="service" />, modules: ["service"], roles: ["support_manager"], perms: ["reports.view"], custom: customReports("service"), nav: { label: "Reports", icon: <BarChart3 size={18} />, section: SECTION.service } },

  { path: "/employees", element: <Employees />, perms: ["employees.manage"], nav: { label: "Employees", icon: <Users size={18} />, section: SECTION.hr } },
  { path: "/hr/employees", element: <Employees />, perms: ["employees.manage"] },
  { path: "/hr/attendance", element: <HrAttendance />, modules: ["hr"], perms: ["attendance.view"], nav: { label: "Attendance", icon: <CalendarDays size={18} />, section: SECTION.hr } },
  { path: "/hr/live", element: <LiveTracking />, modules: ["hr"], perms: ["attendance.view"], nav: { label: "Live tracking", icon: <MapPin size={18} />, section: SECTION.hr } },
  { path: "/hr/expenses", element: <Expenses />, modules: ["hr"], perms: ["expenses.approve"], nav: { label: "Expenses", icon: <Receipt size={18} />, section: SECTION.hr } },
  { path: "/hr/leaves", element: <Leaves />, modules: ["hr"], perms: ["leaves.approve", "holidays.manage"], nav: { label: "Leave & holidays", icon: <FileClock size={18} />, section: SECTION.hr } },
  { path: "/hr/payroll", element: <Payroll />, modules: ["hr"], perms: ["payroll.manage"], nav: { label: "Payroll", icon: <Wallet size={18} />, section: SECTION.hr } },
  { path: "/reports/hr", element: <Reports fixedKind="hr" />, modules: ["hr"], roles: ["hr"], perms: ["reports.view"], custom: customReports("hr"), nav: { label: "Reports", icon: <BarChart3 size={18} />, section: SECTION.hr } },

  { path: "/reports/:kind", element: <Reports />, perms: ["reports.view"] },
  { path: "/performance", element: <WeeklyPerformance />, roles: ["admin"], nav: { label: "Weekly performance", icon: <Trophy size={18} />, section: SECTION.admin } },
  { path: "/roles", element: <RolesHierarchy />, roles: ["admin"], perms: ["roles.manage"], nav: { label: "Roles & hierarchy", icon: <Network size={18} />, section: SECTION.admin } },
  { path: "/audit-logs", element: <AuditLogs />, roles: ["admin"], nav: { label: "Audit log", icon: <ScrollText size={18} />, section: SECTION.admin } },
];

export const allowed = (v: Viewer, r: Pick<EcoRoute, "perms" | "roles" | "custom" | "modules" | "industry">): boolean =>
  (!r.industry || r.industry === v.industry) &&
  (!r.modules || hasMod(v, ...r.modules)) &&
  (r.custom && isCustomRole(v.role) ? r.custom(v) : (!r.roles || v.role === "admin" || r.roles.includes(v.role)) && (!r.perms || can(v, ...r.perms)));

/** Where this viewer lands: their role's home, or the first page they may open (custom roles, or when its module is off). */
export function landingFor(v: Viewer): string {
  const home = homeFor(v.role, v.industry);
  const route = ECO_ROUTES.find((r) => r.path === home);
  if (route ? allowed(v, route) : home !== "/") return home;
  return ECO_ROUTES.find((r) => r.nav && allowed(v, r))?.path ?? "/my-account";
}

/** Sidebar for this viewer: only pages they may open, grouped by section. */
export function ecoNav(v: Viewer, extra: NavItem[] = []): NavItem[] {
  const items: (NavItem & { group: string })[] = ECO_ROUTES.filter((r) => r.nav && allowed(v, r)).map((r) => ({ to: r.path, preload: (r.element.type as LazyPage<unknown>).preload, label: r.nav!.label, icon: r.nav!.icon, end: r.nav!.end, group: r.nav!.section === SECTION.home && v.industry === "pharma" ? SECTION.pharmaHome : r.nav!.section }));
  // Extra items keep the group of the last item that named one.
  let group = "Account";
  for (const e of extra) {
    if (e.section) group = e.section;
    items.push({ ...e, group });
  }
  let last = "";
  return items.map(({ group, ...i }) => {
    const out = { ...i, section: group !== last ? group : undefined };
    last = group;
    return out;
  });
}

export const ACCOUNT_ICON = <UserCog size={18} />;
