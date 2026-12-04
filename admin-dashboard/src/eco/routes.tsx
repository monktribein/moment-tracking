import { lazy, type ComponentType, type ReactElement, type ReactNode } from "react";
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
  Package,
  PhoneCall,
  Receipt,
  ScrollText,
  Store,
  Trophy,
  UserCog,
  Users,
  Wallet,
  Wrench,
} from "lucide-react";
import type { NavItem } from "../components/Layout";
import { can, hasMod, homeFor, type Viewer } from "./access";
import { reportKindsFor } from "./reportKinds";
import { PHARMA_MODULES, type Industry, type ModuleKey } from "../modules";
// Pages load on first use, so the field-tracking screens and the portal stay small.
const page = <T,>(load: () => Promise<T>, name: keyof T) => lazy(() => load().then((m) => ({ default: m[name] as unknown as ComponentType })));
const EcoDashboard = page(() => import("../pages/admin/EcoDashboard"), "default");
const Employees = page(() => import("../pages/admin/Employees"), "default");
const Products = page(() => import("../pages/admin/Products"), "default");
const Distributors = page(() => import("../pages/admin/Distributors"), "default");
const DistributorDetail = page(() => import("../pages/admin/DistributorDetail"), "default");
const PurchaseRequests = page(() => import("../pages/admin/PurchaseRequests"), "default");
const PurchaseCreate = page(() => import("../pages/admin/PurchaseRequests"), "PurchaseCreate");
const PurchaseRequestDetail = page(() => import("../pages/admin/PurchaseRequestDetail"), "default");
const PaymentQueue = page(() => import("../pages/admin/PaymentQueue"), "default");
const AuditLogs = page(() => import("../pages/admin/AuditLogs"), "default");
const Visits = page(() => import("../pages/sales/Visits"), "default");
const VisitDetail = page(() => import("../pages/sales/VisitDetail"), "default");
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
const SupportHome = page(() => import("../pages/support/SupportHome"), "SupportHome");
const hr = () => import("../pages/hr/Hr");
const Expenses = page(hr, "Expenses");
const HrAttendance = page(hr, "HrAttendance");
const HrHome = page(() => import("../pages/hr/HrHome"), "HrHome");
const LiveTracking = page(() => import("../pages/hr/LiveTracking"), "LiveTracking");
const Leaves = page(hr, "Leaves");
const Payroll = page(hr, "Payroll");
const Reports = page(() => import("../pages/reports/Reports"), "default");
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
  /** Only companies of this industry (the page is hidden from the other). */
  industry?: Industry;
  /** The company must have ANY ONE of these modules on (the admin too). */
  modules?: ModuleKey[];
  nav?: { label: string; icon: ReactNode; section: string; end?: boolean };
}

const SECTION = { home: "Eco Sor", pharmaHome: "Home", field: "Field work", crm: "Doctors & trade", sales: "Sales", orders: "Orders & payments", service: "Service", hr: "HR", admin: "Administration" };

