import { BadRequestException, ConflictException, Injectable, NotFoundException } from "@nestjs/common";
import { guarded, todayIst } from "../../../common/eco/http";
import { paginate, Where } from "../../../common/eco/pagination";
import { type Db, SqlService } from "../../../database/sql/sql.service";
import { AuditService } from "../../audit/application/audit.service";
import { WhatsAppService } from "../../notifications/application/whatsapp.service";
import type { Principal } from "../../rbac/domain/principal";
import { nextShipmentStatus, type ShipmentAction } from "../domain/shipment-state";
import type { DeliverDto, DispatchDto, ReasonDto, ShipmentQueryDto, TransferDto } from "../presentation/logistics.dto";
import { createShipmentForRequest, logisticsUserIds, logShipment } from "./shipment-ledger";

interface ShipmentRow {
  id: string;
  companyId: string;
  shipmentNo: string;
  requestId: string;
  distributorId: string;
  status: string;
  assignedTo: string | null;
  requestNo: string;
  distributorName: string;
  distributorUserId: string | null;
  creatorUserId: string;
}

const LOCK_SQL = `SELECT s.*, r.request_no, r.creator_user_id, d.firm_name AS distributor_name, d.user_id AS distributor_user_id
  FROM leads.shipments s JOIN leads.purchase_requests r ON r.id = s.request_id JOIN leads.distributors d ON d.id = s.distributor_id`;

/** What shipment_logs.action records for each action (its CHECK lists these). */
const LOG_ACTION: Record<ShipmentAction, string> = { dispatch: "dispatched", update: "updated", deliver: "delivered", reject: "rejected", redispatch: "redispatch", transfer: "transferred", cancel: "cancelled" };

const PAST: Record<ShipmentAction, string> = { dispatch: "dispatched", update: "updated", deliver: "delivered", reject: "rejected", redispatch: "sent again", transfer: "transferred", cancel: "cancelled" };

/**
 * Logistics: approved orders become shipments the logistics team dispatches, delivers, rejects,
 * transfers to a colleague or cancels. Every step is locked, checked against the state machine,
 * logged (shipment_logs) and audited.
 */
@Injectable()
export class LogisticsService {
  constructor(
    private readonly sql: SqlService,
    private readonly audit: AuditService,
    private readonly whatsapp: WhatsAppService,
  ) {}

  // ------------------------------------------------------------------- reads
  /** Headcounts for the dashboard: by status, today's work, overdue deliveries, and what is on my plate. */
  async summary(actor: Principal) {
    const today = todayIst();
    const row = await this.sql.one<Record<string, number>>(
      `SELECT count(*)::int AS total,
              count(*) FILTER (WHERE status = 'pending')::int AS pending,
              count(*) FILTER (WHERE status = 'dispatched')::int AS dispatched,
              count(*) FILTER (WHERE status = 'delivered')::int AS delivered,
              count(*) FILTER (WHERE status = 'rejected')::int AS rejected,
              count(*) FILTER (WHERE status = 'cancelled')::int AS cancelled,
              count(*) FILTER (WHERE status = 'dispatched' AND expected_date < $2)::int AS overdue,
              count(*) FILTER (WHERE (dispatched_at AT TIME ZONE 'Asia/Kolkata')::date = $2::date)::int AS dispatched_today,
              count(*) FILTER (WHERE status = 'delivered' AND (delivered_at AT TIME ZONE 'Asia/Kolkata')::date = $2::date)::int AS delivered_today,
              count(*) FILTER (WHERE assigned_to = $3 AND status IN ('pending', 'dispatched', 'rejected'))::int AS mine_open
         FROM leads.shipments WHERE company_id = $1`,
      [actor.companyId, today, actor.employeeId ?? "none"],
    );
    const trend = await this.sql.all(
      `SELECT to_char((dispatched_at AT TIME ZONE 'Asia/Kolkata')::date, 'YYYY-MM-DD') AS day, count(*)::int AS dispatched
         FROM leads.shipments WHERE company_id = $1 AND dispatched_at >= now() - interval '14 days'
        GROUP BY 1 ORDER BY 1`,
      [actor.companyId],
    );
    return { counts: row, trend };
  }

