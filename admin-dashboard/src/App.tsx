import { Suspense, useEffect } from "react";
import { Navigate, Route, Routes, useLocation } from "react-router-dom";
import {
  BarChart3,
  Building2,
  CalendarCheck,
  ClipboardList,
  LayoutDashboard,
  Map as MapIcon,
  MapPin,
  UserCog,
  Users,
} from "lucide-react";
import { getSession } from "./api";
import { useAuth } from "./auth";
import { COMPANY_DOMAIN, applyDocumentBrand, domainBrand, rememberBrand, storedBrand } from "./brand";
import { Layout, type NavItem } from "./components/Layout";
import { CompanySwitcher } from "./components/CompanySwitcher";
import { FrameSkeleton, Unreachable, rememberFrame } from "./components/FrameSkeleton";
import { WeeklyReportPopup } from "./components/WeeklyReportPopup";
import { Spinner } from "./components/ui";
import { lazyPage } from "./lazyPage";
import { place, roleLabel } from "./format";
import Login from "./pages/Login";
import { ACCOUNT_ICON, ECO_ROUTES, allowed, ecoNav, landingFor } from "./eco/routes";
import { ROLE_NAMES, SUPER_ADMIN_VIEWER, hasMod, viewerFromEco, type Viewer } from "./eco/access";
import { ModuleOff, NoAccess } from "./eco/ui";
import type { EcoUser } from "./eco/api";
import type { StaffUser } from "./types";

// Only the sign-in page is in the first download. Every other page loads when it is opened.
const Overview = lazyPage(() => import("./pages/admin/Overview"), "default");
const Leads = lazyPage(() => import("./pages/admin/Leads"), "default");
const StaffPage = lazyPage(() => import("./pages/admin/Staff"), "default");
const Attendance = lazyPage(() => import("./pages/admin/Attendance"), "default");
const Tracking = lazyPage(() => import("./pages/admin/Tracking"), "default");
const Regions = lazyPage(() => import("./pages/admin/Regions"), "default");
const FieldReports = lazyPage(() => import("./pages/admin/FieldReports"), "default");
const Account = lazyPage(() => import("./pages/admin/Account"), "default");
const MyLeads = lazyPage<typeof import("./pages/staff/MyLeads"), { user: StaffUser }>(() => import("./pages/staff/MyLeads"), "default");
const FieldAgents = lazyPage<typeof import("./pages/staff/FieldAgents"), { user: StaffUser }>(() => import("./pages/staff/FieldAgents"), "default");
const Companies = lazyPage(() => import("./pages/platform/Companies"), "default");
const EcoAccount = lazyPage<typeof import("./pages/EcoAccount"), { user: EcoUser }>(() => import("./pages/EcoAccount"), "default");
const Portal = lazyPage<typeof import("./pages/portal/Portal"), { user: EcoUser }>(() => import("./pages/portal/Portal"), "default");
const passwordReset = () => import("./pages/PasswordReset");
const ForgotPassword = lazyPage(passwordReset, "ForgotPassword");
const ResetPassword = lazyPage(passwordReset, "ResetPassword");
const DeleteAccount = lazyPage(() => import("./pages/DeleteAccount"), "default");
const RateService = lazyPage(() => import("./pages/RateService"), "default");
const ReviewVisit = lazyPage(() => import("./pages/ReviewVisit"), "default");

const ADMIN_NAV: NavItem[] = [
  { to: "/", label: "Overview", icon: <LayoutDashboard size={18} />, end: true, preload: Overview.preload },
  { to: "/leads", label: "Leads", icon: <ClipboardList size={18} />, preload: Leads.preload },
  { to: "/staff", label: "Staff", icon: <Users size={18} />, preload: StaffPage.preload },
  { to: "/attendance", label: "Attendance", icon: <CalendarCheck size={18} />, preload: Attendance.preload },
  { to: "/tracking", label: "Live tracking", icon: <MapPin size={18} />, preload: Tracking.preload },
  { to: "/regions", label: "Regions", icon: <MapIcon size={18} />, preload: Regions.preload },
  { to: "/field-reports", label: "Reports", icon: <BarChart3 size={18} />, preload: FieldReports.preload },
  { to: "/account", label: "My account", icon: <UserCog size={18} />, preload: Account.preload },
];

