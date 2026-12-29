import { withLocation, type LocationScope } from "../../../common/auth/location-scope";
import { LEAD_LOCATION_FIELDS } from "../domain/lead-collection.constants";
import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  HttpException,
  HttpStatus,
  Injectable,
  NotFoundException,
  Optional,
  ServiceUnavailableException,
} from "@nestjs/common";
import { InjectModel } from "../../../database/orm-nest";
import { tenDigits, WhatsAppService } from "../../notifications/application/whatsapp.service";
import { Types, type Model } from "../../../database/orm";
import { escapeRegex } from "../../../common/utils/escape-regex";
import { dayInIst } from "../../../common/eco/http";
import { AuditService } from "../../audit/application/audit.service";
import {
  LEAD_ASSIGNER_ROLES,
  LEAD_CONNECTION,
  LEAD_MODEL,
  LEAD_USER_MODEL,
} from "../domain/lead-collection.constants";
import type {
  AuthenticatedLeadUser,
  LeadCompletion,
  LeadDocument,
  LeadRecord,
  LeadReview,
  LeadUserDocument,
  LeadUserRecord,
} from "../domain/lead-collection.types";
import type {
  CompleteLeadDto,
  LeadDecisionDto,
  LeadQueryDto,
  LeadVisitDto,
  SaveLeadDto,
} from "../presentation/dtos/lead.dto";
import type { LeadAdminActor } from "./lead-users.service";
import { endVisit, startVisit, visitIsOpen, visitIsRunning, visitMinutes } from "../domain/lead-visit";
import { LEAD_OTP_VALID_HOURS, leadFeatures, type LeadFeatures, leadOtpRequired } from "./lead-features";
import { LeadOtpService } from "./lead-otp.service";
import {
  LEAD_REVIEW_MAX_REQUESTS,
  LEAD_REVIEW_RESEND_SECONDS,
  leadIdOfReviewToken,
  leadReviewRequired,
  leadReviewUrl,
} from "./lead-review";

export interface LeadListResult {
  items: LeadRecord[];
  total: number;
  page: number;
  limit: number;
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

export interface AgentLeadScope {
  capturedBy: string;
  role?: string;
  employeeCode?: string;
  state?: string;
  district?: string;
}

/** Who changed a lead's assignment: recorded as lastUpdatedByName / lastUpdatedByRole. */
export interface LeadAssigner {
  name: string;
  role: string;
}

interface LeadAssignment {
  assignedAgentId: Types.ObjectId | null;
  assignedAgentName: string;
  assignedAgentCode: string;
}

const sameDistrict = (a?: string, b?: string): boolean =>
  (a ?? "").trim().toLowerCase() === (b ?? "").trim().toLowerCase();

@Injectable()
export class LeadsService {
  constructor(
    @InjectModel(LEAD_MODEL, LEAD_CONNECTION)
    private readonly leads: Model<LeadDocument>,
    @InjectModel(LEAD_USER_MODEL, LEAD_CONNECTION)
    private readonly leadUsers: Model<LeadUserDocument>,
    @Optional() private readonly notifications?: WhatsAppService,
    @Optional() private readonly otps?: LeadOtpService,
    @Optional() private readonly audit?: AuditService,
  ) {}

  /** The steps of a visit this server can do right now, for the field app. */
  features(): LeadFeatures {
    return leadFeatures(this.notifications?.delivers ?? false);
  }

  /** Tells a field agent (in-app + push) that a lead is now theirs. Only on a real change of assignee. */
  private async notifyAssigned(companyId: string, lead: LeadRecord | null, previousAgentId: unknown, by?: string): Promise<void> {
    const agentId = lead?.assignedAgentId ? String(lead.assignedAgentId) : "";
    const previous = String(previousAgentId ?? "");
    if (!this.notifications || !lead || !agentId || agentId === previous) return;
    const place = [(lead as any).district, (lead as any).state].filter(Boolean).join(", ");
    await this.notifications.notify({
      companyId,
      userId: agentId,
      event: previous ? "lead_reassigned" : "lead_assigned",
      title: previous ? "Lead reassigned to you" : "New lead assigned",
      body: [lead.name, place, by ? `by ${by}` : null].filter(Boolean).join(" · "),
      entity: "lead",
      entityId: String((lead as any)._id ?? ""),
    });
  }

  /** Tells the field agent (in-app + push) what the company decided about their lead: who it is assigned to, otherwise who added it. */
  private async notifyDecision(companyId: string, lead: LeadRecord, note: string): Promise<void> {
    const agentId = String(lead.assignedAgentId ?? lead.capturedBy ?? "");
    const news = { approved: ["lead_approved", "Lead approved"], rejected: ["lead_rejected", "Lead rejected"], pending: ["lead_reopened", "Lead reopened: you can update it again"] } as const;
    if (!this.notifications || !agentId || !(lead.status in news)) return;
    const [event, title] = news[lead.status as keyof typeof news];
    await this.notifications.notify({ companyId, userId: agentId, event, title, body: [lead.name, note].filter(Boolean).join(" · "), entity: "lead", entityId: String(lead._id) });
  }

  /**
   * A lead that goes back to pending is open for its agent again, so it is no longer completed. The proof of
   * the finished visit (place, photos, note) is kept in the audit log first.
   */
  private async reopened(companyId: string, lead: LeadRecord, actor: { id?: string | null; role?: string }): Promise<{ completion: null }> {
    if (lead.completion)
      await this.audit?.log({ companyId, id: actor.id ?? null, role: actor.role ?? "super_admin" }, "lead.reopened", "lead", String(lead._id), { status: lead.status, completion: lead.completion }, { status: "pending", completion: null });
    return { completion: null };
  }

  /** Tells the company's Super Admins that a lead was added or finished. */
  private async notifyAdmins(companyId: string, lead: LeadRecord, event: "lead_created" | "lead_completed", by: string): Promise<void> {
    await this.notifications?.notifyAdmins(companyId, {
      event,
      title: event === "lead_created" ? "New lead created" : "Lead completed",
      body: `${lead.name} · by ${by}`,
      entity: "lead",
      entityId: String((lead as any)._id ?? ""),
    });
  }

