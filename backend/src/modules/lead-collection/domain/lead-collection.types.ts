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
