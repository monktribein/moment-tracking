import {
  BadRequestException,
  ConflictException,
  ForbiddenException,
  Injectable,
  NotFoundException,
  UnprocessableEntityException,
} from "@nestjs/common";
import { randomBytes } from "node:crypto";
import { guarded } from "../../../common/eco/http";
import { paginate, Where } from "../../../common/eco/pagination";
import { SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { can, type Principal } from "../../rbac/domain/principal";
import { NEW_ID } from "../../users-employees/application/account.service";
import type {
  AssignDialerLeadsDto,
  AuthorizeCallDto,
  ConsumePermitDto,
  CreateCampaignDto,
  CreateDncDto,
  CreateOpportunityDto,
  CreatePipelineDto,
  DialerCallQueryDto,
  DialerLeadItemDto,
  DialerLeadQueryDto,
  ImportDialerLeadsDto,
  PresenceHeartbeatDto,
  SaveDispositionDto,
  SaveRecordingDto,
  SyncEventsBatchDto,
  UpdateCampaignDto,
  UpdateOpportunityStageDto,
} from "../presentation/dialer.dto";

/** Escape spreadsheet formula prefixes (=, +, -, @) for safe CSV export (SRS §06 / REP-01). */
export function csvEscape(value: unknown): string {
  const raw = String(value ?? "");
  const safe = /^[=+\-@\t\r]/.test(raw) ? `'${raw}` : raw;
  return `"${safe.replace(/"/g, '""')}"`;
}

/** Normalize a phone string to digits (last 10 digits for India/local or E.164-like digits). */
export function normalizePhone(raw: string): string {
  const digits = raw.replace(/\D/g, "");
  if (digits.length < 10 || digits.length > 15) {
    throw new BadRequestException("Phone number must be 10 to 15 digits");
  }
  return digits.length === 12 && digits.startsWith("91") ? digits.slice(2) : digits;
}

/** Mask phone number for UI display: keeps last 4 digits. */
export function maskPhone(phone: string): string {
  if (phone.length <= 4) return "****";
  return `${"*".repeat(phone.length - 4)}${phone.slice(-4)}`;
}

/** Current HH:MM in Asia/Kolkata for campaign call-window checks. */
function currentIstHhmm(): string {
  const parts = new Intl.DateTimeFormat("en-GB", {
    timeZone: "Asia/Kolkata",
    hour: "2-digit",
    minute: "2-digit",
    hour12: false,
  }).formatToParts(new Date());
  const hh = parts.find((p) => p.type === "hour")?.value ?? "00";
  const mm = parts.find((p) => p.type === "minute")?.value ?? "00";
  return `${hh}:${mm}`;
}

const seesAll = (actor: Principal): boolean => can(actor, "dialer.manage");

@Injectable()
export class DialerService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
  ) {}

  private async employeeIdOf(actor: Principal): Promise<string> {
    if (!actor.employeeId) throw new ForbiddenException("Only employees can use the dialer");
    return actor.employeeId;
  }

  // ── Campaigns ──────────────────────────────────────────────────────────────

  async listCampaigns(actor: Principal) {
    return this.sql.all(
      `SELECT c.*,
              (SELECT count(*)::int FROM leads.dialer_leads l WHERE l.campaign_id = c.id AND l.company_id = c.company_id) AS lead_count,
              (SELECT count(*)::int FROM leads.dialer_call_attempts a WHERE a.campaign_id = c.id AND a.company_id = c.company_id) AS call_count
         FROM leads.dialer_campaigns c
        WHERE c.company_id = $1
        ORDER BY c.created_at DESC`,
      [actor.companyId],
    );
  }

  async createCampaign(actor: Principal, dto: CreateCampaignDto) {
    return guarded(async () => {
      const row = await this.sql.one<{ id: string }>(
        `INSERT INTO leads.dialer_campaigns
          (id, company_id, name, purpose, assignment_mode, call_window_start, call_window_end, allow_manual_dial, mask_numbers, enable_sequential_dial, sequential_countdown_sec, enable_recording, created_by)
         VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11, $12)
         RETURNING *`,
        [
          actor.companyId,
          dto.name,
          dto.purpose ?? "sales",
          dto.assignmentMode ?? "manual",
          dto.callWindowStart ?? "09:00",
          dto.callWindowEnd ?? "20:00",
          dto.allowManualDial ?? true,
          dto.maskNumbers ?? true,
          dto.enableSequentialDial ?? false,
          dto.sequentialCountdownSec ?? 4,
          dto.enableRecording ?? false,
          actor.id,
        ],
      );
      await this.audit.log(actor, "dialer_campaign.create", "dialer_campaign", row!.id, null, row);
      return row;
    });
  }

  async updateCampaign(actor: Principal, id: string, dto: UpdateCampaignDto) {
    const existing = await this.sql.one(`SELECT * FROM leads.dialer_campaigns WHERE id = $1 AND company_id = $2`, [id, actor.companyId]);
    if (!existing) throw new NotFoundException("Campaign not found");
    const row = await this.sql.one(
      `UPDATE leads.dialer_campaigns
          SET name = coalesce($3, name),
              status = coalesce($4, status),
              assignment_mode = coalesce($5, assignment_mode),
              call_window_start = coalesce($6, call_window_start),
              call_window_end = coalesce($7, call_window_end),
              allow_manual_dial = coalesce($8, allow_manual_dial),
              mask_numbers = coalesce($9, mask_numbers),
              enable_sequential_dial = coalesce($10, enable_sequential_dial),
              sequential_countdown_sec = coalesce($11, sequential_countdown_sec),
              enable_recording = coalesce($12, enable_recording)
        WHERE id = $1 AND company_id = $2
        RETURNING *`,
      [
        id,
        actor.companyId,
        dto.name ?? null,
        dto.status ?? null,
        dto.assignmentMode ?? null,
        dto.callWindowStart ?? null,
        dto.callWindowEnd ?? null,
        dto.allowManualDial ?? null,
        dto.maskNumbers ?? null,
        dto.enableSequentialDial ?? null,
        dto.sequentialCountdownSec ?? null,
        dto.enableRecording ?? null,
      ],
    );
    await this.audit.log(actor, "dialer_campaign.update", "dialer_campaign", id, existing, row);
    return row;
  }

  // ── Leads & Queue ──────────────────────────────────────────────────────────

  async importLeads(actor: Principal, dto: ImportDialerLeadsDto) {
    const camp = await this.sql.one<{ id: string }>(`SELECT id FROM leads.dialer_campaigns WHERE id = $1 AND company_id = $2`, [dto.campaignId, actor.companyId]);
    if (!camp) throw new NotFoundException("Campaign not found");

    let inserted = 0;
    let skipped = 0;
    const errors: { index: number; phone: string; reason: string }[] = [];

    await this.sql.tx(async (db) => {
      for (let i = 0; i < dto.leads.length; i++) {
        const item = dto.leads[i];
        let phone: string;
        try {
          phone = normalizePhone(item.phone);
        } catch {
          errors.push({ index: i, phone: item.phone, reason: "Invalid phone number" });
          continue;
        }
        const masked = maskPhone(phone);
        const status = item.assignedEmployeeId ? "queued" : "new";
        const res = await db.one<{ id: string }>(
          `INSERT INTO leads.dialer_leads
            (id, company_id, campaign_id, assigned_employee_id, distributor_id, name, phone, phone_masked, city, category, source, status)
           VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
           ON CONFLICT (company_id, campaign_id, phone) DO NOTHING
           RETURNING id`,
          [
            actor.companyId,
            dto.campaignId,
            item.assignedEmployeeId ?? null,
            item.distributorId ?? null,
            item.name,
            phone,
            masked,
            item.city ?? null,
            item.category ?? null,
            item.source ?? "import",
            status,
          ],
        );
        if (res) inserted++;
        else skipped++;
      }
    });

    await this.audit.log(actor, "dialer_leads.import", "dialer_campaign", dto.campaignId, null, { inserted, skipped, errorCount: errors.length });
    return { inserted, skipped, errors };
  }

  async assignLeads(actor: Principal, dto: AssignDialerLeadsDto) {
    if (!dto.employeeIds.length) throw new BadRequestException("At least one employeeId is required");
    if (!dto.leadIds.length) return { assigned: 0 };

    // Verify all employees belong to this company and are active
    const emps = await this.sql.all<{ id: string }>(
      `SELECT id FROM leads.employees WHERE company_id = $1 AND id = ANY($2::text[]) AND status = 'active'`,
      [actor.companyId, dto.employeeIds],
    );
    if (emps.length !== dto.employeeIds.length) {
      throw new BadRequestException("One or more selected employees are invalid or inactive");
    }

    let assigned = 0;
    await this.sql.tx(async (db) => {
      for (let i = 0; i < dto.leadIds.length; i++) {
        const empId = dto.mode === "round_robin" ? dto.employeeIds[i % dto.employeeIds.length] : dto.employeeIds[0];
        const res = await db.one<{ id: string }>(
          `UPDATE leads.dialer_leads
              SET assigned_employee_id = $3,
                  status = CASE WHEN status = 'new' THEN 'queued' ELSE status END,
                  version = version + 1
            WHERE id = $1 AND company_id = $2 AND status NOT IN ('dnc', 'closed', 'converted')
            RETURNING id`,
          [dto.leadIds[i], actor.companyId, empId],
        );
        if (res) assigned++;
      }
    });
    await this.audit.log(actor, "dialer_leads.assign", "dialer_lead", dto.leadIds[0], null, { mode: dto.mode, count: assigned, employeeIds: dto.employeeIds });
    return { assigned };
  }

  async listLeads(actor: Principal, query: DialerLeadQueryDto) {
    const w = new Where();
    w.eq("l.company_id = ?", actor.companyId);
    if (!seesAll(actor)) {
      const empId = await this.employeeIdOf(actor);
      w.eq("l.assigned_employee_id = ?", empId);
    } else if (query.employeeId) {
      w.eq("l.assigned_employee_id = ?", query.employeeId);
    }
    w.eq("l.campaign_id = ?", query.campaignId);
    w.eq("l.status = ?", query.status);
    w.search(["l.name", "l.city", "l.phone_masked"], query.search);

    return paginate(this.sql, {
      select: `l.id, l.campaign_id, c.name AS campaign_name, l.assigned_employee_id, e.name AS assigned_employee_name,
               l.distributor_id, l.name, l.phone_masked, l.city, l.category, l.source, l.status,
               l.attempt_count, l.last_disposition, l.last_note, l.last_called_at, l.next_followup_at, l.version, l.created_at`,
      from: `leads.dialer_leads l
             JOIN leads.dialer_campaigns c ON c.id = l.campaign_id
             LEFT JOIN leads.employees e ON e.id = l.assigned_employee_id`,
      where: w,
      sorts: { createdAt: "l.created_at", attemptCount: "l.attempt_count", nextFollowupAt: "l.next_followup_at" },
      query,
      defaultOrder: "desc",
    });
  }

  async agentQueue(actor: Principal, campaignId?: string) {
    const empId = await this.employeeIdOf(actor);
    const params: unknown[] = [actor.companyId, empId];
    let campFilter = "";
    if (campaignId) {
      params.push(campaignId);
      campFilter = `AND l.campaign_id = $3`;
    }
    return this.sql.all(
      `SELECT l.id, l.campaign_id, c.name AS campaign_name, c.purpose, c.mask_numbers,
              c.enable_sequential_dial, c.sequential_countdown_sec, c.enable_recording,
              l.name, l.phone_masked, l.city, l.category, l.source, l.status,
              l.attempt_count, l.last_disposition, l.last_note, l.last_called_at, l.next_followup_at, l.version
         FROM leads.dialer_leads l
         JOIN leads.dialer_campaigns c ON c.id = l.campaign_id
        WHERE l.company_id = $1
          AND l.assigned_employee_id = $2
          AND c.status = 'active'
          AND l.status IN ('queued', 'attempted', 'connected', 'followup')
          AND NOT EXISTS (
            SELECT 1 FROM leads.dialer_dnc d WHERE d.company_id = l.company_id AND d.phone = l.phone AND d.active = true
          )
          ${campFilter}
        ORDER BY
          CASE WHEN l.next_followup_at IS NOT NULL AND l.next_followup_at <= now() THEN 0 ELSE 1 END,
          l.attempt_count ASC,
          l.created_at ASC
        LIMIT 100`,
      params,
    );
  }

  // ── DNC Management ─────────────────────────────────────────────────────────

  async listDnc(actor: Principal) {
    return this.sql.all(
      `SELECT id, phone, reason, source, created_by, active, created_at
         FROM leads.dialer_dnc
        WHERE company_id = $1 AND active = true
        ORDER BY created_at DESC`,
      [actor.companyId],
    );
  }

  async addDnc(actor: Principal, dto: CreateDncDto) {
    const phone = normalizePhone(dto.phone);
    const row = await this.sql.one(
      `INSERT INTO leads.dialer_dnc (id, company_id, phone, reason, source, created_by, active)
       VALUES (${NEW_ID}, $1, $2, $3, 'admin', $4, true)
       ON CONFLICT (company_id, phone) WHERE active = true
       DO UPDATE SET reason = coalesce(EXCLUDED.reason, leads.dialer_dnc.reason)
       RETURNING *`,
      [actor.companyId, phone, dto.reason ?? "Admin DNC", actor.id],
    );
    await this.sql.exec(
      `UPDATE leads.dialer_leads SET status = 'dnc', version = version + 1 WHERE company_id = $1 AND phone = $2 AND status <> 'dnc'`,
      [actor.companyId, phone],
    );
    await this.audit.log(actor, "dialer_dnc.add", "dialer_dnc", row!.id, null, row);
    return row;
  }

  async removeDnc(actor: Principal, id: string) {
    const existing = await this.sql.one(`SELECT * FROM leads.dialer_dnc WHERE id = $1 AND company_id = $2`, [id, actor.companyId]);
    if (!existing) throw new NotFoundException("DNC entry not found");
    await this.sql.exec(`UPDATE leads.dialer_dnc SET active = false WHERE id = $1 AND company_id = $2`, [id, actor.companyId]);
    await this.audit.log(actor, "dialer_dnc.remove", "dialer_dnc", id, existing, null);
    return { removed: true };
  }

  // ── Call Authorization, Single-Use Permit & Event Sync (SRS §10–11, §18) ──

  async authorizeCall(actor: Principal, dto: AuthorizeCallDto) {
    const empId = await this.employeeIdOf(actor);

    let targetPhone = "";
    let masked = "";
    let campaignId: string | null = dto.campaignId ?? null;
    const leadId: string | null = dto.leadId ?? null;
    let distributorId: string | null = null;

    if (dto.origin === "assigned") {
      if (!dto.leadId) throw new BadRequestException("leadId is required for assigned calls");
      const lead = await this.sql.one<{
        id: string;
        campaignId: string;
        assignedEmployeeId: string | null;
        distributorId: string | null;
        phone: string;
        phoneMasked: string;
        status: string;
      }>(`SELECT * FROM leads.dialer_leads WHERE id = $1 AND company_id = $2`, [dto.leadId, actor.companyId]);
      if (!lead) throw new NotFoundException("Dialer lead not found");
      if (!seesAll(actor) && lead.assignedEmployeeId !== empId) {
        throw new ForbiddenException("This lead is not assigned to you");
      }
      if (["dnc", "closed"].includes(lead.status)) {
        throw new UnprocessableEntityException({ code: "LEAD_INELIGIBLE", message: `Lead status is ${lead.status}` });
      }
      targetPhone = lead.phone;
      masked = lead.phoneMasked;
      campaignId = lead.campaignId;
      distributorId = lead.distributorId;
    } else {
      if (!dto.phone) throw new BadRequestException("phone is required for manual calls");
      targetPhone = normalizePhone(dto.phone);
      masked = maskPhone(targetPhone);
    }

    // Check campaign status and call window if linked to a campaign
    if (campaignId) {
      const camp = await this.sql.one<{
        id: string;
        status: string;
        callWindowStart: string;
        callWindowEnd: string;
        allowManualDial: boolean;
      }>(`SELECT * FROM leads.dialer_campaigns WHERE id = $1 AND company_id = $2`, [campaignId, actor.companyId]);
      if (!camp) throw new NotFoundException("Campaign not found");
      if (camp.status !== "active") {
        throw new UnprocessableEntityException({ code: "CAMPAIGN_PAUSED", message: "Campaign is not active" });
      }
      if (dto.origin === "manual" && !camp.allowManualDial) {
        throw new ForbiddenException({ code: "MANUAL_DIAL_DISABLED", message: "Manual dial is disabled for this campaign" });
      }
      const nowHhmm = currentIstHhmm();
      if (nowHhmm < camp.callWindowStart || nowHhmm > camp.callWindowEnd) {
        throw new UnprocessableEntityException({
          code: "OUTSIDE_CALL_WINDOW",
          message: `Calling allowed only between ${camp.callWindowStart} and ${camp.callWindowEnd} IST`,
        });
      }
    }

    // Check DNC suppression
    const dnc = await this.sql.one<{ id: string }>(
      `SELECT id FROM leads.dialer_dnc WHERE company_id = $1 AND phone = $2 AND active = true`,
      [actor.companyId, targetPhone],
    );
    if (dnc) {
      throw new UnprocessableEntityException({ code: "DNC_BLOCKED", message: "Contact is on the Do-Not-Contact list" });
    }

    // Idempotent check on attemptId
    const existingAttempt = await this.sql.one(`SELECT id, state FROM leads.dialer_call_attempts WHERE id = $1 AND company_id = $2`, [
      dto.attemptId,
      actor.companyId,
    ]);
    if (existingAttempt) {
      const existingPermit = await this.sql.one(
        `SELECT id, expires_at, status FROM leads.dialer_permits WHERE attempt_id = $1 AND company_id = $2`,
        [dto.attemptId, actor.companyId],
      );
      if (existingPermit) {
        return {
          callId: dto.attemptId,
          permitId: existingPermit.id,
          expiresAt: existingPermit.expiresAt,
          provider: "SIM",
          phoneMasked: masked,
        };
      }
    }

    const permitId = randomBytes(12).toString("hex");
    const expiresAt = new Date(Date.now() + 60_000).toISOString();

    await this.sql.tx(async (db) => {
      await db.exec(
        `INSERT INTO leads.dialer_permits
          (id, company_id, employee_id, lead_id, campaign_id, attempt_id, phone, origin, sim_account_id, status, expires_at)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, 'issued', $10)`,
        [permitId, actor.companyId, empId, leadId, campaignId, dto.attemptId, targetPhone, dto.origin, dto.simAccountId ?? null, expiresAt],
      );
      await db.exec(
        `INSERT INTO leads.dialer_call_attempts
          (id, company_id, employee_id, lead_id, campaign_id, distributor_id, permit_id, device_id, sim_account_id, origin, direction, phone_masked, state)
         VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, 'out', $11, 'permitted')
         ON CONFLICT (id) DO NOTHING`,
        [dto.attemptId, actor.companyId, empId, leadId, campaignId, distributorId, permitId, dto.deviceId ?? null, dto.simAccountId ?? null, dto.origin, masked],
      );
    });

    return {
      callId: dto.attemptId,
      permitId,
      expiresAt,
      provider: "SIM",
      phoneMasked: masked,
    };
  }

  async consumePermit(actor: Principal, permitId: string, dto: ConsumePermitDto) {
    const empId = await this.employeeIdOf(actor);
    const permit = await this.sql.one<{
      id: string;
      employeeId: string;
      leadId: string | null;
      campaignId: string | null;
      attemptId: string;
      phone: string;
      status: string;
      expiresAt: string;
    }>(`SELECT * FROM leads.dialer_permits WHERE id = $1 AND company_id = $2`, [permitId, actor.companyId]);

    if (!permit) throw new NotFoundException("Dial permit not found");
    if (permit.employeeId !== empId && !seesAll(actor)) throw new ForbiddenException("Permit belongs to another agent");
    if (permit.status !== "issued") throw new ConflictException({ code: "PERMIT_ALREADY_USED", message: `Permit is ${permit.status}` });
    if (new Date(permit.expiresAt).getTime() < Date.now()) {
      await this.sql.exec(`UPDATE leads.dialer_permits SET status = 'expired' WHERE id = $1`, [permitId]);
      throw new UnprocessableEntityException({ code: "PERMIT_EXPIRED", message: "Dial permit expired; request a fresh check" });
    }

    // Re-check DNC right before native launch
    const dnc = await this.sql.one(`SELECT id FROM leads.dialer_dnc WHERE company_id = $1 AND phone = $2 AND active = true`, [
      actor.companyId,
      permit.phone,
    ]);
    if (dnc) {
      await this.sql.exec(`UPDATE leads.dialer_permits SET status = 'denied', deny_reason = 'DNC_BLOCKED' WHERE id = $1`, [permitId]);
      throw new UnprocessableEntityException({ code: "DNC_BLOCKED", message: "Contact is on the Do-Not-Contact list" });
    }

    await this.sql.tx(async (db) => {
      const updated = await db.one(
        `UPDATE leads.dialer_permits SET status = 'consumed', consumed_at = now() WHERE id = $1 AND status = 'issued' RETURNING id`,
        [permitId],
      );
      if (!updated) throw new ConflictException("Permit already consumed");
      await db.exec(
        `UPDATE leads.dialer_call_attempts SET state = 'launch_requested', device_id = coalesce($2, device_id), sim_account_id = coalesce($3, sim_account_id) WHERE id = $1 AND company_id = $4`,
        [permit.attemptId, dto.deviceId ?? null, dto.simAccountId ?? null, actor.companyId],
      );
    });

    return {
      launchAllowed: true,
      attemptId: permit.attemptId,
      phone: permit.phone,
      expiresInSec: 10,
    };
  }

  async syncEvents(actor: Principal, dto: SyncEventsBatchDto) {
    const empId = await this.employeeIdOf(actor);
    const acks: { eventId: string; status: string }[] = [];

    await this.sql.tx(async (db) => {
      for (const ev of dto.events) {
        const attempt = await db.one<{ id: string; employeeId: string; state: string }>(
          `SELECT id, employee_id, state FROM leads.dialer_call_attempts WHERE id = $1 AND company_id = $2`,
          [ev.attemptId, actor.companyId],
        );
        if (!attempt || (attempt.employeeId !== empId && !seesAll(actor))) {
          acks.push({ eventId: ev.eventId, status: "REJECTED_UNKNOWN_ATTEMPT" });
          continue;
        }

        const inserted = await db.one(
          `INSERT INTO leads.dialer_call_events (id, company_id, attempt_id, event_id, device_id, local_seq, event_type, captured_at, payload)
           VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7::timestamptz, $8::jsonb)
           ON CONFLICT (company_id, event_id) DO NOTHING
           RETURNING id`,
          [actor.companyId, ev.attemptId, ev.eventId, dto.deviceId, ev.localSeq, ev.eventType, ev.capturedAt, JSON.stringify(ev.payload ?? {})],
        );

        if (inserted) {
          const duration = typeof ev.payload?.durationSec === "number" ? ev.payload.durationSec : null;
          let nextState: string | null = null;
          if (ev.eventType === "CALL_OBSERVED") nextState = "observed";
          else if (ev.eventType === "CALL_ENDED") nextState = "ended";
          else if (ev.eventType === "CALL_FAILED") nextState = "failed";
          else if (ev.eventType === "CALL_CANCELLED") nextState = "cancelled";

          await db.exec(
            `UPDATE leads.dialer_call_attempts
                SET state = coalesce($3, state),
                    duration_sec = coalesce($4, duration_sec),
                    ended_at = CASE WHEN $5 IN ('CALL_ENDED', 'CALL_FAILED', 'CALL_CANCELLED') THEN coalesce(ended_at, $6::timestamptz) ELSE ended_at END,
                    synced_at = now()
              WHERE id = $1 AND company_id = $2`,
            [ev.attemptId, actor.companyId, nextState, duration, ev.eventType, ev.capturedAt],
          );
        }
        acks.push({ eventId: ev.eventId, status: "ACCEPTED" });
      }
    });

    return { acks };
  }

  async saveDisposition(actor: Principal, attemptId: string, dto: SaveDispositionDto) {
    const empId = await this.employeeIdOf(actor);
    const attempt = await this.sql.one<{
      id: string;
      employeeId: string;
      leadId: string | null;
      permitId: string | null;
      durationSec: number | null;
    }>(`SELECT * FROM leads.dialer_call_attempts WHERE id = $1 AND company_id = $2`, [attemptId, actor.companyId]);

    if (!attempt) throw new NotFoundException("Call attempt not found");
    if (attempt.employeeId !== empId && !seesAll(actor)) throw new ForbiddenException("Cannot save disposition for another agent's call");

    const techResult =
      dto.technicalResult ??
      ((dto.durationSec ?? attempt.durationSec ?? 0) > 0 ? "connected_evidence" : "unknown");

    const updated = await this.sql.tx(async (db) => {
      const row = await db.one(
        `UPDATE leads.dialer_call_attempts
            SET state = 'reconciled',
                technical_result = $3,
                disposition_code = $4,
                notes = coalesce($5, notes),
                duration_sec = coalesce($6, duration_sec),
                next_followup_at = $7::timestamptz,
                ended_at = coalesce(ended_at, now()),
                synced_at = now()
          WHERE id = $1 AND company_id = $2
          RETURNING *`,
        [
          attemptId,
          actor.companyId,
          techResult,
          dto.dispositionCode,
          dto.notes ?? null,
          dto.durationSec ?? null,
          dto.nextFollowupAt ?? null,
        ],
      );

      if (attempt.leadId) {
        let leadStatus = "attempted";
        if (dto.dispositionCode === "dnc_request") leadStatus = "dnc";
        else if (dto.dispositionCode === "converted_reported") leadStatus = "converted";
        else if (dto.dispositionCode === "follow_up" || dto.nextFollowupAt) leadStatus = "followup";
        else if (techResult === "connected_evidence") leadStatus = "connected";

        await db.exec(
          `UPDATE leads.dialer_leads
              SET attempt_count = attempt_count + 1,
                  status = $3,
                  last_disposition = $4,
                  last_note = coalesce($5, last_note),
                  last_called_at = now(),
                  next_followup_at = $6::timestamptz,
                  version = version + 1
            WHERE id = $1 AND company_id = $2`,
          [attempt.leadId, actor.companyId, leadStatus, dto.dispositionCode, dto.notes ?? null, dto.nextFollowupAt ?? null],
        );
      }

      if (dto.dispositionCode === "dnc_request" && attempt.permitId) {
        const permit = await db.one<{ phone: string }>(`SELECT phone FROM leads.dialer_permits WHERE id = $1`, [attempt.permitId]);
        if (permit?.phone) {
          await db.exec(
            `INSERT INTO leads.dialer_dnc (id, company_id, phone, reason, source, created_by, active)
             VALUES (${NEW_ID}, $1, $2, $3, 'agent_disposition', $4, true)
             ON CONFLICT (company_id, phone) WHERE active = true DO NOTHING`,
            [actor.companyId, permit.phone, dto.notes ?? "Agent DNC request", actor.id],
          );
        }
      }

      return row;
    });

    return updated;
  }

  // ── Call History & KPI Summary ─────────────────────────────────────────────

  async listCalls(actor: Principal, query: DialerCallQueryDto) {
    const w = new Where();
    w.eq("a.company_id = ?", actor.companyId);
    if (!seesAll(actor)) w.eq("a.employee_id = ?", await this.employeeIdOf(actor));
    else if (query.employeeId) w.eq("a.employee_id = ?", query.employeeId);
    w.eq("a.campaign_id = ?", query.campaignId);
    w.eq("a.disposition_code = ?", query.dispositionCode);
    w.eq("a.started_at >= ?::timestamptz", query.from);
    w.eq("a.started_at <= ?::timestamptz", query.to);

    return paginate(this.sql, {
      select: `a.id, a.employee_id, e.name AS employee_name, a.lead_id, l.name AS lead_name,
               a.campaign_id, c.name AS campaign_name, a.origin, a.direction, a.phone_masked,
               a.state, a.technical_result, a.disposition_code, a.notes, a.duration_sec,
               a.started_at, a.ended_at, a.next_followup_at`,
      from: `leads.dialer_call_attempts a
             JOIN leads.employees e ON e.id = a.employee_id
             LEFT JOIN leads.dialer_leads l ON l.id = a.lead_id
             LEFT JOIN leads.dialer_campaigns c ON c.id = a.campaign_id`,
      where: w,
      sorts: { startedAt: "a.started_at", durationSec: "a.duration_sec" },
      query,
      defaultOrder: "desc",
    });
  }

  async summary(actor: Principal) {
    const isManager = seesAll(actor);
    const empId = isManager ? null : await this.employeeIdOf(actor);
    const scopeSql = isManager ? `company_id = $1` : `company_id = $1 AND employee_id = $2`;
    const params = isManager ? [actor.companyId] : [actor.companyId, empId];

    const stats = await this.sql.one<{
      totalCalls: number;
      connectedCalls: number;
      unknownCalls: number;
      talkTimeSec: number;
      todayCalls: number;
    }>(
      `SELECT count(*)::int AS total_calls,
              count(*) FILTER (WHERE technical_result = 'connected_evidence')::int AS connected_calls,
              count(*) FILTER (WHERE technical_result = 'unknown' OR technical_result IS NULL)::int AS unknown_calls,
              coalesce(sum(duration_sec), 0)::int AS talk_time_sec,
              count(*) FILTER (WHERE started_at >= ((now() AT TIME ZONE 'Asia/Kolkata')::date)::timestamp AT TIME ZONE 'Asia/Kolkata')::int AS today_calls
         FROM leads.dialer_call_attempts
        WHERE ${scopeSql} AND state <> 'cancelled'`,
      params,
    );

    const campaigns = await this.sql.one<{ activeCampaigns: number }>(
      `SELECT count(*) FILTER (WHERE status = 'active')::int AS active_campaigns FROM leads.dialer_campaigns WHERE company_id = $1`,
      [actor.companyId],
    );

    const dnc = await this.sql.one<{ dncCount: number }>(
      `SELECT count(*)::int AS dnc_count FROM leads.dialer_dnc WHERE company_id = $1 AND active = true`,
      [actor.companyId],
    );

    const total = stats?.totalCalls ?? 0;
    const connected = stats?.connectedCalls ?? 0;
    return {
      totalCalls: total,
      todayCalls: stats?.todayCalls ?? 0,
      connectedCalls: connected,
      unknownCalls: stats?.unknownCalls ?? 0,
      connectionRate: total > 0 ? Math.round((connected / total) * 100) : 0,
      talkTimeSec: stats?.talkTimeSec ?? 0,
      activeCampaigns: campaigns?.activeCampaigns ?? 0,
      dncCount: dnc?.dncCount ?? 0,
    };
  }

  // ── P1: CSV Export, Live Presence, Pipelines & Opportunities, Recordings, Webhook ──

  async exportCallsCsv(actor: Principal, query: DialerCallQueryDto): Promise<string> {
    const paged = await this.listCalls(actor, { ...query, page: 1, limit: 100 });
    const header = ["Started At", "Agent", "Lead", "Phone", "Origin", "Tech Result", "Disposition", "Duration (s)", "Notes"].map(csvEscape).join(",");
    const rows = paged.items.map((r: any) =>
      [r.startedAt, r.employeeName, r.leadName ?? "Manual", r.phoneMasked, r.origin, r.technicalResult ?? "", r.dispositionCode ?? "", r.durationSec ?? 0, r.notes ?? ""]
        .map(csvEscape)
        .join(","),
    );
    return [header, ...rows].join("\n");
  }

  async presenceHeartbeat(actor: Principal, dto: PresenceHeartbeatDto) {
    const empId = await this.employeeIdOf(actor);
    return this.sql.one(
      `INSERT INTO leads.dialer_agent_presence (id, company_id, employee_id, status, active_attempt_id, last_heartbeat_at)
       VALUES (${NEW_ID}, $1, $2, $3, $4, now())
       ON CONFLICT (company_id, employee_id)
       DO UPDATE SET status = EXCLUDED.status, active_attempt_id = EXCLUDED.active_attempt_id, last_heartbeat_at = now()
       RETURNING *`,
      [actor.companyId, empId, dto.status, dto.activeAttemptId ?? null],
    );
  }

  async listPresence(actor: Principal) {
    return this.sql.all(
      `SELECT p.employee_id, e.name AS employee_name, p.status, p.active_attempt_id, p.last_heartbeat_at,
              (now() - p.last_heartbeat_at) > interval '90 seconds' AS is_stale
         FROM leads.dialer_agent_presence p
         JOIN leads.employees e ON e.id = p.employee_id
        WHERE p.company_id = $1
        ORDER BY p.last_heartbeat_at DESC`,
      [actor.companyId],
    );
  }

  async listPipelines(actor: Principal) {
    let rows = await this.sql.all(`SELECT * FROM leads.dialer_pipelines WHERE company_id = $1 AND active = true ORDER BY created_at ASC`, [actor.companyId]);
    if (!rows.length) {
      const def = await this.sql.one(
        `INSERT INTO leads.dialer_pipelines (id, company_id, name) VALUES (${NEW_ID}, $1, 'Default Sales Pipeline') RETURNING *`,
        [actor.companyId],
      );
      if (def) rows = [def];
    }
    return rows;
  }

  async createPipeline(actor: Principal, dto: CreatePipelineDto) {
    return this.sql.one(`INSERT INTO leads.dialer_pipelines (id, company_id, name) VALUES (${NEW_ID}, $1, $2) RETURNING *`, [actor.companyId, dto.name]);
  }

  async listOpportunities(actor: Principal) {
    const isManager = seesAll(actor);
    const empId = isManager ? null : await this.employeeIdOf(actor);
    return this.sql.all(
      `SELECT o.*, p.name AS pipeline_name, l.name AS lead_name, l.phone_masked, e.name AS owner_name
         FROM leads.dialer_opportunities o
         JOIN leads.dialer_pipelines p ON p.id = o.pipeline_id
         LEFT JOIN leads.dialer_leads l ON l.id = o.lead_id
         LEFT JOIN leads.employees e ON e.id = o.owner_employee_id
        WHERE o.company_id = $1 ${isManager ? "" : "AND o.owner_employee_id = $2"}
        ORDER BY o.updated_at DESC`,
      isManager ? [actor.companyId] : [actor.companyId, empId],
    );
  }

  async createOpportunity(actor: Principal, dto: CreateOpportunityDto) {
    const empId = actor.employeeId ?? null;
    return this.sql.one(
      `INSERT INTO leads.dialer_opportunities (id, company_id, pipeline_id, lead_id, owner_employee_id, title, amount, currency)
       VALUES (${NEW_ID}, $1, $2, $3, $4, $5, $6, $7) RETURNING *`,
      [actor.companyId, dto.pipelineId, dto.leadId ?? null, empId, dto.title, dto.amount, dto.currency ?? "INR"],
    );
  }

  async updateOpportunityStage(actor: Principal, id: string, dto: UpdateOpportunityStageDto) {
    const existing = await this.sql.one(`SELECT * FROM leads.dialer_opportunities WHERE id = $1 AND company_id = $2`, [id, actor.companyId]);
    if (!existing) throw new NotFoundException("Opportunity not found");
    const status = dto.status ?? (dto.stageCode === "won" ? "won" : dto.stageCode === "lost" ? "lost" : "open");
    const row = await this.sql.one(
      `UPDATE leads.dialer_opportunities
          SET stage_code = $3, status = $4, won_ref = coalesce($5, won_ref), lost_reason = coalesce($6, lost_reason)
        WHERE id = $1 AND company_id = $2 RETURNING *`,
      [id, actor.companyId, dto.stageCode, status, dto.wonRef ?? null, dto.lostReason ?? null],
    );
    await this.audit.log(actor, "dialer_opportunity.stage", "dialer_opportunity", id, existing, row);
    return row;
  }

  async saveRecording(actor: Principal, attemptId: string, dto: SaveRecordingDto) {
    const empId = await this.employeeIdOf(actor);
    if (!dto.consentConfirmed) throw new ForbiddenException("Recording requires verified consent");
    const attempt = await this.sql.one<{ id: string; campaignId: string | null }>(
      `SELECT id, campaign_id FROM leads.dialer_call_attempts WHERE id = $1 AND company_id = $2`,
      [attemptId, actor.companyId],
    );
    if (!attempt) throw new NotFoundException("Call attempt not found");
    if (attempt.campaignId) {
      const camp = await this.sql.one<{ enableRecording: boolean }>(`SELECT enable_recording FROM leads.dialer_campaigns WHERE id = $1`, [attempt.campaignId]);
      if (!camp?.enableRecording) throw new ForbiddenException("Recording is disabled for this campaign");
    }
    return this.sql.one(
      `INSERT INTO leads.dialer_recordings (id, company_id, attempt_id, employee_id, object_key, duration_sec, consent_confirmed)
       VALUES (${NEW_ID}, $1, $2, $3, $4, $5, true) RETURNING *`,
      [actor.companyId, attemptId, empId, dto.objectKey, dto.durationSec],
    );
  }

  async listRecordings(actor: Principal) {
    return this.sql.all(
      `SELECT r.*, a.phone_masked, e.name AS employee_name
         FROM leads.dialer_recordings r
         JOIN leads.dialer_call_attempts a ON a.id = r.attempt_id
         JOIN leads.employees e ON e.id = r.employee_id
        WHERE r.company_id = $1 AND r.status = 'ready'
        ORDER BY r.created_at DESC LIMIT 100`,
      [actor.companyId],
    );
  }

  async webhookImportLead(actor: Principal, campaignId: string, item: DialerLeadItemDto) {
    return this.importLeads(actor, { campaignId, leads: [{ ...item, source: item.source ?? "webhook" }] });
  }
}