  async list(actor: Principal, query: ShipmentQueryDto) {
    const where = new Where().eq("s.company_id = ?", actor.companyId).eq("s.status = ?", query.status).eq("s.assigned_to = ?", query.assignedTo).eq("s.distributor_id = ?", query.distributorId);
    if (query.mine) where.eq("s.assigned_to = ?", actor.employeeId ?? "none");
    if (query.unassigned) where.raw("s.assigned_to IS NULL");
    where.eq("s.created_at >= (?::date)::timestamptz", query.from).eq("s.created_at < ((?::date) + 1)::timestamptz", query.to);
    where.search(["s.shipment_no", "r.request_no", "d.firm_name", "s.tracking_no", "s.vehicle_no"], query.search);
    return paginate(this.sql, {
      select: `s.id, s.shipment_no, s.request_id, r.request_no, s.distributor_id, d.firm_name AS distributor_name, d.city AS distributor_city, s.status,
        s.assigned_to, e.name AS assigned_name, s.transporter, s.vehicle_no, s.tracking_no, s.expected_date, s.dispatched_at, s.delivered_at, s.created_at, s.updated_at,
        (SELECT count(*)::int FROM leads.purchase_request_items i WHERE i.request_id = s.request_id) AS item_count,
        (SELECT coalesce(sum(i.quantity), 0)::int FROM leads.purchase_request_items i WHERE i.request_id = s.request_id) AS total_quantity`,
      from: `leads.shipments s JOIN leads.purchase_requests r ON r.id = s.request_id JOIN leads.distributors d ON d.id = s.distributor_id LEFT JOIN leads.employees e ON e.id = s.assigned_to`,
      where,
      sorts: { createdAt: "s.created_at", shipmentNo: "s.shipment_no", status: "s.status", dispatchedAt: "s.dispatched_at", expectedDate: "s.expected_date" },
      query,
      tiebreak: "s.id",
    });
  }

  async get(actor: Principal, id: string, db: Db = this.sql) {
    const header = await db.one<any>(
      `SELECT s.*, r.request_no, r.status AS request_status, r.remarks AS request_remarks, r.approved_at, au.name AS approved_by_name,
              d.firm_name AS distributor_name, d.distributor_code, d.contact_person AS distributor_contact, d.mobile AS distributor_mobile,
              d.address AS distributor_address, d.city AS distributor_city, d.state AS distributor_state, d.pin AS distributor_pin,
              e.name AS assigned_name, e.mobile AS assigned_mobile
         FROM leads.shipments s
         JOIN leads.purchase_requests r ON r.id = s.request_id
         JOIN leads.distributors d ON d.id = s.distributor_id
         LEFT JOIN leads.employees e ON e.id = s.assigned_to
         LEFT JOIN leads.lead_users au ON au.id = r.approved_by
        WHERE s.id = $1 AND s.company_id = $2`,
      [id, actor.companyId],
    );
    if (!header) throw new NotFoundException("Shipment not found");
    const [items, logs] = await Promise.all([
      db.all(`SELECT id, product_id, product_snapshot, quantity, remarks FROM leads.purchase_request_items WHERE request_id = $1 ORDER BY created_at, id`, [header.requestId]),
      db.all(`SELECT l.id, l.action, l.from_status, l.to_status, l.note, l.details, l.at, u.name AS actor_name FROM leads.shipment_logs l LEFT JOIN leads.lead_users u ON u.id = l.actor_id WHERE l.shipment_id = $1 ORDER BY l.at, l.id`, [id]),
    ]);
    return { ...header, items, logs };
  }

  /** Who a shipment can be assigned or transferred to: active employees whose role can handle shipments. */
  async staff(actor: Principal) {
    return this.sql.all(
      `SELECT DISTINCT e.id, e.name, e.mobile, e.employee_code, r.name AS role_name,
              (SELECT count(*)::int FROM leads.shipments s WHERE s.assigned_to = e.id AND s.status IN ('pending', 'dispatched', 'rejected')) AS open_shipments
         FROM leads.employees e
         JOIN leads.roles r ON r.id = e.role_id
         JOIN leads.role_permissions rp ON rp.role_id = r.id
         JOIN leads.permissions p ON p.id = rp.permission_id AND p.code = 'logistics.manage'
        WHERE e.company_id = $1 AND e.is_active ORDER BY e.name`,
      [actor.companyId],
    );
  }