  private objectId(id: string): Types.ObjectId {
    if (!Types.ObjectId.isValid(id))
      throw new BadRequestException("Invalid lead id");
    return new Types.ObjectId(id);
  }

  /** A company id the queries can trust. Every lead read or write is limited to one company. */
  private company(companyId: string): string {
    const id = String(companyId ?? "").trim();
    if (!id) throw new ForbiddenException("This account is not linked to a company");
    return id;
  }

  /** The filter for one lead of one company: another company's lead is "not found". */
  private one(companyId: string, id: string) {
    return { _id: this.objectId(id), companyId: this.company(companyId) };
  }

  static canAssign(role?: string): boolean {
    return LEAD_ASSIGNER_ROLES.some((r) => r === role);
  }

  /**
   * The assignment fields for a field agent, read from their account (a name or
   * code sent by the client is never trusted); an empty id unassigns.
   * `district`, when given, limits the choice to field agents of that district.
   */
  private async assignmentFor(
    companyId: string,
    agentId: string | null | undefined,
    district?: string,
  ): Promise<LeadAssignment> {
    if (!agentId) return { assignedAgentId: null, assignedAgentName: "", assignedAgentCode: "" };
    if (!Types.ObjectId.isValid(agentId))
      throw new BadRequestException("Invalid field agent id");
    // Only a field agent of the same company: another company's agent is treated as unknown.
    const agent = await this.leadUsers
      .findOne({ _id: new Types.ObjectId(agentId), companyId: this.company(companyId) })
      .lean<LeadUserRecord>();
    if (!agent || agent.role !== "field_agent")
      throw new BadRequestException("Choose a field agent to assign this lead to");
    if (agent.status !== "active")
      throw new BadRequestException("This field agent's account is suspended");
    if (district !== undefined && !sameDistrict(agent.district, district))
      throw new ForbiddenException("You can only assign field agents of your own district");
    return {
      assignedAgentId: agent._id,
      assignedAgentName: agent.name,
      assignedAgentCode: agent.employeeCode ?? "",
    };
  }

  private toDocument(
    dto: SaveLeadDto,
    jurisdiction?: { state: string; district: string },
    existing?: LeadRecord,
  ): Record<string, unknown> {
    const lat =
      dto.location?.coordinates?.lat !== undefined
        ? dto.location.coordinates.lat
        : (existing?.location?.coordinates?.lat ?? null);
    const lng =
      dto.location?.coordinates?.lng !== undefined
        ? dto.location.coordinates.lng
        : (existing?.location?.coordinates?.lng ?? null);
    const hasFix = typeof lat === "number" && typeof lng === "number";

    return {
      name: (dto.name ?? existing?.name ?? "").trim(),
      location: {
        address:
          dto.location?.address !== undefined
            ? dto.location.address.trim()
            : (existing?.location?.address ?? ""),
        googleMapsUrl:
          dto.location?.googleMapsUrl !== undefined
            ? dto.location.googleMapsUrl.trim()
            : (existing?.location?.googleMapsUrl ?? ""),
        city:
          dto.location?.city !== undefined
            ? dto.location.city.trim()
            : (existing?.location?.city ?? ""),
        district:
          jurisdiction?.district ??
          (dto.location?.district !== undefined
            ? dto.location.district.trim()
            : (existing?.location?.district ?? "")),
        state:
          jurisdiction?.state ??
          (dto.location?.state !== undefined
            ? dto.location.state.trim()
            : (existing?.location?.state ?? "")),
        coordinates: { lat, lng },
      },
      geo: hasFix ? { type: "Point", coordinates: [lng, lat] } : undefined,
      roomInventory: {
        totalRooms:
          dto.roomInventory?.totalRooms !== undefined
            ? dto.roomInventory.totalRooms
            : (existing?.roomInventory?.totalRooms ?? null),
        roomPrice:
          dto.roomInventory?.roomPrice !== undefined
            ? dto.roomInventory.roomPrice
            : (existing?.roomInventory?.roomPrice ?? null),
        onlineRooms:
          dto.roomInventory?.onlineRooms !== undefined
            ? dto.roomInventory.onlineRooms
            : (existing?.roomInventory?.onlineRooms ?? null),
        offlineRooms:
          dto.roomInventory?.offlineRooms !== undefined
            ? dto.roomInventory.offlineRooms
            : (existing?.roomInventory?.offlineRooms ?? null),
      },
      contact: {
        ownerName:
          dto.contact?.ownerName !== undefined
            ? dto.contact.ownerName.trim()
            : (existing?.contact?.ownerName ?? ""),
        phone:
          dto.contact?.phone !== undefined
            ? dto.contact.phone.trim()
            : (existing?.contact?.phone ?? ""),
      },
      notes: dto.notes !== undefined ? dto.notes.trim() : (existing?.notes ?? ""),
      agentNotes:
        dto.agentNotes !== undefined
          ? dto.agentNotes.trim()
          : (existing?.agentNotes ?? ""),
      interest: dto.interest ?? existing?.interest ?? "Interested",
      meeting: {
        requested:
          dto.meeting?.requested !== undefined
            ? dto.meeting.requested
            : (existing?.meeting?.requested ?? false),
        time:
          dto.meeting?.time !== undefined
            ? dto.meeting.time.trim()
            : (existing?.meeting?.time ?? ""),
        mode:
          dto.meeting?.mode !== undefined
            ? dto.meeting.mode
            : (existing?.meeting?.mode ?? ""),
      },
      images: dto.images ?? existing?.images ?? [],
      // assignedAgentId / Name / Code are set only through assignmentFor().
      documentChecklist:
        dto.documentChecklist !== undefined
          ? dto.documentChecklist
          : (existing?.documentChecklist ?? null),
      documentCategory:
        dto.documentCategory !== undefined
          ? dto.documentCategory
          : (existing?.documentCategory ?? ""),
      docVerificationStatus:
        dto.docVerificationStatus !== undefined
          ? dto.docVerificationStatus
          : (existing?.docVerificationStatus ?? "pending"),
      documentVerified:
        dto.documentVerified !== undefined
          ? dto.documentVerified
          : (existing?.documentVerified ?? false),
      docVerifiedAt:
        dto.docVerifiedAt !== undefined
          ? dto.docVerifiedAt ? new Date(dto.docVerifiedAt) : null
          : (existing?.docVerifiedAt ?? null),
      docVerifiedByName:
        dto.docVerifiedByName !== undefined
          ? dto.docVerifiedByName
          : (existing?.docVerifiedByName ?? ""),
      docVerifiedById:
        dto.docVerifiedById !== undefined
          ? dto.docVerifiedById && Types.ObjectId.isValid(dto.docVerifiedById)
            ? new Types.ObjectId(dto.docVerifiedById)
            : null
          : (existing?.docVerifiedById ?? null),
      docVerificationNotes:
        dto.docVerificationNotes !== undefined
          ? dto.docVerificationNotes
          : (existing?.docVerificationNotes ?? ""),
      fieldVerified:
        dto.fieldVerified !== undefined
          ? dto.fieldVerified
          : (existing?.fieldVerified ?? false),
      fieldVerifiedByName:
        dto.fieldVerifiedByName !== undefined
          ? dto.fieldVerifiedByName
          : (existing?.fieldVerifiedByName ?? ""),
    };
  }

