
export const LEAD_CONNECTION = "leadCollection";

export const LEAD_USER_MODEL = "LeadCollectionUser";
export const LEAD_MODEL = "LeadCollectionLead";
export const LEAD_REGION_MODEL = "LeadCollectionRegion";
export const LEAD_ATTENDANCE_MODEL = "LeadCollectionAttendance";
export const LEAD_LOCATION_PING_MODEL = "LeadCollectionLocationPing";

export const LEAD_USER_COLLECTION = "lead_users";
export const LEAD_COLLECTION_NAME = "leads";
export const LEAD_REGION_COLLECTION = "lead_regions";
export const LEAD_ATTENDANCE_COLLECTION = "lead_attendances";
export const LEAD_LOCATION_PING_COLLECTION = "lead_location_pings";

export const LEAD_USER_ROLES = [
  "field_agent",
  "field_supervisor",
  "lead_executive",
  "document_verifier",
] as const;
export type LeadUserRole = (typeof LEAD_USER_ROLES)[number];

/**
 * Lead users who may assign a lead to a field agent (only agents of their own
 * district). The Super Admin may assign any field agent.
 */
export const LEAD_ASSIGNER_ROLES: readonly LeadUserRole[] = ["lead_executive", "field_supervisor"];

export const LEAD_USER_STATUSES = ["active", "suspended"] as const;

export const LEAD_STATUSES = [
  "pending",
  "approved",
  "rejected",
  "converted",
] as const;
export type LeadStatus = (typeof LEAD_STATUSES)[number];

export const LEAD_INTERESTS = [
  "Interested",
  "Not Interested",
  "Follow-up Required",
] as const;

export const LEAD_MEETING_MODES = ["Call", "In-person"] as const;

/** Address fields an HR login's office area is matched against (see common/auth/location-scope). */
export const LEAD_LOCATION_FIELDS = ["location.address", "location.city", "location.district"];
export const AGENT_LOCATION_FIELDS = ["district", "region"];

export const DEFAULT_LEAD_REGIONS = [
  { state: "Uttar Pradesh", district: "Mathura" },
  { state: "Uttar Pradesh", district: "Vrindavan" },
  { state: "Uttarakhand", district: "Dehradun" },
  { state: "Uttarakhand", district: "Haridwar" },
] as const;

/**
 * GPS quality gates. A phone reports its own accuracy radius in metres, and a
 * fix worse than this is a cell-tower or wifi estimate rather than a satellite
 * one - plotting it would draw a route through streets the agent never walked.
 */
export const LEAD_TRACKING = {
  /**
   * Fixes less certain than this are discarded outright. A satellite fix on a
   * phone set to high accuracy is 3-20 m; 50+ m is a wifi or cell-tower guess,
   * and those wander hundreds of metres (each one used to add a phantom leg).
   */
  maxAccuracyMetres: 50,
  /**
   * Below this, two fixes are the same place: GPS jitter, not movement. The
   * real threshold is the larger of this and the two fixes' own accuracy
   * radius: two readings 30 m apart with 30 m accuracy may be the same spot.
   */
  minMovementMetres: 10,
  /**
   * A spike: a fix that jumps away and the next one comes straight back, i.e.
   * both legs at least `spikeMinLegMetres` and together more than
   * `spikeDetourRatio` times the direct distance, within `spikeWindowMinutes`.
   * Driving (even a sharp turn) never looks like that at a 30 s fix interval;
   * a bad fix does, and used to count its distance twice (there and back).
   */
  spikeMinLegMetres: 250,
  spikeDetourRatio: 5,
  /** The same, for a fix less accurate than the fixes either side of it. */
  spikeDetourRatioWhenInaccurate: 2,
  spikeWindowMinutes: 10,
  /**
   * Standing still, one fix this often is still kept (as zero distance), so a
   * stay is recorded as points and the agent's last-seen time stays current.
   */
  stillFixMinutes: 2,
  /** Faster than this between two fixes is a bad fix, not a journey. */
  maxSpeedKmph: 150,
  /** Staying inside this radius for the dwell minutes below is a stop. */
  stopRadiusMetres: 120,
  /** How long an agent must linger before it counts as a visited location. */
  stopMinutes: 5,
  /**
   * A silence of at least `stopMinutes` between two fixes this close together
   * is a stay where the first one was taken: until `stillFixMinutes` existed,
   * a phone standing still left no points at all, only a gap. Farther apart,
   * where the agent was in between is unknown.
   */
  silentStayMetres: 300,
  /** A gap longer than this breaks the timeline rather than drawing a line. */
  maxGapMinutes: 45,
  /** Points accepted in one batch upload. */
  maxBatchSize: 100,
  /** How long raw points are retained before the TTL sweep deletes them. */
  retentionDays: 180,
} as const;

/**
 * When the current distance rules (accuracy-aware jitter, spike removal, 50 m
 * accuracy cap) took effect. A shift total saved before this is measured again
 * from its points (while they are kept), so old inflated totals correct themselves.
 */
export const DISTANCE_RULES_SINCE = new Date("2026-12-08T00:00:00.000Z");

/**
 * Notes on the attendance row that signing in opens. Rows from before
 * 2026-11-05 with these notes carry the district centre as their check-in
 * point, not a fix from the phone, so that point is not where the shift began.
 */
export const LOGIN_CHECK_IN_NOTES = [
  "Shift login check-in",
  "Initial shift login attendance",
] as const;