  /** Approved orders that have no live shipment (e.g. the last one was cancelled): the admin can queue them again. */
  async awaiting(actor: Principal) {
    return this.sql.all(
      `SELECT r.id, r.request_no, d.firm_name AS distributor_name, r.approved_at
         FROM leads.purchase_requests r JOIN leads.distributors d ON d.id = r.distributor_id
        WHERE r.company_id = $1 AND r.status IN ('approved', 'processed')
          AND NOT EXISTS (SELECT 1 FROM leads.shipments s WHERE s.request_id = r.id AND s.status <> 'cancelled')
        ORDER BY r.approved_at DESC LIMIT 100`,
      [actor.companyId],
    );
  }

  // ------------------------------------------------------------------ writes
  /** Queues an approved order again (its previous shipment was cancelled). Admin only. */
  async create(actor: Principal, requestId: string, note?: string) {
    const created = await guarded(
      () =>
        this.sql.tx(async (db) => {
          const r = await db.one<{ id: string; status: string; distributorId: string; requestNo: string }>(
            `SELECT id, status, distributor_id, request_no FROM leads.purchase_requests WHERE id = $1 AND company_id = $2 FOR UPDATE`,
            [requestId, actor.companyId],
          );
          if (!r) throw new NotFoundException("Purchase request not found");
          if (!["approved", "processed"].includes(r.status)) throw new ConflictException("Only an approved order can be sent to logistics");
          const s = await createShipmentForRequest(db, actor, { id: r.id, companyId: actor.companyId, distributorId: r.distributorId }, note || "Sent to logistics again");
          if (!s) throw new ConflictException("This order already has a shipment in progress");
          await this.audit.log(actor, "shipment.created", "shipment", s.id, null, { requestId, shipmentNo: s.shipmentNo }, note ?? null, db);
          return { ...s, requestNo: r.requestNo };
        }),
      "This order already has a shipment in progress",
    );
    await this.announceNew(actor.companyId, created.id, created.shipmentNo, created.requestNo);
    return this.get(actor, created.id);
  }

  /** Tells the logistics team a new shipment is waiting. Never fails the action. */
  async announceNew(companyId: string, shipmentId: string, shipmentNo: string, requestNo: string): Promise<void> {
    const users = await logisticsUserIds(this.sql, companyId).catch(() => []);
    await this.whatsapp.notifyUsers(users, { companyId, event: "shipment_assigned", title: "New order to dispatch", body: `${shipmentNo} · order ${requestNo}`, entity: "shipment", entityId: shipmentId });
  }

  /** Locks the shipment, checks the transition, applies it, logs and audits it. */
  private async transition(
    actor: Principal,
    id: string,
    action: ShipmentAction,
    note: string | null,
    apply: (db: Db, s: ShipmentRow, next: string) => Promise<Record<string, unknown> | void>,
  ) {
    return guarded(() =>
      this.sql.tx(async (db) => {
        const s = await db.one<ShipmentRow>(`${LOCK_SQL} WHERE s.id = $1 AND s.company_id = $2 FOR UPDATE OF s`, [id, actor.companyId]);
        if (!s) throw new NotFoundException("Shipment not found");
        const next = nextShipmentStatus(s.status, action);
        if (!next) throw new ConflictException(`The shipment is ${s.status} and cannot be ${PAST[action]}`);
        const details = (await apply(db, s, next)) ?? null;
        if (next !== s.status) await db.exec(`UPDATE leads.shipments SET status = $2 WHERE id = $1`, [id, next]);
        await logShipment(db, actor, s, LOG_ACTION[action], s.status, next, note, details);
        await this.audit.log(actor, `shipment.${action}`, "shipment", id, { status: s.status, assignedTo: s.assignedTo }, { status: next, ...(details ?? {}) }, note, db);
        return { s, detail: await this.get(actor, id, db) };
      }),
    );
  }