  private buildFilter(companyId: string, query: LeadQueryDto): Record<string, unknown> {
    const filter: Record<string, unknown> = { companyId: this.company(companyId) };
    if (query.status) filter.status = query.status;
    if (query.interest) filter.interest = query.interest;
    if (query.city?.trim())
      filter["location.city"] = new RegExp(
        `^${escapeRegex(query.city.trim())}$`,
        "i",
      );
    if (query.capturedBy) filter.capturedBy = this.objectId(query.capturedBy);
    if (query.search?.trim()) {
      const term = new RegExp(escapeRegex(query.search.trim()), "i");
      filter.$or = [
        { name: term },
        { "location.city": term },
        { "location.address": term },
        { "contact.ownerName": term },
        { "contact.phone": term },
        { capturedByName: term },
      ];
    }
    return filter;
  }

  async list(
    companyId: string,
    query: LeadQueryDto,
    scope?: AgentLeadScope,
    location: LocationScope = null,
  ): Promise<LeadListResult> {
    const filter = this.buildFilter(companyId, query);
    if (scope) {
      const agentObjId = Types.ObjectId.isValid(scope.capturedBy)
        ? this.objectId(scope.capturedBy)
        : null;

      if (scope.role === "field_agent") {
        // Field agent sees leads captured by them OR assigned to them
        const accessOr: Record<string, unknown>[] = [];
        if (agentObjId) {
          accessOr.push({ capturedBy: agentObjId });
          accessOr.push({ assignedAgentId: agentObjId });
        }
        if (scope.employeeCode?.trim()) {
          accessOr.push({ assignedAgentCode: scope.employeeCode.trim() });
        }
        if (accessOr.length > 0) {
          if (filter.$or) {
            filter.$and = [{ $or: filter.$or }, { $or: accessOr }];
            delete filter.$or;
          } else {
            filter.$or = accessOr;
          }
        }
      } else if (scope.role === "document_verifier" || scope.role === "field_supervisor") {
        // Document verifiers and Supervisors see all leads in their region
      } else if (agentObjId) {
        // Lead executives and standard agents see only their own captured leads
        filter.capturedBy = agentObjId;
      }

      // A field agent sees exactly their own and their assigned leads, wherever
      // they are: the Super Admin may assign a lead outside the agent's district.
      if (scope.role === "field_agent") {
        // no area filter
      } else if (scope.district?.trim()) {
        const dRegex = new RegExp(escapeRegex(scope.district.trim()), "i");
        const locFilter = {
          $or: [
            { "location.district": dRegex },
            { "location.city": dRegex },
            { "location.address": dRegex },
          ],
        };
        if (filter.$and) {
          (filter.$and as Record<string, unknown>[]).push(locFilter);
        } else if (filter.$or) {
          filter.$and = [{ $or: filter.$or }, locFilter];
          delete filter.$or;
        } else {
          Object.assign(filter, locFilter);
        }
      } else if (scope.state?.trim()) {
        filter["location.state"] = new RegExp(`^${escapeRegex(scope.state.trim())}$`, "i");
      }
    }

    const page = query.page ?? 1;
    const limit = query.limit ?? 20;
    const [items, total] = await Promise.all([
      this.leads
        .find(withLocation(filter, location, LEAD_LOCATION_FIELDS))
        .sort({ createdAt: -1 })
        .skip((page - 1) * limit)
        .limit(limit)
        .lean<LeadRecord[]>(),
      this.leads.countDocuments(withLocation(filter, location, LEAD_LOCATION_FIELDS)),
    ]);
    return { items, total, page, limit };
  }

  async findOne(companyId: string, id: string, scope?: AgentLeadScope): Promise<LeadRecord> {
    const row = await this.leads.findOne(this.one(companyId, id)).lean<LeadRecord>();
    if (!row) throw new NotFoundException("Lead not found");
    const isOwner = Boolean(scope) && String(row.capturedBy ?? "") === scope?.capturedBy;
    const isAssigned = Boolean(
      scope &&
        ((row.assignedAgentId && String(row.assignedAgentId) === scope.capturedBy) ||
          (scope.employeeCode && row.assignedAgentCode === scope.employeeCode)),
    );
    if (scope) {
      if (scope.role === "field_agent") {
        if (!isOwner && !isAssigned) {
          // If unassigned but in same region, allow access
          if (scope.district?.trim() && row.location) {
            const d = scope.district.trim().toLowerCase();
            const match =
              (row.location.district && row.location.district.toLowerCase().includes(d)) ||
              (row.location.city && row.location.city.toLowerCase().includes(d)) ||
              (row.location.address && row.location.address.toLowerCase().includes(d));
            if (!match) {
              throw new ForbiddenException("This lead is not assigned to you");
            }
          }
        }
      } else if (
        scope.role === "document_verifier" ||
        scope.role === "field_supervisor"
      ) {
        // Authorized KYC and supervision roles can view leads in their jurisdiction
      } else if (!isOwner && !isAssigned) {
        throw new ForbiddenException("This lead belongs to another agent");
      }
    }
    // A field agent's own or assigned lead stays open to them in any district.
    const ownedOrAssigned = scope?.role === "field_agent" && (isOwner || isAssigned);
    if (scope?.district?.trim() && row.location && !ownedOrAssigned) {
      const d = scope.district.trim().toLowerCase();
      const match =
        (row.location.district && row.location.district.toLowerCase().includes(d)) ||
        (row.location.city && row.location.city.toLowerCase().includes(d)) ||
        (row.location.address && row.location.address.toLowerCase().includes(d));
      if (!match && scope.role !== "document_verifier" && scope.role !== "field_supervisor") {
        throw new ForbiddenException("This lead is outside your assigned region");
      }
    }
    return row;
  }

