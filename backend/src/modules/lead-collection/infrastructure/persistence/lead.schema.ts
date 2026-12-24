import { Schema, SchemaTypes } from "../../../../database/orm";
import {
  LEAD_COLLECTION_NAME,
  LEAD_INTERESTS,
  LEAD_MEETING_MODES,
  LEAD_STATUSES,
} from "../../domain/lead-collection.constants";

export const LeadSchema = new Schema(
  {
    /** The company whose staff captured or own this lead (companies._id). */
    companyId: { type: String, required: true, immutable: true },
    name: { type: String, required: true, trim: true, index: true },

    location: {
      address: { type: String, trim: true, default: "" },
      googleMapsUrl: { type: String, trim: true, default: "" },
      city: { type: String, trim: true, default: "", index: true },
      district: { type: String, trim: true, default: "", index: true },
      state: { type: String, trim: true, default: "" },
      coordinates: {
        lat: { type: Number, default: null },
        lng: { type: Number, default: null },
      },
    },

    geo: {
      type: {
        type: String,
        enum: ["Point"],
      },
      coordinates: { type: [Number] },
    },

    roomInventory: {
      totalRooms: { type: Number, default: null },
      roomPrice: { type: Number, default: null },
      onlineRooms: { type: Number, default: null },
      offlineRooms: { type: Number, default: null },
    },

    contact: {
      ownerName: { type: String, trim: true, default: "" },
      phone: { type: String, trim: true, default: "" },
    },

    notes: { type: String, trim: true, default: "" },
    agentNotes: { type: String, trim: true, default: "" },
    interest: {
      type: String,
      enum: LEAD_INTERESTS,
      default: "Interested",
      index: true,
    },

    meeting: {
      requested: { type: Boolean, default: false },
      time: { type: String, trim: true, default: "" },
      mode: { type: String, enum: [...LEAD_MEETING_MODES, ""], default: "" },
    },

    images: { type: [String], default: [] },

    status: {
      type: String,
      enum: LEAD_STATUSES,
      default: "pending",
      index: true,
    },

    capturedBy: {
      type: SchemaTypes.ObjectId,
      ref: "LeadCollectionUser",
      default: null,
      index: true,
    },
    capturedByName: { type: String, default: "" },
    capturedAt: { type: Date, default: Date.now },

    assignedAgentId: {
      type: SchemaTypes.ObjectId,
      ref: "LeadCollectionUser",
      default: null,
      index: true,
    },
    assignedAgentName: { type: String, default: "" },
    assignedAgentCode: { type: String, default: "" },
    // Field Agent Verification & Updates
    fieldVerified: { type: Boolean, default: false, index: true },
    fieldVerifiedAt: { type: Date, default: null },
    fieldVerifiedByName: { type: String, default: "" },
    fieldVerifiedById: {
      type: SchemaTypes.ObjectId,
      ref: "LeadCollectionUser",
      default: null,
    },
    lastUpdatedByName: { type: String, default: "" },
    lastUpdatedByRole: { type: String, default: "" },
    // The field agent's proof that the work is done (LeadCompletion): who, when, where, photos. Null until then.
    completion: { type: SchemaTypes.Mixed, default: null },
    // The customer's review of the visit (LeadReview): asked for by the agent, given by the customer on a link. Null until asked.
    review: { type: SchemaTypes.Mixed, default: null },
    // The agent's latest visit to the shop (LeadVisit): when they checked in and out, and where. Null until the first check-in.
    visit: { type: SchemaTypes.Mixed, default: null },

    // Document Checklist & Verification
    documentChecklist: { type: SchemaTypes.Mixed, default: null },
    documentCategory: { type: String, default: "" },
    docVerificationStatus: { type: String, default: "pending" },
    documentVerified: { type: Boolean, default: false },
    docVerifiedAt: { type: Date, default: null },
    docVerifiedByName: { type: String, default: "" },
    docVerifiedById: {
      type: SchemaTypes.ObjectId,
      ref: "LeadCollectionUser",
      default: null,
    },
    docVerificationNotes: { type: String, default: "" },

    // Review trail. Platform-user ids as plain strings — see lead-user.schema.
    reviewedByAdminId: { type: String, default: "" },
    reviewedByAdminName: { type: String, default: "" },
    reviewedAt: { type: Date, default: null },
    reviewNote: { type: String, trim: true, default: "" },
  },
  {
    timestamps: true,
    collection: LEAD_COLLECTION_NAME,
    optimisticConcurrency: true,
  },
);

LeadSchema.index({ status: 1, createdAt: -1 });
LeadSchema.index({ companyId: 1, createdAt: -1 });
LeadSchema.index({ capturedBy: 1, createdAt: -1 });
LeadSchema.index({ "meeting.requested": 1, createdAt: -1 });
LeadSchema.index({ "location.city": 1, status: 1 });
LeadSchema.index({ "location.district": 1, status: 1 });
// Sparse: leads captured without a GPS fix carry no `geo` at all.
LeadSchema.index({ geo: "2dsphere" }, { sparse: true });
