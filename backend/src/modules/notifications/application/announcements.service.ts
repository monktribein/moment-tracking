import { BadRequestException, Injectable } from "@nestjs/common";
import { SqlService } from "../../../database/sql/sql.service";
import { NotificationCenterService } from "./notification-center.service";

export interface AnnouncementInput {
  title: string;
  body?: string;
  /** lead_users roles to reach; empty = every active user of the company. */
  roles?: string[];
}

export interface AnnouncementAuthor {
  id?: string | null;
  name: string;
}

/** Admin announcements: one record, plus a notification (and push) for each recipient. */
@Injectable()
export class AnnouncementsService {
  constructor(
    private readonly sql: SqlService,
    private readonly center: NotificationCenterService,
  ) {}

  async create(companyId: string, input: AnnouncementInput, author: AnnouncementAuthor) {
    const title = input.title.trim();
    if (!title) throw new BadRequestException("Title is required");
    const roles = [...new Set((input.roles ?? []).map((r) => r.trim()).filter(Boolean))];
    const recipients = await this.sql.all<{ id: string }>(
      `SELECT id FROM leads.lead_users
        WHERE company_id = $1 AND coalesce(status, 'active') = 'active' AND coalesce(is_active, true)
          AND (cardinality($2::text[]) = 0 OR role = ANY($2::text[]))`,
      [companyId, roles],
    );
    const row = await this.sql.one<{ id: string; createdAt: Date }>(
      `INSERT INTO leads.announcements (company_id, title, body, roles, recipient_count, created_by_id, created_by_name)
       VALUES ($1, $2, $3, $4::text[], $5, $6, $7) RETURNING id, created_at`,
      [companyId, title, (input.body ?? "").trim(), roles, recipients.length, author.id ?? null, author.name ?? ""],
    );
    await this.center.notifyUsers({
      companyId,
      userIds: recipients.map((r) => r.id),
      event: "admin_announcement",
      title,
      body: (input.body ?? "").trim(),
      entity: "announcement",
      entityId: row!.id,
    });
    return { id: row!.id, title, body: (input.body ?? "").trim(), roles, recipientCount: recipients.length, createdAt: row!.createdAt };
  }

  async list(companyId: string, page = 1, limit = 20) {
    const safeLimit = Math.min(Math.max(limit, 1), 100);
    const offset = (Math.max(page, 1) - 1) * safeLimit;
    const items = await this.sql.all(
      `SELECT id, title, body, roles, recipient_count, created_by_name, created_at FROM leads.announcements
        WHERE company_id = $1 ORDER BY created_at DESC, id DESC LIMIT $2 OFFSET $3`,
      [companyId, safeLimit, offset],
    );
    const total = (await this.sql.one<{ n: number }>(`SELECT count(*)::int AS n FROM leads.announcements WHERE company_id = $1`, [companyId]))?.n ?? 0;
    return { items, page: Math.max(page, 1), limit: safeLimit, total };
  }
}