  async create(
    dto: SaveLeadDto,
    agent: AuthenticatedLeadUser,
  ): Promise<LeadRecord> {
    if (!dto.name || !dto.name.trim()) {
      throw new BadRequestException("Stay name is required");
    }
    let assignment: Partial<LeadAssignment> = {};
    if (dto.assignedAgentId) {
      if (!LeadsService.canAssign(agent.role))
        throw new ForbiddenException("Only lead executives and supervisors can assign leads");
      assignment = await this.assignmentFor(agent.companyId, dto.assignedAgentId, agent.district);
    }
    const created = await this.leads.create({
      ...this.toDocument(dto, {
        state: agent.state,
        district: agent.district,
      }),
      ...assignment,
      companyId: this.company(agent.companyId),
      status: "pending",
      capturedBy: new Types.ObjectId(agent.id),
      capturedByName: agent.name,
      capturedAt: new Date(),
    });
    const lead = await this.findOne(agent.companyId, created._id.toString());
    await this.notifyAssigned(agent.companyId, lead, null, agent.name);
    await this.notifyAdmins(agent.companyId, lead, "lead_created", agent.name);
    return lead;
  }

  async createAsAdmin(companyId: string, dto: SaveLeadDto): Promise<LeadRecord> {
    if (!dto.name || !dto.name.trim()) {
      throw new BadRequestException("Stay name is required");
    }
    const assignment = dto.assignedAgentId
      ? await this.assignmentFor(companyId, dto.assignedAgentId)
      : {};
    const created = await this.leads.create({
      ...this.toDocument(dto),
      ...assignment,
      companyId: this.company(companyId),
      status: dto.status ?? "pending",
      capturedByName: "Admin console",
      capturedAt: new Date(),
    });
    const lead = await this.findOne(companyId, created._id.toString());
    await this.notifyAssigned(companyId, lead, null, "Admin");
    await this.notifyAdmins(companyId, lead, "lead_created", "Admin console");
    return lead;
  }

  /**
   * Assigns a lead to a field agent (null unassigns). On the agent routes
   * (`scope` given) the lead must be visible to the caller and still pending,
   * and `district` limits the choice to field agents of the caller's district.
   */
  async assign(
    companyId: string,
    id: string,
    agentId: string | null,
    assigner: LeadAssigner,
    options: { scope?: AgentLeadScope; district?: string } = {},
  ): Promise<LeadRecord> {
    const existing = await this.findOne(companyId, id, options.scope);
    if (options.scope && existing.status !== "pending")
      throw new ForbiddenException(
        "This lead has already been reviewed and can no longer be reassigned",
      );
    const assignment = await this.assignmentFor(companyId, agentId, options.district);
    const row = await this.leads
      .findOneAndUpdate(
        this.one(companyId, id),
        {
          $set: {
            ...assignment,
            lastUpdatedByName: assigner.name,
            lastUpdatedByRole: assigner.role,
          },
        },
        { new: true },
      )
      .lean<LeadRecord>();
    if (!row) throw new NotFoundException("Lead not found");
    await this.notifyAssigned(companyId, row, existing.assignedAgentId, assigner.name);
    return row;
  }

  async update(
    companyId: string,
    id: string,
    dto: SaveLeadDto,
    scope?: AgentLeadScope,
    actor?: AuthenticatedLeadUser,
  ): Promise<LeadRecord> {
    const existing = await this.findOne(companyId, id, scope);
    if (scope && existing.status !== "pending")
      throw new ForbiddenException(
        "This lead has already been reviewed and can no longer be edited",
      );
    if (scope?.role === "field_agent" && existing.completion)
      throw new ForbiddenException("This lead is completed and can no longer be edited");
    if (scope?.role === "field_agent" && leadOtpRequired()) await this.assertVisitOtp(existing, scope.capturedBy);

    const update = this.toDocument(
      dto,
      // A field agent may be assigned a lead of another district: their update must not move it.
      scope?.role === "field_agent" && existing.location?.state && existing.location?.district
        ? { state: existing.location.state, district: existing.location.district }
        : scope?.state && scope?.district
          ? { state: scope.state, district: scope.district }
          : undefined,
      existing,
    );
    const unset = update.geo === undefined ? { geo: "" } : undefined;
    if (unset) delete update.geo;
    // Only a real change: a full-object save sends the same status back.
    const decided = !scope && Boolean(dto.status) && dto.status !== existing.status;
    if (decided) {
      update.status = dto.status;
      if (dto.status === "pending") Object.assign(update, await this.reopened(companyId, existing, actor ?? {}));
    }

    // Sending the same assignee back (a full-object save) changes nothing.
    const currentAgent = existing.assignedAgentId ? String(existing.assignedAgentId) : "";
    if (dto.assignedAgentId !== undefined && (dto.assignedAgentId || "") !== currentAgent) {
      if (!scope) {
        Object.assign(update, await this.assignmentFor(companyId, dto.assignedAgentId));
      } else if (LeadsService.canAssign(actor?.role ?? scope.role)) {
        Object.assign(
          update,
          await this.assignmentFor(
            companyId,
            dto.assignedAgentId,
            actor?.district ?? scope.district ?? "",
          ),
        );
      } else {
        throw new ForbiddenException("Only lead executives and supervisors can assign leads");
      }
    }

    // Track field agent update / verification
    if (actor?.role === "field_agent" || scope?.role === "field_agent") {
      (update as any).fieldVerified = true;
      (update as any).fieldVerifiedAt = new Date();
      (update as any).fieldVerifiedByName =
        actor?.name || existing.assignedAgentName || "";
      if (actor?.id && Types.ObjectId.isValid(actor.id)) {
        (update as any).fieldVerifiedById = new Types.ObjectId(actor.id);
      }
      (update as any).lastUpdatedByName = actor?.name || "";
      (update as any).lastUpdatedByRole = actor?.role || "field_agent";
    } else if (actor) {
      (update as any).lastUpdatedByName = actor.name;
      (update as any).lastUpdatedByRole = actor.role;
    }

    const row = await this.leads
      .findOneAndUpdate(
        this.one(companyId, id),
        unset ? { $set: update, $unset: unset } : { $set: update },
        { new: true },
      )
      .lean<LeadRecord>();
    if (!row) throw new NotFoundException("Lead not found");
    await this.notifyAssigned(companyId, row, existing.assignedAgentId, actor?.name);
    if (decided) await this.notifyDecision(companyId, row, "");
    return row;
  }

