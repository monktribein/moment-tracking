/** Shapes returned by the Movement Tracking API (only the fields the dashboard uses). */
import type { Industry, ModuleKey } from "./modules";

export type StaffRole = "field_agent" | "field_supervisor" | "lead_executive" | "document_verifier";
export type StaffStatus = "active" | "suspended";
export type LeadStatus = "pending" | "approved" | "rejected" | "converted";
export type LeadInterest = "Interested" | "Not Interested" | "Follow-up Required";

export interface Paged<T> {
  items: T[];
  total: number;
  page: number;
  limit: number;
}

/** "platform_owner" creates companies and their Super Admins; "super_admin" runs one company. */
export type AdminRole = "platform_owner" | "super_admin";

export interface AdminProfile {
  id: string;
  name: string;
  email: string;
  role: AdminRole | string;
  status: string;
  /** The company a Super Admin runs; null for the platform owner. */
  companyId: string | null;
  /** `modules`: what the company may use (see modules.ts); missing from an older server = every module. */
  company: { id: string; name: string; status: string; modules?: string[]; industry?: Industry; logo?: string } | null;
  /** Every company this Super Admin may switch to (the session's `company` among them). Missing from an older server. */
  companies?: AdminCompanyChoice[];
  lastLoginAt: string | null;
  createdAt?: string;
}

/** One of the companies a Super Admin runs, for the company switcher. */
export interface AdminCompanyChoice {
  id: string;
  name: string;
  status: string;
  industry?: Industry;
  logo?: string;
}

export interface CompanyCounts {
  superAdmins: number;
  staff: number;
  activeStaff: number;
  leads: number;
}

/** A customer company, as the platform owner sees it (totals only, never its records). */
export interface Company {
  id: string;
  name: string;
  status: "active" | "suspended";
  contactPerson: string;
  contactEmail: string;
  contactPhone: string;
  notes: string;
  /** The modules the company may use; the platform owner switches the rest off. */
  modules: ModuleKey[];
  /** What the company does; fixed at creation. */
  industry?: Industry;
  /** The logo as a data: URL, or "" for none. */
  logo?: string;
  /** The web name: its own sign-in page is the dashboard address + /<slug>. Missing before migration 0016. */
  slug?: string;
  /** The company's own domain (e.g. indopride.com), "" for none. Missing before migration 0017. */
  customDomain?: string;
  createdByAdminName: string;
  createdAt?: string;
  updatedAt?: string;
  counts: CompanyCounts;
}

/** A company's Super Admin account. */
export interface CompanyAdmin {
  id: string;
  name: string;
  email: string;
  role: string;
  status: "active" | "suspended";
  /** Their own company (the one they were created for). */
  companyId: string;
  /** Every company they run: their own first, then the ones added later. Missing from an older server. */
  companyIds?: string[];
  lastLoginAt: string | null;
  createdAt?: string;
}

/** A Super Admin with the names of the companies they run (the "existing Super Admin" picker). */
export interface SuperAdminChoice extends CompanyAdmin {
  companies: { id: string; name: string }[];
}

export interface CompanyDetail extends Company {
  admins: CompanyAdmin[];
}

export interface AdminSession {
  token: string;
  expiresIn: string;
  admin: AdminProfile;
}

/** A signed-in lead user (lead executive, supervisor…), from /lead-collection/auth. */
export interface StaffUser {
  id: string;
  name: string;
  phone: string;
  email: string;
  role: StaffRole;
  status: string;
  region: string;
  state: string;
  district: string;
  employeeCode?: string;
}

export interface StaffSession {
  token: string;
  expiresIn: string;
  user: StaffUser;
}

export interface TrackingConsent {
  granted: boolean;
  grantedAt: string | null;
  revokedAt: string | null;
  deviceLabel: string;
}

/** A lead user account as the admin API lists it. */
export interface Staff {
  _id: string;
  name: string;
  phone: string;
  email: string;
  role: StaffRole;
  status: StaffStatus;
  region: string;
  state: string;
  district: string;
  employeeCode: string;
  notes: string;
  lastLoginAt: string | null;
  createdByAdminName: string;
  createdAt?: string;
  trackingConsent?: TrackingConsent;
  leadCount?: number;
}

export interface Region {
  state: string;
  district: string;
  source: "builtin" | "custom";
}

/** The field agent's proof of finishing a lead: when, where and the photos taken there. */
export interface LeadCompletion {
  completedAt: string;
  byId: string;
  byName: string;
  byCode: string;
  location: { lat: number; lng: number; accuracy: number | null };
  images: string[];
  note: string;
}

interface FixPoint {
  lat: number;
  lng: number;
  accuracy: number | null;
}

/** The field agent's last visit to the lead's shop. */
export interface LeadVisit {
  checkedInAt: string;
  checkedOutAt: string | null;
  agentId: string;
  agentName: string;
  checkInLocation: FixPoint;
  checkOutLocation: FixPoint | null;
  distanceFromShopM: number | null;
  /** When the customer's OTP was accepted during this visit. */
  otpVerifiedAt?: string | null;
}

