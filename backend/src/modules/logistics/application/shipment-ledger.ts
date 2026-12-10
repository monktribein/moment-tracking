import type { Db } from "../../../database/sql/sql.service";
import type { Principal } from "../../rbac/domain/principal";

/** Writes one row of a shipment's append-only history. */
export async function logShipment(
  db: Db,
  actor: Pick<Principal, "id">,
  s: { id: string; companyId: string },
  action: string,
  from: string | null,
  to: string,
  note?: string | null,
  details?: Record<string, unknown> | null,
): Promise<void> {
  await db.exec(
    `INSERT INTO leads.shipment_logs (company_id, shipment_id, action, from_status, to_status, actor_id, note, details) VALUES ($1, $2, $3, $4, $5, $6, $7, $8::jsonb)`,
    [s.companyId, s.id, action, from, to, actor.id, note ?? null, details ? JSON.stringify(details) : null],
  );
}

/**
 * Puts an approved order in the logistics queue as a pending shipment (inside the approval's
 * transaction). Does nothing when the order already has a live shipment.
 */
export async function createShipmentForRequest(db: Db, actor: Pick<Principal, "id">, request: { id: string; companyId: string; distributorId: string }, note = "Order approved"): Promise<{ id: string; shipmentNo: string } | null> {
  const live = await db.one(`SELECT 1 FROM leads.shipments WHERE request_id = $1 AND status <> 'cancelled'`, [request.id]);
  if (live) return null;
  const row = await db.one<{ id: string; shipmentNo: string }>(
    `INSERT INTO leads.shipments (company_id, shipment_no, request_id, distributor_id, status, created_by)
     VALUES ($1, leads.next_doc_no($1, 'SH'), $2, $3, 'pending', $4) RETURNING id, shipment_no`,
    [request.companyId, request.id, request.distributorId, actor.id],
  );
  await logShipment(db, actor, { id: row!.id, companyId: request.companyId }, "created", null, "pending", note);
  return row;
}

/** Sign-in ids of the active employees who can handle shipments (role holds logistics.manage), admins excluded. */
export async function logisticsUserIds(db: Db, companyId: string): Promise<string[]> {
  const rows = await db.all<{ userId: string }>(
    `SELECT DISTINCT e.user_id FROM leads.employees e
       JOIN leads.roles r ON r.id = e.role_id AND r.code <> 'admin'
       JOIN leads.role_permissions rp ON rp.role_id = r.id
       JOIN leads.permissions p ON p.id = rp.permission_id AND p.code = 'logistics.manage'
      WHERE e.company_id = $1 AND e.is_active`,
    [companyId],
  );
  return rows.map((r) => r.userId);
}