  /**
   * A field agent finishes a lead they added or were assigned. They must have
   * updated it first; the position and photos are kept as the proof of the visit.
   */
  async complete(
    companyId: string,
    id: string,
    dto: CompleteLeadDto,
    scope: AgentLeadScope,
    agent: AuthenticatedLeadUser,
  ): Promise<LeadRecord> {
    if (agent.role !== "field_agent")
      throw new ForbiddenException("Only field agents can complete a lead");
    const existing = await this.findOne(companyId, id, scope);
    // findOne also opens unassigned leads of the agent's district; those are not theirs to finish.
    const mine = [existing.capturedBy, existing.assignedAgentId].some((x) => String(x ?? "") === agent.id);
    if (!mine) throw new ForbiddenException("This lead is not assigned to you");
    if (existing.completion) throw new BadRequestException("This lead is already completed");
    if (existing.status !== "pending")
      throw new ForbiddenException("This lead has already been reviewed");
    if (String(existing.fieldVerifiedById ?? "") !== agent.id)
      throw new BadRequestException("Update the lead before completing it");
    // The customer's own review comes first (when the company's apps have the review screens).
    const review = existing.review?.rating ? existing.review : null;
    if (leadReviewRequired() && !review)
      throw new BadRequestException("The customer has not reviewed this visit yet. Send them the review request and complete the lead once they have reviewed.");

    const completion: LeadCompletion = {
      completedAt: new Date().toISOString(),
      byId: agent.id,
      byName: agent.name,
      byCode: agent.employeeCode ?? "",
      location: { lat: dto.location.lat, lng: dto.location.lng, accuracy: dto.location.accuracy ?? null },
      images: dto.images,
      note: dto.note?.trim() ?? "",
      ...(review ? { review: { rating: Number(review.rating), comment: review.comment ?? "", reviewedAt: String(review.reviewedAt ?? "") }, otpVerified: Boolean(review.otpVerified) } : {}),
    };
    // Still open in the same statement, so a double tap cannot replace the first proof.
    const row = await this.leads
      .findOneAndUpdate(
        { ...this.one(companyId, id), status: "pending", completion: null },
        { $set: { completion, lastUpdatedByName: agent.name, lastUpdatedByRole: agent.role } },
        { new: true },
      )
      .lean<LeadRecord>();
    if (!row) throw new BadRequestException("This lead is already completed");

    // Whoever gave the lead hears about it (admin-console leads have no user to tell).
    const giver = String(row.capturedBy ?? "");
    if (this.notifications && giver && giver !== agent.id)
      await this.notifications.notify({
        companyId,
        userId: giver,
        event: "lead_completed",
        title: "Lead completed",
        body: `${row.name} · by ${agent.name}`,
        entity: "lead",
        entityId: id,
      });
    // The giver may be an admin too: they were just told.
    await this.notifications?.notifyAdmins(companyId, { event: "lead_completed", title: "Lead completed", body: `${row.name} · by ${agent.name}`, entity: "lead", entityId: id, except: giver });
    return row;
  }

  // ------------------------------------------------------------------ visit check-in / check-out
  /** An agent's own (or assigned) lead that is still open to work on. */
  private async openLeadOfAgent(companyId: string, id: string, scope: AgentLeadScope, agent: AuthenticatedLeadUser): Promise<LeadRecord> {
    if (agent.role !== "field_agent") throw new ForbiddenException("Only field agents can visit a lead");
    const existing = await this.findOne(companyId, id, scope);
    const mine = [existing.capturedBy, existing.assignedAgentId].some((x) => String(x ?? "") === agent.id);
    if (!mine) throw new ForbiddenException("This lead is not assigned to you");
    if (existing.completion) throw new BadRequestException("This lead is completed. It can no longer be visited.");
    if (existing.status !== "pending") throw new ForbiddenException("This lead has already been reviewed");
    return existing;
  }

  /** The agent arrives at the shop: a visit starts, with where they are. A colleague's visit, or one never checked out, does not stand in the way. */
  async visitCheckIn(companyId: string, id: string, dto: LeadVisitDto, scope: AgentLeadScope, agent: AuthenticatedLeadUser): Promise<{ checkedInAt: string; distanceFromShopM: number | null }> {
    const lead = await this.openLeadOfAgent(companyId, id, scope, agent);
    if (visitIsRunning(lead.visit, agent.id)) throw new ConflictException("You are already checked in at this lead. Check out first.");
    const visit = startVisit({ id: agent.id, name: agent.name }, dto.location, lead.location?.coordinates, new Date());
    // Only while there is still no open visit, so two taps cannot start two.
    const row = await this.leads
      .findOneAndUpdate({ ...this.one(companyId, id), completion: null, "visit.checkedInAt": lead.visit?.checkedInAt ?? null }, { $set: { visit } }, { new: true })
      .lean<LeadRecord>();
    if (!row) throw new ConflictException("The lead changed while you were checking in. Open it again and retry.");
    return { checkedInAt: visit.checkedInAt, distanceFromShopM: visit.distanceFromShopM };
  }