  private dispatchFields(dto: DispatchDto) {
    return {
      transporter: dto.transporter ?? null,
      vehicleNo: dto.vehicleNo ? dto.vehicleNo.toUpperCase() : null,
      driverName: dto.driverName ?? null,
      driverPhone: dto.driverPhone ?? null,
      trackingNo: dto.trackingNo ?? null,
      expectedDate: dto.expectedDate ?? null,
    };
  }

  /** pending -> dispatched, with the transporter / vehicle details. The dispatcher takes the shipment if nobody had it. */
  async dispatch(actor: Principal, id: string, dto: DispatchDto) {
    if (!dto.transporter && !dto.vehicleNo && !dto.trackingNo) throw new BadRequestException("Enter the transporter, vehicle number or tracking (LR/AWB) number");
    if (dto.expectedDate && dto.expectedDate < todayIst()) throw new BadRequestException("The expected delivery date cannot be in the past");
    const f = this.dispatchFields(dto);
    const out = await this.transition(actor, id, "dispatch", dto.note ?? null, async (db) => {
      await db.exec(
        `UPDATE leads.shipments SET transporter = $2, vehicle_no = $3, driver_name = $4, driver_phone = $5, tracking_no = $6, expected_date = $7, dispatch_note = $8,
                dispatched_at = now(), dispatched_by = $9, assigned_to = coalesce(assigned_to, $10) WHERE id = $1`,
        [id, f.transporter, f.vehicleNo, f.driverName, f.driverPhone, f.trackingNo, f.expectedDate, dto.note ?? null, actor.id, actor.employeeId],
      );
      return f;
    });
    const s = out.s;
    const body = `${s.requestNo}${f.trackingNo ? ` · LR/AWB ${f.trackingNo}` : ""}${f.vehicleNo ? ` · vehicle ${f.vehicleNo}` : ""}${f.expectedDate ? ` · expected ${f.expectedDate}` : ""}`;
    await this.whatsapp.notifyUsers([s.distributorUserId ?? "", s.creatorUserId], { companyId: s.companyId, event: "order_dispatched", title: "Order dispatched", body, entity: "purchase_request", entityId: s.requestId });
    return out.detail;
  }

  /** Corrects the dispatch details (vehicle changed, new tracking number ...) of a dispatched shipment. */
  async updateDispatch(actor: Principal, id: string, dto: DispatchDto) {
    if (dto.expectedDate && dto.expectedDate < todayIst()) throw new BadRequestException("The expected delivery date cannot be in the past");
    const out = await this.transition(actor, id, "update", dto.note ?? null, async (db) => {
      await db.exec(
        `UPDATE leads.shipments SET transporter = coalesce($2, transporter), vehicle_no = coalesce($3, vehicle_no), driver_name = coalesce($4, driver_name),
                driver_phone = coalesce($5, driver_phone), tracking_no = coalesce($6, tracking_no), expected_date = coalesce($7, expected_date) WHERE id = $1`,
        [id, dto.transporter ?? null, dto.vehicleNo?.toUpperCase() ?? null, dto.driverName ?? null, dto.driverPhone ?? null, dto.trackingNo ?? null, dto.expectedDate ?? null],
      );
      return Object.fromEntries(Object.entries(this.dispatchFields(dto)).filter(([, v]) => v !== null));
    });
    return out.detail;
  }

  /** dispatched -> delivered, with who received it. */
  async deliver(actor: Principal, id: string, dto: DeliverDto) {
    const out = await this.transition(actor, id, "deliver", dto.note ?? null, async (db) => {
      await db.exec(`UPDATE leads.shipments SET delivered_at = now(), delivered_by = $2, received_by = $3, delivery_note = $4 WHERE id = $1`, [id, actor.id, dto.receivedBy, dto.note ?? null]);
      return { receivedBy: dto.receivedBy };
    });
    const s = out.s;
    await this.whatsapp.notifyUsers([s.distributorUserId ?? "", s.creatorUserId], { companyId: s.companyId, event: "order_delivered", title: "Order delivered", body: `${s.requestNo} · received by ${dto.receivedBy}`, entity: "purchase_request", entityId: s.requestId });
    return out.detail;
  }