/** Every Eco Sor page with who may open it. The sidebar and the route guards are both built from this. */
export const ECO_ROUTES: EcoRoute[] = [
  { path: "/eco", element: <EcoDashboard />, industry: "marketing", roles: ["admin"], nav: { label: "Dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.home } },
  { path: "/sales", element: <SalesManagerHome />, modules: ["sales"], roles: ["sales_manager"], nav: { label: "Sales dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.home, end: true } },
  { path: "/support", element: <SupportHome />, modules: ["service"], perms: ["complaints.assign"], nav: { label: "Service dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.home } },
  { path: "/hr", element: <HrHome />, modules: ["hr"], roles: ["hr"], nav: { label: "HR dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.home, end: true } },

  // Pharma edition
  { path: "/pharma", element: <PharmaDashboard />, industry: "pharma", modules: PHARMA_MODULES, perms: ["dashboard.view"], roles: ["nsm", "zsm", "rsm", "asm", "mr"], nav: { label: "Dashboard", icon: <LayoutDashboard size={18} />, section: SECTION.pharmaHome, end: true } },
  { path: "/pharma/visits", element: <PharmaVisits />, industry: "pharma", modules: ["pharma_visits"], perms: ["pharma_visits.view"], nav: { label: "Visits", icon: <MapPin size={18} />, section: SECTION.field } },
  { path: "/pharma/dcr", element: <DcrPage />, industry: "pharma", modules: ["pharma_dcr"], perms: ["dcr.submit", "dcr.approve"], nav: { label: "Daily Call Reports", icon: <ClipboardCheck size={18} />, section: SECTION.field } },
  { path: "/pharma/tour-plans", element: <TourPlans />, industry: "pharma", modules: ["pharma_tour_plans"], perms: ["tour_plans.submit", "tour_plans.approve"], nav: { label: "Tour plans", icon: <CalendarRange size={18} />, section: SECTION.field } },
  { path: "/pharma/doctors", element: <Doctors />, industry: "pharma", modules: ["pharma_doctors"], perms: ["doctors.view"], nav: { label: "Doctors", icon: <Stethoscope size={18} />, section: SECTION.crm } },
  { path: "/pharma/chemists", element: <Chemists />, industry: "pharma", modules: ["pharma_trade"], perms: ["chemists.view"], nav: { label: "Chemists", icon: <Pill size={18} />, section: SECTION.crm } },
  { path: "/pharma/stockists", element: <Stockists />, industry: "pharma", modules: ["pharma_trade"], perms: ["stockists.view"], nav: { label: "Stockists", icon: <Warehouse size={18} />, section: SECTION.crm } },
  { path: "/pharma/products", element: <PharmaProducts />, industry: "pharma", modules: ["pharma_products"], perms: ["products.view", "pharma_products.manage"], nav: { label: "Products", icon: <FlaskConical size={18} />, section: SECTION.crm } },

  { path: "/sales/my-distributors", element: <MyDistributors />, modules: ["sales"], roles: ["tele_sales", "field_sales"], nav: { label: "My distributors", icon: <Store size={18} />, section: SECTION.sales } },
  { path: "/sales/visits", element: <Visits />, modules: ["sales"], perms: ["visits.view"], nav: { label: "Visits", icon: <CalendarCheck size={18} />, section: SECTION.sales } },
  { path: "/sales/visits/:id", element: <VisitDetail />, modules: ["sales"], perms: ["visits.view"] },
  { path: "/sales/followups", element: <Followups />, modules: ["sales"], perms: ["followups.manage"], nav: { label: "Follow-ups", icon: <ListChecks size={18} />, section: SECTION.sales } },
  { path: "/sales/calls", element: <CallLogs />, modules: ["sales"], perms: ["calls.log"], nav: { label: "Call log", icon: <PhoneCall size={18} />, section: SECTION.sales } },
  { path: "/sales/team", element: <TeamPage />, modules: ["sales"], perms: ["visits.assign"], nav: { label: "Team performance", icon: <Trophy size={18} />, section: SECTION.sales } },
  { path: "/distributors", element: <Distributors />, modules: ["sales", "orders"], perms: ["distributors.manage"], nav: { label: "Distributors", icon: <Store size={18} />, section: SECTION.sales } },
  { path: "/distributors/:id", element: <DistributorDetail />, modules: ["sales", "orders"], perms: ["distributors.view", "distributors.manage"] },

  { path: "/purchase-requests", element: <PurchaseRequests />, modules: ["orders"], perms: ["purchases.view"], nav: { label: "Purchase requests", icon: <ClipboardList size={18} />, section: SECTION.orders } },
  { path: "/purchase-requests/new", element: <PurchaseCreate />, modules: ["orders"], perms: ["purchases.create"] },
  { path: "/purchase-requests/:id", element: <PurchaseRequestDetail />, modules: ["orders"], perms: ["purchases.view"] },
  { path: "/payments", element: <PaymentQueue />, modules: ["orders"], perms: ["payments.verify"], nav: { label: "Payment verification", icon: <CreditCard size={18} />, section: SECTION.orders } },
  { path: "/products", element: <Products />, modules: ["orders"], perms: ["products.manage"], nav: { label: "Products", icon: <Package size={18} />, section: SECTION.orders } },

  { path: "/complaints", element: <Complaints />, modules: ["service"], perms: ["complaints.assign"], nav: { label: "Complaints", icon: <Wrench size={18} />, section: SECTION.service } },
  { path: "/complaints/:id", element: <ComplaintDetail />, modules: ["service"], perms: ["complaints.view"] },

  { path: "/hr/attendance", element: <HrAttendance />, modules: ["hr"], perms: ["attendance.view"], nav: { label: "Attendance", icon: <CalendarDays size={18} />, section: SECTION.hr } },
  { path: "/hr/live", element: <LiveTracking />, modules: ["hr"], perms: ["attendance.view"], nav: { label: "Live tracking", icon: <MapPin size={18} />, section: SECTION.hr } },
  { path: "/hr/expenses", element: <Expenses />, modules: ["hr"], perms: ["expenses.approve"], nav: { label: "Expenses", icon: <Receipt size={18} />, section: SECTION.hr } },
  { path: "/hr/leaves", element: <Leaves />, modules: ["hr"], perms: ["leaves.approve", "holidays.manage"], nav: { label: "Leave & holidays", icon: <FileClock size={18} />, section: SECTION.hr } },
  { path: "/hr/payroll", element: <Payroll />, modules: ["hr"], perms: ["payroll.manage"], nav: { label: "Payroll", icon: <Wallet size={18} />, section: SECTION.hr } },

  { path: "/employees", element: <Employees />, perms: ["employees.manage"], nav: { label: "Employees", icon: <Users size={18} />, section: SECTION.admin } },
  { path: "/reports/:kind", element: <Reports />, perms: ["reports.view"] },
  { path: "/audit-logs", element: <AuditLogs />, roles: ["admin"], nav: { label: "Audit log", icon: <ScrollText size={18} />, section: SECTION.admin } },
];

export const allowed = (v: Viewer, r: Pick<EcoRoute, "perms" | "roles" | "modules" | "industry">): boolean =>
  (!r.industry || r.industry === v.industry) &&
  (!r.modules || hasMod(v, ...r.modules)) && (!r.roles || v.role === "admin" || r.roles.includes(v.role)) && (!r.perms || can(v, ...r.perms));

/** Where this viewer lands: their role's home, or the first page they may open when its module is off. */
export function landingFor(v: Viewer): string {
  const home = homeFor(v.role, v.industry);
  const route = ECO_ROUTES.find((r) => r.path === home);
  if (!route || allowed(v, route)) return home;
  return ECO_ROUTES.find((r) => r.nav && allowed(v, r))?.path ?? "/my-account";
}

/** Sidebar for this viewer: only pages they may open, grouped by section. */
export function ecoNav(v: Viewer, extra: NavItem[] = []): NavItem[] {
  const items: (NavItem & { group: string })[] = ECO_ROUTES.filter((r) => r.nav && allowed(v, r)).map((r) => ({ to: r.path, label: r.nav!.label, icon: r.nav!.icon, end: r.nav!.end, group: r.nav!.section === SECTION.home && v.industry === "pharma" ? SECTION.pharmaHome : r.nav!.section }));
  const report = reportKindsFor(v)[0];
  if (report && can(v, "reports.view")) {
    const at = items.findIndex((i) => i.group === SECTION.admin);
    items.splice(at < 0 ? items.length : at, 0, { to: `/reports/${report.kind}`, label: "Reports", icon: <BarChart3 size={18} />, group: SECTION.admin });
  }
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