  /** The agent leaves the shop: the open visit ends, with where they are. */
  async visitCheckOut(companyId: string, id: string, dto: LeadVisitDto, scope: AgentLeadScope, agent: AuthenticatedLeadUser): Promise<{ checkedInAt: string; checkedOutAt: string }> {
    const lead = await this.openLeadOfAgent(companyId, id, scope, agent);
    const open = lead.visit;
    if (!open || !visitIsOpen(open)) throw new BadRequestException("You are not checked in at this lead. Check in first.");
    if (open.agentId !== agent.id) throw new ForbiddenException("Another agent checked in at this lead");
    const ended = endVisit(open, dto.location, new Date());
    // Only the same open visit can be ended, and only once.
    const row = await this.leads
      .findOneAndUpdate({ ...this.one(companyId, id), completion: null, "visit.checkedInAt": open.checkedInAt, "visit.checkedOutAt": null }, { $set: { visit: ended } }, { new: true })
      .lean<LeadRecord>();
    if (!row) throw new ConflictException("This visit was already ended. Open the lead again.");
    return { checkedInAt: ended.checkedInAt, checkedOutAt: ended.checkedOutAt as string };
  }

  // ------------------------------------------------------------------ customer OTP
  private codes(): LeadOtpService {
    if (!this.otps) throw new ServiceUnavailableException("OTPs are not available right now.");
    return this.otps;
  }

  /** The phone saved on the lead, where the customer gets the OTP and the review link. */
  private customerPhone(lead: LeadRecord, what: string): string {
    const phone = tenDigits(lead.contact?.phone);
    if (!phone) throw new BadRequestException(`This lead has no valid 10-digit phone number to send ${what} to. Update the phone number first.`);
    return phone;
  }

  /** Sends an OTP to the customer. They tell it to the agent, who types it in: proof that the two met. */
  async sendVisitOtp(companyId: string, id: string, scope: AgentLeadScope, agent: AuthenticatedLeadUser): Promise<{ sent: true; resendAfterSeconds: number }> {
    const lead = await this.openLeadOfAgent(companyId, id, scope, agent);
    return this.codes().send({ companyId, leadId: id, purpose: "visit", mobile: this.customerPhone(lead, "the OTP"), userId: agent.id });
  }

  async verifyVisitOtp(companyId: string, id: string, otp: string, scope: AgentLeadScope, agent: AuthenticatedLeadUser): Promise<{ verified: true }> {
    const lead = await this.openLeadOfAgent(companyId, id, scope, agent);
    await this.codes().verify(id, "visit", agent.id, otp);
    // Kept with the open visit too: the company sees it, and the app does not ask again when the screen is reopened.
    const visit = lead.visit;
    if (visit && visitIsRunning(visit, agent.id))
      await this.leads
        .findOneAndUpdate(
          { ...this.one(companyId, id), "visit.checkedInAt": visit.checkedInAt, "visit.checkedOutAt": null },
          { $set: { visit: { ...visit, otpVerifiedAt: new Date().toISOString() } } },
          { new: true },
        )
        .lean<LeadRecord>();
    return { verified: true };
  }

  /**
   * With LEAD_OTP_REQUIRED=true: the customer's OTP for this visit comes before the agent's update. A lead
   * without a usable phone number cannot get one, so its update (which adds the number) goes through.
   */
  private async assertVisitOtp(lead: LeadRecord, agentId: string): Promise<void> {
    if (!tenDigits(lead.contact?.phone)) return;
    const since = lead.visit && visitIsRunning(lead.visit, agentId) ? new Date(lead.visit.checkedInAt) : new Date(Date.now() - LEAD_OTP_VALID_HOURS * 3_600_000);
    if (await this.codes().verifiedSince(String(lead._id), "visit", agentId, since)) return;
    throw new BadRequestException("Verify the customer's OTP before saving the update. If the phone number on this lead is wrong, ask your supervisor to correct it.");
  }

  // ------------------------------------------------------------------ customer review
  /** An agent's own (or assigned) lead, for the review calls. */
  private async mineForReview(companyId: string, id: string, scope: AgentLeadScope, agent: AuthenticatedLeadUser): Promise<LeadRecord> {
    if (agent.role !== "field_agent") throw new ForbiddenException("Only field agents can ask for a review");
    const existing = await this.findOne(companyId, id, scope);
    const mine = [existing.capturedBy, existing.assignedAgentId].some((x) => String(x ?? "") === agent.id);
    if (!mine) throw new ForbiddenException("This lead is not assigned to you");
    return existing;
  }

  /**
   * Sends the customer (the phone on the lead) a WhatsApp link to review the agent's visit. The review is
   * given on that page by the customer; the agent never writes it. Sending again is allowed after a short wait.
   */
  async requestReview(companyId: string, id: string, scope: AgentLeadScope, agent: AuthenticatedLeadUser): Promise<{ sent: boolean; resendAfterSeconds: number }> {
    const lead = await this.mineForReview(companyId, id, scope, agent);
    if (lead.completion) throw new BadRequestException("This lead is already completed");
    if (lead.status !== "pending") throw new ForbiddenException("This lead has already been reviewed");
    const phone = this.customerPhone(lead, "the review link");
    const current = lead.review ?? null;
    if (current?.rating) throw new BadRequestException("The customer has already reviewed this visit.");
    const now = Date.now();
    if (current) {
      const wait = LEAD_REVIEW_RESEND_SECONDS - Math.floor((now - new Date(current.requestedAt).getTime()) / 1000);
      if (wait > 0) throw new HttpException(`The link was just sent. You can send it again in ${wait} seconds.`, HttpStatus.TOO_MANY_REQUESTS);
      if (current.requests >= LEAD_REVIEW_MAX_REQUESTS) throw new HttpException("The review link was already sent many times. Ask the customer to check their WhatsApp.", HttpStatus.TOO_MANY_REQUESTS);
    }
    const url = leadReviewUrl(id);
    if (!url) throw new HttpException("The review page address is not set up on the server (DASHBOARD_URL).", HttpStatus.SERVICE_UNAVAILABLE);
    if (!this.notifications?.delivers) throw new HttpException("WhatsApp messages are not set up on the server yet, so the review link cannot be sent.", HttpStatus.SERVICE_UNAVAILABLE);

    // The review is about this agent's visit; later visits must not change what the customer is asked about.
    const visit = lead.visit?.agentId === agent.id ? lead.visit : null;
    const review: LeadReview = {
      requestedAt: new Date(now).toISOString(),
      requestedById: agent.id,
      requestedByName: agent.name,
      phone,
      visitedAt: visit?.checkedInAt ?? current?.visitedAt ?? new Date(now).toISOString(),
      minutes: visitMinutes(visit),
      requests: (current?.requests ?? 0) + 1,
      rating: null,
      comment: "",
      reviewedAt: null,
    };
    // Only while it is still unreviewed: a review the customer gives at this very moment must not be wiped.
    const row = await this.leads
      .findOneAndUpdate({ ...this.one(companyId, id), completion: null, "review.rating": null }, { $set: { review } }, { new: true })
      .lean<LeadRecord>();
    if (!row) throw new ConflictException("The lead just changed. Open it again to see whether the customer has already reviewed.");
    const sent = await this.notifications.notify({
      companyId,
      event: "lead_review_request",
      mobile: phone,
      title: "Review the visit",
      body: `${agent.name} visited ${lead.name}`,
      params: [lead.contact?.ownerName || lead.name, agent.name, url],
      entity: "lead",
      entityId: id,
      wait: true,
    });
    if (sent.status !== "sent") throw new HttpException("The review link could not be delivered to the customer's WhatsApp. Try again.", HttpStatus.BAD_GATEWAY);
    return { sent: true, resendAfterSeconds: LEAD_REVIEW_RESEND_SECONDS };
  }

