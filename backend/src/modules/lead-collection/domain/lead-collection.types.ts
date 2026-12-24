import type { Document, Types } from "../../../database/orm";
import type { LeadStatus, LeadUserRole } from "./lead-collection.constants";

export interface AuthenticatedLeadUser {
  id: string;
  /** The company this person works for: every read and write is limited to it. */
  companyId: string;
  name: string;
  phone: string;
  email: string;
  role: LeadUserRole;
  status: string;
  region: string;
  state: string;
  district: string;
  employeeCode?: string;
}

export interface LeadTokenPayload {
  sub: string;
  scope: "lead";
  role: LeadUserRole;
  tv: number;
}

export interface LeadUserRecord {
  _id: Types.ObjectId;
  companyId: string;
  name: string;
  phone: string;
  email: string;
  passwordHash?: string;
  role: LeadUserRole;
  status: string;
  region: string;
  state: string;
  district: string;
  employeeCode: string;
  notes: string;
  lastLoginAt: Date | null;
  tokenVersion: number;
  createdByAdminId: string;
  createdByAdminName: string;
}

export type LeadUserDocument = LeadUserRecord & Document<Types.ObjectId>;

export type LeadUserListRow = LeadUserRecord & { leadCount: number };

export interface LeadCoordinates {
  lat: number | null;
  lng: number | null;
}

/** A field agent's proof of finishing a lead: who, when, the GPS position and the photos taken there. */
export interface LeadCompletion {
  /** ISO time, set by the server. */
  completedAt: string;
  byId: string;
  byName: string;
  byCode: string;
  location: { lat: number; lng: number; accuracy: number | null };
  images: string[];
  note: string;
  /** The customer's review the lead was completed with (when reviews are required). */
  review?: { rating: number; comment: string; reviewedAt: string };
  /** That review was confirmed with an OTP. */
  otpVerified?: boolean;
}

/** The customer's own review of a field agent's visit (given on the link sent to the lead's phone). */
export interface LeadReview {
  requestedAt: string;
  requestedById: string;
  requestedByName: string;
  /** The phone the link was sent to, as saved on the lead then. */
  phone: string;
  /** The visit the review is about: when the agent came, and for how many minutes (null when they did not check in and out). */
  visitedAt: string;
  minutes: number | null;
  /** How many times the link was sent. */
  requests: number;
  /** 1 to 5; null until the customer reviews. */
  rating: number | null;
  comment: string;
  reviewedAt: string | null;
  /** Given in the customer app and confirmed with an OTP (on the web page the signed link is the proof). */
  otpVerified?: boolean;
}

/** A field agent's visit to a lead's shop: checked in on arrival, checked out when the update is done. */
export interface LeadVisit {
  checkedInAt: string;
  checkedOutAt: string | null;
  agentId: string;
  agentName: string;
  checkInLocation: { lat: number; lng: number; accuracy: number | null };
  checkOutLocation: { lat: number; lng: number; accuracy: number | null } | null;
  /** Straight-line metres from the shop's saved position at check-in (null when the lead has no position). */
  distanceFromShopM: number | null;
  /** When the customer's OTP for this visit was accepted; null until then. */
  otpVerifiedAt?: string | null;
}

export interface LeadRecord {
  _id: Types.ObjectId;
  companyId: string;
  name: string;
  location: {
    address: string;
    googleMapsUrl?: string;
    city: string;
    district: string;
    state: string;
    coordinates: LeadCoordinates;
  };
  geo?: { type: "Point"; coordinates: number[] };
  roomInventory: {
    totalRooms: number | null;
    roomPrice: number | null;
    onlineRooms: number | null;
    offlineRooms: number | null;
  };
  contact: { ownerName: string; phone: string };
  notes: string;
  agentNotes?: string;
  interest: string;
  meeting: { requested: boolean; time: string; mode: string };
  images: string[];
  status: LeadStatus;
  capturedBy: Types.ObjectId | null;
  capturedByName: string;
  capturedAt: Date;
  assignedAgentId?: Types.ObjectId | null;
  assignedAgentName?: string;
  assignedAgentCode?: string;
  fieldVerified?: boolean;
  fieldVerifiedAt?: Date | null;
  fieldVerifiedByName?: string;
  fieldVerifiedById?: Types.ObjectId | null;
  lastUpdatedByName?: string;
  lastUpdatedByRole?: string;
  completion?: LeadCompletion | null;
  /** The customer's review of the agent's visit; null until it is asked for. */
  review?: LeadReview | null;
  /** The agent's latest visit to the shop; null until the first check-in. */
  visit?: LeadVisit | null;
  documentChecklist?: any;
  documentCategory?: string;
  docVerificationStatus?: string;
  documentVerified?: boolean;
  docVerifiedAt?: Date | null;
  docVerifiedByName?: string;
  docVerifiedById?: Types.ObjectId | null;
  docVerificationNotes?: string;
  reviewedByAdminId: string;
  reviewedByAdminName: string;
  reviewedAt: Date | null;
  reviewNote: string;
  createdAt?: Date;
  updatedAt?: Date;
}

export type LeadDocument = LeadRecord & Document<Types.ObjectId>;