  /** pending | dispatched -> rejected (refused at delivery, damaged, wrong address ...). A reason is required. */
  async reject(actor: Principal, id: string, dto: ReasonDto) {
    const out = await this.transition(actor, id, "reject", dto.reason, async (db) => {
      await db.exec(`UPDATE leads.shipments SET rejected_at = now(), rejection_reason = $2 WHERE id = $1`, [id, dto.reason]);
    });
    await this.tellStopped(out.s, "shipment_rejected", dto.reason);
    return out.detail;
  }

  /** rejected -> pending: the shipment goes back in the queue to be dispatched again. */
  async redispatch(actor: Principal, id: string, note?: string) {
    const out = await this.transition(actor, id, "redispatch", note ?? null, async (db) => {
      await db.exec(`UPDATE leads.shipments SET dispatched_at = NULL, dispatched_by = NULL, expected_date = NULL WHERE id = $1`, [id]);
    });
    return out.detail;
  }

  /** The distributor (and who placed the order) hears that the goods are not coming as planned, and why. */
  private async tellStopped(s: ShipmentRow, event: "shipment_rejected" | "shipment_cancelled", reason: string): Promise<void> {
    await this.whatsapp.notifyUsers([s.distributorUserId ?? "", s.creatorUserId], { companyId: s.companyId, event, title: event === "shipment_rejected" ? "Delivery failed" : "Shipment cancelled", body: `${s.requestNo} · ${reason}`, entity: "purchase_request", entityId: s.requestId });
  }

  /** Hands the shipment to another logistics employee (they are notified). */
  async transfer(actor: Principal, id: string, dto: TransferDto) {
    let to: { id: string; name: string; userId: string } | null = null;
    const out = await this.transition(actor, id, "transfer", dto.note ?? null, async (db, s) => {
      to = await db.one<{ id: string; name: string; userId: string }>(
        `SELECT e.id, e.name, e.user_id FROM leads.employees e
           JOIN leads.role_permissions rp ON rp.role_id = e.role_id
           JOIN leads.permissions p ON p.id = rp.permission_id AND p.code = 'logistics.manage'
          WHERE e.id = $1 AND e.company_id = $2 AND e.is_active`,
        [dto.employeeId, actor.companyId],
      );
      if (!to) throw new BadRequestException("That employee is not an active member of the logistics team");
      if (s.assignedTo === to.id) throw new BadRequestException(`The shipment is already with ${to.name}`);
      const from = s.assignedTo ? await db.one<{ name: string }>(`SELECT name FROM leads.employees WHERE id = $1`, [s.assignedTo]) : null;
      await db.exec(`UPDATE leads.shipments SET assigned_to = $2 WHERE id = $1`, [id, to.id]);
      return { fromEmployeeId: s.assignedTo, fromName: from?.name ?? null, toEmployeeId: to.id, toName: to.name };
    });
    const target = to as { id: string; name: string; userId: string } | null;
    if (target)
      await this.whatsapp.notify({ companyId: actor.companyId, event: "shipment_assigned", userId: target.userId, title: "Shipment transferred to you", body: `${out.s.shipmentNo} · order ${out.s.requestNo}${dto.note ? ` · ${dto.note}` : ""}`, entity: "shipment", entityId: id });
    return out.detail;
  }

  /** Cancels the shipment (a reason is required). The admin can send the order to logistics again later. */
  async cancel(actor: Principal, id: string, dto: ReasonDto) {
    const out = await this.transition(actor, id, "cancel", dto.reason, async (db) => {
      await db.exec(`UPDATE leads.shipments SET cancelled_at = now(), cancelled_by = $2, cancel_reason = $3 WHERE id = $1`, [id, actor.id, dto.reason]);
    });
    await this.tellStopped(out.s, "shipment_cancelled", dto.reason);
    return out.detail;
  }

}