  /** Whether the customer has reviewed yet (the agent's screen asks every few seconds). */
  async reviewStatus(companyId: string, id: string, scope: AgentLeadScope, agent: AuthenticatedLeadUser) {
    const lead = await this.mineForReview(companyId, id, scope, agent);
    const review = lead.review ?? null;
    if (review?.rating) return { status: "done", rating: review.rating, comment: review.comment ?? "", reviewedAt: review.reviewedAt, otpVerified: Boolean(review.otpVerified) };
    return { status: "waiting", requested: Boolean(review) };
  }

  private async leadOfReviewToken(token: string): Promise<LeadRecord> {
    const id = leadIdOfReviewToken(token);
    const invalid = new NotFoundException("This review link is not valid any more. Ask the field agent for a new one.");
    if (!id || !Types.ObjectId.isValid(id)) throw invalid;
    const lead = await this.leads.findOne({ _id: new Types.ObjectId(id) }).lean<LeadRecord>();
    if (!lead || !lead.review) throw invalid;
    return lead;
  }

  /** Public: what the review page shows the customer. The signed link is the only key. */
  async publicReviewView(token: string) {
    const lead = await this.leadOfReviewToken(token);
    const review = lead.review as LeadReview;
    return {
      shopName: lead.name,
      agentName: review.requestedByName,
      visitedAt: review.visitedAt ?? review.requestedAt,
      done: Boolean(review.rating),
      rating: review.rating ?? null,
      comment: review.comment ?? "",
    };
  }

  /** Public: the customer saves their review. It can be given once. */
  async submitPublicReview(token: string, rating: number, comment?: string) {
    const lead = await this.leadOfReviewToken(token);
    const review = await this.saveReview(lead, rating, comment, false);
    return { shopName: lead.name, agentName: review.requestedByName, done: true, rating, comment: review.comment };
  }

  /** The lead whose visit this customer (by the phone they signed in with) was asked to review. Anyone else gets "not found". */
  async leadToReview(companyId: string, id: string, phone: string | null): Promise<LeadRecord & { review: LeadReview }> {
    const lead = await this.leads.findOne(this.one(companyId, id)).lean<LeadRecord>();
    if (!lead?.review || !phone || lead.review.phone !== phone) throw new NotFoundException("Visit not found");
    return lead as LeadRecord & { review: LeadReview };
  }

  assertNotReviewed(lead: LeadRecord): void {
    if (lead.review?.rating) throw new BadRequestException("You have already reviewed this visit. Thank you.");
  }

  /**
   * Saves the customer's review, once, and tells the agent. It is also accepted after the agent completed the
   * lead: where the review is optional the customer may well answer later.
   */
  async saveReview(lead: LeadRecord, rating: number, comment: string | undefined, otpVerified: boolean): Promise<LeadReview> {
    this.assertNotReviewed(lead);
    const current = lead.review as LeadReview;
    const review: LeadReview = { ...current, rating, comment: comment?.trim() ?? "", reviewedAt: new Date().toISOString(), otpVerified };
    // Only while it is still unreviewed, so two taps cannot overwrite each other.
    const row = await this.leads
      .findOneAndUpdate({ _id: lead._id, "review.rating": null }, { $set: { review } }, { new: true })
      .lean<LeadRecord>();
    if (!row) throw new BadRequestException("You have already reviewed this visit. Thank you.");
    // The agent hears about it at once.
    if (this.notifications && current.requestedById)
      await this.notifications.notify({
        companyId: lead.companyId,
        userId: current.requestedById,
        event: "lead_reviewed",
        title: "Customer reviewed your visit",
        body: `${lead.name} · ${rating} star${rating === 1 ? "" : "s"}.${row.completion ? "" : " You can complete the lead now."}`,
        entity: "lead",
        entityId: String(lead._id),
      });
    return review;
  }

  async decide(
    companyId: string,
    id: string,
    status: "approved" | "rejected" | "converted" | "pending",
    dto: LeadDecisionDto,
    actor: LeadAdminActor,
  ): Promise<LeadRecord> {
    const existing = await this.findOne(companyId, id);
    const note = dto.note?.trim() ?? "";
    const row = await this.leads
      .findOneAndUpdate(
        this.one(companyId, id),
        {
          $set: {
            status,
            ...(status === "pending" ? await this.reopened(companyId, existing, actor) : {}),
            reviewNote: note,
            reviewedByAdminId: actor.id,
            reviewedByAdminName: actor.name,
            reviewedAt: new Date(),
          },
        },
        { new: true },
      )
      .lean<LeadRecord>();
    if (!row) throw new NotFoundException("Lead not found");
    // Nothing to tell when it already was like this.
    if (existing.status !== status || (status === "pending" && existing.completion)) await this.notifyDecision(companyId, row, note);
    return row;
  }

  async remove(
    companyId: string,
    id: string,
    scope?: AgentLeadScope,
  ): Promise<{ id: string }> {
    const row = await this.findOne(companyId, id, scope);
    // A lead assigned to a field agent belongs to whoever added it.
    if (scope?.role === "field_agent" && String(row.capturedBy ?? "") !== scope.capturedBy)
      throw new ForbiddenException("Only the person who added this lead can delete it");
    await this.leads.findOneAndDelete(this.one(companyId, id));
    return { id };
  }