/** The platform owner: companies and their Super Admins only, no company's data. */
const PLATFORM_NAV: NavItem[] = [
  { to: "/", label: "Companies", icon: <Building2 size={18} />, end: true, preload: Companies.preload },
  { to: "/account", label: "My account", icon: <UserCog size={18} />, preload: Account.preload },
];

const STAFF_NAV: NavItem[] = [
  { to: "/", label: "My leads", icon: <ClipboardList size={18} />, end: true, preload: MyLeads.preload },
  { to: "/agents", label: "Field agents", icon: <Users size={18} />, preload: FieldAgents.preload },
];

/** Every Eco Sor route; pages the viewer may not open show "no access" (or "module switched off") instead. */
const ecoRoutes = (viewer: Viewer) =>
  ECO_ROUTES.map((r) => (
    <Route
      key={r.path}
      path={r.path}
      element={
        allowed(viewer, r) ? (
          r.element
        ) : r.modules && !hasMod(viewer, ...r.modules) ? (
          <ModuleOff modules={r.modules} />
        ) : (
          <NoAccess />
        )
      }
    />
  ));

/** The whole screen while a page outside the dashboard's frame loads its code. */
const OpeningPage = () => (
  <div className="fullscreen-center">
    <Spinner />
  </div>
);

export default function App() {
  const { state, signOut, retry } = useAuth();
  const { pathname } = useLocation();

  // Once per session: the server forgets a person's browsers when they sign out or change their password.
  // (The Firebase library is large, so it loads only where browser notifications are set up.)
  const session = getSession()?.id;
  useEffect(() => {
    const pushUser = state.status === "eco" || (state.status === "admin" && state.admin.role !== "platform_owner");
    if (pushUser && import.meta.env.VITE_FIREBASE_API_KEY) void import("./eco/webPush").then((m) => m.initWebPush()).catch(() => undefined);
  }, [state.status, session]);

  // On a company's own domain only that company's accounts may stay signed in (not the platform
  // owner, not another company's people). Lead staff carry no company and are let through.
  useEffect(() => {
    if (!COMPANY_DOMAIN || (state.status !== "eco" && state.status !== "admin")) return;
    const companyId = state.status === "eco" ? state.user.company?.id : state.admin.company?.id;
    let live = true;
    domainBrand().then((owner) => {
      if (live && owner && owner.id !== companyId) signOut(`This account does not belong to ${owner.name}.`);
    });
    return () => {
      live = false;
    };
  }, [state, signOut]);

  // White label: a company's people see its name and logo (sidebar, tab title, the sign-in page
  // after logout); the platform owner sees the platform's. Lead staff keep the remembered brand.
  useEffect(() => {
    if (state.status === "eco") rememberBrand(state.user.company);
    else if (state.status === "admin") rememberBrand(state.admin.company);
    if (state.status === "eco" || state.status === "admin" || state.status === "staff") {
      applyDocumentBrand(storedBrand());
      rememberFrame(state.status === "eco" && state.user.role === "distributor");
    }
  }, [state]);

  // The links customers get on WhatsApp: the same page whether or not someone is signed in here.
  // And the page where a customer deletes their account (Google Play asks for its address).
  if (/^\/((rate|lead-review)\/[^/]+|delete-account)\/?$/.test(pathname))
    return (
      <Suspense fallback={<OpeningPage />}>
        <Routes>
          <Route path="/delete-account" element={<DeleteAccount />} />
          <Route path="/rate/:token" element={<RateService />} />
          <Route path="/lead-review/:token" element={<ReviewVisit />} />
        </Routes>
      </Suspense>
    );

  if (state.status === "loading") return <FrameSkeleton />;
  if (state.status === "unreachable") return <Unreachable error={state.error} onRetry={retry} onSignOut={() => signOut()} />;

  if (state.status === "signedOut")
    return (
      <Suspense fallback={<OpeningPage />}>
        <Routes>
          <Route path="/forgot-password" element={<ForgotPassword />} />
          <Route path="/reset-password" element={<ResetPassword />} />
          <Route path="*" element={<Login message={state.message} />} />
        </Routes>
      </Suspense>
    );

  if (state.status === "eco" && state.user.role === "distributor")
    return (
      <Suspense fallback={<FrameSkeleton />}>
        <Portal user={state.user} />
      </Suspense>
    );

  if (state.status === "eco") {
    const user = state.user;
    const viewer = viewerFromEco(user);
    const home = landingFor(viewer);
    return (
      <Layout notifications company={user.company} nav={ecoNav(viewer, [{ to: "/my-account", label: "My account", icon: ACCOUNT_ICON, section: "Account" }])} userName={user.name} userLine={`${ROLE_NAMES[user.role] ?? user.roleName ?? user.role}${user.company ? ` · ${user.company.name}` : ""}`}>
        <Routes>
          {ecoRoutes(viewer)}
          <Route path="/my-account" element={<EcoAccount user={user} />} />
          <Route path="/" element={<Navigate to={home} replace />} />
          <Route path="*" element={<Navigate to={home} replace />} />
        </Routes>
      </Layout>
    );
  }

  if (state.status === "admin" && state.admin.role === "platform_owner")
    return (
      <Layout company={null} nav={PLATFORM_NAV} userName={state.admin.name || state.admin.email} userLine="Platform Owner">
        <Routes>
          <Route path="/" element={<Companies />} />
          <Route path="/account" element={<Account />} />
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </Layout>
    );

  if (state.status === "admin") {
    const viewer = SUPER_ADMIN_VIEWER(state.admin.name, state.admin.company?.modules, state.admin.company?.industry);
    // Field tracking (the lead pages) is a module too: when the platform owner switches it off (or the
    // company is a pharma one, which never has it), its pages go.
    const fieldTracking = hasMod(viewer, "field_tracking");
    const fieldNav = ADMIN_NAV.filter((n) => fieldTracking || n.to === "/account");
    return (
      <Layout
        notifications
        company={state.admin.company}
        companySwitcher={<CompanySwitcher admin={state.admin} />}
        // The company Super Admin runs both: Eco Sor operations and the existing field tracking pages.
        nav={ecoNav(viewer, fieldNav.map((n, i) => ({ ...n, section: n.to === "/account" ? "Account" : i === 0 ? "Field tracking" : undefined })))}
        userName={state.admin.name || state.admin.email}
        userLine={state.admin.company ? `Super Admin · ${state.admin.company.name}` : "Super Admin"}
      >
        <WeeklyReportPopup />
        <Routes>
          {fieldTracking ? (
            <>
              <Route path="/" element={<Overview />} />
              <Route path="/leads" element={<Leads />} />
              <Route path="/staff" element={<StaffPage />} />
              <Route path="/attendance" element={<Attendance />} />
              <Route path="/tracking" element={<Tracking />} />
              <Route path="/regions" element={<Regions />} />
              <Route path="/field-reports" element={<FieldReports />} />
            </>
          ) : (
            <Route path="/" element={<Navigate to={landingFor(viewer)} replace />} />
          )}
          <Route path="/account" element={<Account />} />
          {ecoRoutes(viewer)}
          <Route path="*" element={<Navigate to="/" replace />} />
        </Routes>
      </Layout>
    );
  }

  const user = state.user;
  return (
    <Layout nav={STAFF_NAV} userName={user.name} userLine={`${roleLabel(user.role)} · ${place(user)}`}>
      <Routes>
        <Route path="/" element={<MyLeads user={user} />} />
        <Route path="/agents" element={<FieldAgents user={user} />} />
        <Route path="*" element={<Navigate to="/" replace />} />
      </Routes>
    </Layout>
  );
}