/** The customer's review of a visit; no rating yet = asked, not answered. */
export interface LeadReview {
  requestedAt: string;
  requestedByName: string;
  phone: string;
  rating: number | null;
  comment: string;
  reviewedAt: string | null;
  /** true: given in the customer app and confirmed with an OTP. Otherwise through the link sent to the phone. */
  otpVerified?: boolean;
}

/** What the page behind a review link shows. */
export interface LeadReviewPage {
  shopName: string;
  agentName: string;
  visitedAt: string;
  done: boolean;
  rating: number | null;
  comment: string;
}

export interface Lead {
  _id: string;
  name: string;
  location: {
    address: string;
    googleMapsUrl?: string;
    city: string;
    district: string;
    state: string;
    coordinates: { lat: number | null; lng: number | null };
  };
  roomInventory: {
    totalRooms: number | null;
    roomPrice: number | null;
    onlineRooms: number | null;
    offlineRooms: number | null;
  };
  contact: { ownerName: string; phone: string };
  notes: string;
  agentNotes?: string;
  interest: LeadInterest;
  meeting: { requested: boolean; time: string; mode: string };
  images: string[];
  status: LeadStatus;
  capturedBy: string | null;
  capturedByName: string;
  capturedAt: string;
  assignedAgentId?: string | null;
  assignedAgentName?: string;
  assignedAgentCode?: string;
  fieldVerified?: boolean;
  fieldVerifiedAt?: string | null;
  fieldVerifiedByName?: string;
  lastUpdatedByName?: string;
  lastUpdatedByRole?: string;
  completion?: LeadCompletion | null;
  visit?: LeadVisit | null;
  review?: LeadReview | null;
  reviewedByAdminName: string;
  reviewedAt: string | null;
  reviewNote: string;
  createdAt?: string;
  updatedAt?: string;
}

export interface LeadStats {
  total: number;
  pending: number;
  approved: number;
  rejected: number;
  converted: number;
  interested: number;
  meetingsRequested: number;
  capturedLast7Days: number;
}

/** Body of POST / PUT on the lead routes. */
export interface SaveLead {
  name?: string;
  location?: {
    address?: string;
    googleMapsUrl?: string;
    city?: string;
    district?: string;
    state?: string;
    coordinates?: { lat?: number | null; lng?: number | null };
  };
  roomInventory?: {
    totalRooms?: number | null;
    roomPrice?: number | null;
    onlineRooms?: number | null;
    offlineRooms?: number | null;
  };
  contact?: { ownerName?: string; phone?: string };
  notes?: string;
  interest?: LeadInterest;
  meeting?: { requested?: boolean; time?: string; mode?: string };
  assignedAgentId?: string;
  status?: LeadStatus;
}

export interface Coords {
  lat: number | null;
  lng: number | null;
  accuracy?: number | null;
}

export interface AttendanceLog {
  _id: string;
  agentId: string;
  agentName: string;
  role: string;
  date: string;
  checkedIn: boolean;
  checkInTime: string | null;
  checkInCoords?: Coords;
  checkInAddress?: string;
  checkedOut: boolean;
  checkOutTime: string | null;
  checkOutCoords?: Coords;
  totalWorkingMinutes: number;
  status: string;
  notes?: string;
  distanceKm?: number | null;
}

export interface AttendanceSummary {
  summaryMap: Record<string, { daysPresent: number; totalHours: string; lastAttendanceDate: string }>;
  todayMap: Record<string, AttendanceLog>;
}

export interface AgentAttendance {
  summary?: { totalDistanceKm?: number; totalDaysPresent?: number; averageKmPerDay?: number };
  records: AttendanceLog[];
}

export interface LiveFix {
  agentId: string;
  agentName: string;
  lat: number;
  lng: number;
  recordedAt: string;
  minutesAgo: number;
}

export interface RoutePoint {
  lat: number;
  lng: number;
  recordedAt: string;
  accuracy?: number | null;
}

export interface TimelineLeg {
  kind: "move" | "stop" | "gap";
  km?: number;
  minutes?: number;
  startedAt: string;
  endedAt: string;
  from: { lat: number; lng: number };
  to: { lat: number; lng: number };
}

export interface TrackingDay {
  /** YYYY-MM-DD (the backend sends it; set by the dashboard for range views). */
  date?: string;
  totalKm: number;
  movingMinutes: number;
  idleMinutes: number;
  fixes: number;
  startedAt: string | null;
  endedAt: string | null;
  route: RoutePoint[];
  visited: { lat: number; lng: number; minutes: number; arrivedAt: string; leftAt: string }[];
  timeline: TimelineLeg[];
  latest?: (RoutePoint & { address?: string }) | null;
}

export interface TrackedDay {
  date: string;
  totalKm: number;
  firstAt: string;
  lastAt: string;
  fixes: number;
  /** The whole route, when it was asked for. */
  day?: TrackingDay;
}

export interface ShiftPoint extends Coords {
  at: string;
  address?: string;
}

export interface ShiftRoute {
  date: string;
  onDuty: boolean;
  shiftMinutes: number;
  checkIn: ShiftPoint;
  checkOut: ShiftPoint | null;
  summary: TrackingDay;
}