  async stats(
    companyId: string,
    scope?: AgentLeadScope,
    location: LocationScope = null,
  ): Promise<LeadStats> {
    const match: Record<string, unknown> = { companyId: this.company(companyId) };
    if (scope) {
      const agentObjId = Types.ObjectId.isValid(scope.capturedBy)
        ? this.objectId(scope.capturedBy)
        : null;

      if (scope.role === "field_agent") {
        const accessOr: Record<string, unknown>[] = [];
        if (agentObjId) {
          accessOr.push({ capturedBy: agentObjId });
          accessOr.push({ assignedAgentId: agentObjId });
        }
        if (scope.employeeCode?.trim()) {
          accessOr.push({ assignedAgentCode: scope.employeeCode.trim() });
        }
        if (accessOr.length > 0) match.$or = accessOr;
      } else if (agentObjId) {
        match.capturedBy = agentObjId;
      }
      // Same rule as list(): a field agent's own and assigned leads count anywhere.
      if (scope.role !== "field_agent") {
        if (scope.state) match["location.state"] = scope.state;
        if (scope.district) match["location.district"] = scope.district;
      }
    }
    const sevenDaysAgo = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000);

    const [row] = await this.leads.aggregate<LeadStats>([
      { $match: withLocation(match, location, LEAD_LOCATION_FIELDS) },
      {
        $group: {
          _id: null,
          total: { $sum: 1 },
          pending: { $sum: { $cond: [{ $eq: ["$status", "pending"] }, 1, 0] } },
          approved: {
            $sum: { $cond: [{ $eq: ["$status", "approved"] }, 1, 0] },
          },
          rejected: {
            $sum: { $cond: [{ $eq: ["$status", "rejected"] }, 1, 0] },
          },
          converted: {
            $sum: { $cond: [{ $eq: ["$status", "converted"] }, 1, 0] },
          },
          interested: {
            $sum: { $cond: [{ $eq: ["$interest", "Interested"] }, 1, 0] },
          },
          meetingsRequested: {
            $sum: { $cond: [{ $eq: ["$meeting.requested", true] }, 1, 0] },
          },
          capturedLast7Days: {
            $sum: { $cond: [{ $gte: ["$capturedAt", sevenDaysAgo] }, 1, 0] },
          },
        },
      },
      { $project: { _id: 0 } },
    ]);

    return (
      row ?? {
        total: 0,
        pending: 0,
        approved: 0,
        rejected: 0,
        converted: 0,
        interested: 0,
        meetingsRequested: 0,
        capturedLast7Days: 0,
      }
    );
  }

  async listByDistrict(
    companyId: string,
    query: LeadQueryDto,
    state: string,
    district: string,
    agentId?: string,
  ): Promise<LeadListResult> {
    const filter = this.buildFilter(companyId, query);
    const districtRegex = new RegExp(escapeRegex(district.trim()), "i");
    filter.$or = [
      { "location.district": districtRegex },
      { "location.city": districtRegex },
      { "location.address": districtRegex },
    ];
    if (agentId) filter.capturedBy = this.objectId(agentId);

    const page = query.page ?? 1;
    const limit = query.limit ?? 20;
    const [items, total] = await Promise.all([
      this.leads
        .find(filter)
        .sort({ createdAt: -1 })
        .skip((page - 1) * limit)
        .limit(limit)
        .lean<LeadRecord[]>(),
      this.leads.countDocuments(filter),
    ]);
    return { items, total, page, limit };
  }

  /** Leads added per day in India (YYYY-MM-DD), from `from` until now. */
  async countByDay(companyId: string, from: string, location: LocationScope = null): Promise<Map<string, number>> {
    const since = new Date(`${from}T00:00:00+05:30`);
    const rows = await this.leads
      .find(withLocation({ companyId: this.company(companyId), createdAt: { $gte: since } }, location, LEAD_LOCATION_FIELDS))
      .select("capturedAt createdAt")
      .lean<{ capturedAt?: Date | null; createdAt?: Date | null }[]>();
    const days = new Map<string, number>();
    for (const row of rows) {
      const at = row.capturedAt ?? row.createdAt;
      if (!at) continue;
      const day = dayInIst(at);
      days.set(day, (days.get(day) ?? 0) + 1);
    }
    return days;
  }

  async statsByDistrict(companyId: string, state: string, district: string): Promise<LeadStats> {
    const districtRegex = new RegExp(escapeRegex(district.trim()), "i");
    const match: Record<string, unknown> = {
      companyId: this.company(companyId),
      $or: [
        { "location.district": districtRegex },
        { "location.city": districtRegex },
        { "location.address": districtRegex },
      ],
    };
    const sevenDaysAgo = new Date(Date.now() - 7 * 24 * 60 * 60 * 1000);

    const [row] = await this.leads.aggregate<LeadStats>([
      { $match: match },
      {
        $group: {
          _id: null,
          total: { $sum: 1 },
          pending: { $sum: { $cond: [{ $eq: ["$status", "pending"] }, 1, 0] } },
          approved: {
            $sum: { $cond: [{ $eq: ["$status", "approved"] }, 1, 0] },
          },
          rejected: {
            $sum: { $cond: [{ $eq: ["$status", "rejected"] }, 1, 0] },
          },
          converted: {
            $sum: { $cond: [{ $eq: ["$status", "converted"] }, 1, 0] },
          },
          interested: {
            $sum: { $cond: [{ $eq: ["$interest", "Interested"] }, 1, 0] },
          },
          meetingsRequested: {
            $sum: { $cond: [{ $eq: ["$meeting.requested", true] }, 1, 0] },
          },
          capturedLast7Days: {
            $sum: { $cond: [{ $gte: ["$capturedAt", sevenDaysAgo] }, 1, 0] },
          },
        },
      },
      { $project: { _id: 0 } },
    ]);

    return (
      row ?? {
        total: 0,
        pending: 0,
        approved: 0,
        rejected: 0,
        converted: 0,
        interested: 0,
        meetingsRequested: 0,
        capturedLast7Days: 0,
      }
    );
  }
}

