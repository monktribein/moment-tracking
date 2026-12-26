import { useMemo, useState, type FormEvent } from "react";
import { CalendarDays, Check, Download, Lock, MessageSquare, Pencil, Plus, Route as RouteIcon, Trash2, Wallet, X } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { can } from "../../eco/access";
import RouteModal from "../../eco/RouteModal";
import { inDate, inDateTime, inr, monthLabel, todayIn, words } from "../../eco/format";
import { DataTable, ReasonModal, StatusBadge, useAction, usePaged } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { MonthCalendar, type CalEvent } from "../../eco/widgets";
import { ListSkeleton } from "../../components/Skeleton";
import { Button, Empty, ErrorBox, Field, Modal, PageHeader, SearchBox, Tabs, useFeedback } from "../../components/ui";
import { changeRow, useAsync } from "../../hooks";
import { fmtDuration } from "../../format";

// ── Dashboard ───────────────────────────────────────────────────────────────────

// ── Attendance ──────────────────────────────────────────────────────────────────

export function HrAttendance() {
  const [from, setFrom] = useState(todayIn());
  const [to, setTo] = useState(todayIn());
  const [term, setTerm] = useState("");
  const [correcting, setCorrecting] = useState<Row | null>(null);
  const [routeOf, setRouteOf] = useState<string | null>(null);
  const list = usePaged((page) => eco.attendance({ page, limit: 25, from, to, search: term, sort: "date" }), [from, to, term]);
  return (
    <>
      <PageHeader title="Attendance" subtitle="Daily check-in and check-out of every employee, with the route recorded on duty. Corrections need a reason and are audited." />
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <input type="date" aria-label="From" value={from} onChange={(e) => (setFrom(e.target.value), list.setPage(1))} />
            <input type="date" aria-label="To" value={to} onChange={(e) => (setTo(e.target.value), list.setPage(1))} />
            <SearchBox placeholder="Name or employee code" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
          </div>
        </div>
        <DataTable
          state={list}
          empty="No attendance in this range"
          emptyHint="People appear here once they check in. Choose other dates to see earlier days."
          emptyIcon={<CalendarDays size={28} />}
          filtered={Boolean(term)}
          columns={[
            { key: "date", label: "Date", render: (r) => inDate(r.date) },
            { key: "agentName", label: "Employee", render: (r) => (<><div>{r.agentName}</div><div className="cell-sub">{r.employeeCode ?? ""}</div></>) },
            { key: "in", label: "Check-in", render: (r) => (r.checkInTime ? new Date(r.checkInTime).toLocaleTimeString("en-IN", { hour: "2-digit", minute: "2-digit" }) : "—") },
            { key: "out", label: "Check-out", render: (r) => (r.checkOutTime ? new Date(r.checkOutTime).toLocaleTimeString("en-IN", { hour: "2-digit", minute: "2-digit" }) : "—") },
            { key: "minutes", label: "Worked", render: (r) => (r.totalWorkingMinutes ? fmtDuration(r.totalWorkingMinutes) : "—") },
            { key: "distance", label: "Distance", render: (r) => (typeof r.distanceKm === "number" ? `${r.distanceKm.toFixed(1)} km` : r.checkedIn && !r.checkedOut ? "On duty" : "—") },
            { key: "status", label: "Status", render: (r) => <StatusBadge status={r.status} /> },
            { key: "notes", label: "Notes", render: (r) => r.notes || "—" },
            {
              key: "actions",
              label: "",
              render: (r) => (
                <div className="row-actions">
                  {r.checkInTime && <Button size="sm" icon={<RouteIcon size={14} />} onClick={() => setRouteOf(r.id)}>Route</Button>}
                  <Button size="sm" icon={<Pencil size={14} />} onClick={() => setCorrecting(r)}>Correct</Button>
                </div>
              ),
            },
          ]}
        />
      </div>
      {correcting && <CorrectionModal row={correcting} onClose={() => setCorrecting(null)} onSaved={() => (setCorrecting(null), list.reload(true))} />}
      {routeOf && <RouteModal attendanceId={routeOf} onClose={() => setRouteOf(null)} />}
    </>
  );
}

const toLocalInput = (v: unknown): string => {
  if (!v) return "";
  const d = new Date(v as string);
  const p = (n: number) => String(n).padStart(2, "0");
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())}T${p(d.getHours())}:${p(d.getMinutes())}`;
};

function CorrectionModal({ row, onClose, onSaved }: { row: Row; onClose: () => void; onSaved: () => void }) {
  const [checkIn, setCheckIn] = useState(toLocalInput(row.checkInTime));
  const [checkOut, setCheckOut] = useState(toLocalInput(row.checkOutTime));
  const [status, setStatus] = useState<string>(row.status ?? "present");
  const [reason, setReason] = useState("");
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!reason.trim()) return setError("A reason is required.");
    if (checkIn && checkOut && checkOut < checkIn) return setError("Check-out cannot be before check-in.");
    await run(
      async () => (await eco.correctAttendance({ attendanceId: row.id, status, reason: reason.trim(), ...(checkIn ? { checkInTime: new Date(checkIn).toISOString() } : {}), ...(checkOut ? { checkOutTime: new Date(checkOut).toISOString() } : {}) }), onSaved()),
      "Attendance corrected",
    );
  };
  return (
    <Modal title={`Correct ${row.agentName} · ${inDate(row.date)}`} onClose={onClose} footer={<><Button onClick={onClose}>Cancel</Button><Button variant="primary" type="submit" form="correct-form" busy={busy}>Save correction</Button></>}>
      <form id="correct-form" className="form" onSubmit={submit}>
        <div className="grid-2">
          <Field label="Check-in">{(id) => <input id={id} type="datetime-local" value={checkIn} onChange={(e) => setCheckIn(e.target.value)} />}</Field>
          <Field label="Check-out">{(id) => <input id={id} type="datetime-local" value={checkOut} onChange={(e) => setCheckOut(e.target.value)} />}</Field>
        </div>
        <Field label="Status">
          {(id) => (
            <select id={id} value={status} onChange={(e) => setStatus(e.target.value)}>
              {["present", "half_day", "absent", "checked_in", "checked_out"].map((s) => <option key={s} value={s}>{words(s)}</option>)}
            </select>
          )}
        </Field>
        <Field label="Reason" required hint="Saved with the old and new values in the audit log.">{(id) => <textarea id={id} rows={2} maxLength={500} value={reason} onChange={(e) => (setReason(e.target.value), setError(""))} />}</Field>
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

// ── Expenses ────────────────────────────────────────────────────────────────────

export function Expenses() {
  const [tab, setTab] = useState<"submitted" | "approved" | "reimbursed" | "rejected">("submitted");
  const [dialog, setDialog] = useState<{ row: Row; kind: "approve" | "reject" | "reimburse" } | null>(null);
  const list = usePaged((page) => eco.expenses({ page, limit: 20, status: tab, sort: "expenseDate" }), [tab]);
  return (
    <>
      <PageHeader title="Expenses" subtitle="Approve or reject claims with a description; support partial approval and record reimbursement once paid." />
      <div className="card">
        <div className="toolbar">
          <Tabs value={tab} onChange={(t) => (setTab(t), list.setPage(1))} items={[{ value: "submitted", label: "To approve" }, { value: "approved", label: "To reimburse" }, { value: "reimbursed", label: "Reimbursed" }, { value: "rejected", label: "Rejected" }]} />
        </div>
        <DataTable
          state={list}
          empty={{ submitted: "Nothing to approve", approved: "Nothing to reimburse", reimbursed: "Nothing reimbursed yet", rejected: "Nothing rejected" }[tab]}
          emptyHint={tab === "submitted" ? "Claims from the Employee app appear here." : undefined}
          emptyIcon={<Wallet size={28} />}
          columns={[
            { key: "expenseDate", label: "Date", render: (r) => inDate(r.expenseDate) },
            { key: "employeeName", label: "Employee" },
            { key: "category", label: "Category" },
            {
              key: "description",
              label: "Description",
              render: (r) => (
                <>
                  <div>{r.description || "—"}</div>
                  {Number(r.remainingAmount) > 0 && (
                    <div className="cell-sub">
                      Approved {inr(r.amount)} of {inr(r.claimedAmount)} · <b>{inr(r.remainingAmount)} remaining</b>
                    </div>
                  )}
                  {r.approvalReason && <div className="cell-sub">Approval note: {r.approvalReason}</div>}
                  {r.rejectionReason && <div className="cell-sub" style={{ color: "var(--red)" }}>Rejection reason: {r.rejectionReason}</div>}
                </>
              ),
            },
            {
              key: "amount",
              label: "Amount",
              className: "num",
              render: (r) => (
                <>
                  <b>{inr(r.amount)}</b>
                  {Number(r.remainingAmount) > 0 && (
                    <div className="cell-sub">
                      Claimed {inr(r.claimedAmount)} · {inr(r.remainingAmount)} rem.
                    </div>
                  )}
                </>
              ),
            },
            { key: "receipt", label: "Receipt", render: (r) => (r.receiptKey ? <Button size="sm" onClick={() => eco.fileUrl(r.receiptKey).then((u) => window.open(u.url, "_blank", "noopener"))}>View</Button> : <span className="muted">None</span>) },
            { key: "status", label: "Status", render: (r) => (<><StatusBadge status={r.status} />{r.reimbursementRef && <div className="cell-sub">Ref {r.reimbursementRef}</div>}</>) },
            {
              key: "actions",
              label: "",
              render: (r) => (
                <div className="row-actions">
                  {r.status === "submitted" && (
                    <>
                      <Button size="sm" variant="success" icon={<Check size={14} />} onClick={() => setDialog({ row: r, kind: "approve" })}>Approve</Button>
                      <Button size="sm" variant="danger" icon={<X size={14} />} onClick={() => setDialog({ row: r, kind: "reject" })}>Reject</Button>
                    </>
                  )}
                  {r.status === "approved" && <Button size="sm" icon={<Wallet size={14} />} onClick={() => setDialog({ row: r, kind: "reimburse" })}>Mark reimbursed</Button>}
                </div>
              ),
            },
          ]}
        />
      </div>
      {dialog?.kind === "approve" && <ApproveExpenseModal row={dialog.row} onClose={() => setDialog(null)} onSaved={() => (setDialog(null), list.reload(true))} />}
      {dialog?.kind === "reject" && <ReasonModal title="Reject expense" message={`${dialog.row.employeeName} · ${dialog.row.category} · ${inr(dialog.row.amount)}`} label="Description / reason" danger confirmLabel="Reject" onClose={() => setDialog(null)} onSubmit={async (reason) => (await eco.expenseAction(dialog.row.id, "reject", { reason }), list.reload(true))} />}
      {dialog?.kind === "reimburse" && <ReasonModal title={`Reimbursed ${inr(dialog.row.amount)}?`} label="Payment reference" optional confirmLabel="Mark reimbursed" onClose={() => setDialog(null)} onSubmit={async (reference) => (await eco.expenseAction(dialog.row.id, "reimburse", reference ? { reference } : {}), list.reload(true))} />}
    </>
  );
}

function ApproveExpenseModal({ row, onClose, onSaved }: { row: Row; onClose: () => void; onSaved: () => void }) {
  const claimed = Math.round(Number(row.claimedAmount ?? row.amount ?? 0) * 100) / 100;
  const [amountStr, setAmountStr] = useState(String(claimed));
  const [reason, setReason] = useState("");
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const parsed = Number(amountStr);
  const validNum = Number.isFinite(parsed) && parsed > 0 && parsed <= claimed;
  const remaining = validNum ? Math.max(0, Math.round((claimed - parsed) * 100) / 100) : 0;

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!Number.isFinite(parsed) || parsed <= 0) return setError("Approved amount must be greater than ₹0.");
    if (parsed > claimed) return setError(`Approved amount cannot exceed claimed ${inr(claimed)}.`);
    if (remaining > 0 && !reason.trim()) return setError(`Please enter a reason in description for the ${inr(remaining)} remaining amount.`);
    setError("");
    const payload = {
      approvedAmount: Math.round(parsed * 100) / 100,
      ...(reason.trim() ? { reason: reason.trim() } : {}),
    };
    await run(async () => {
      await eco.expenseAction(row.id, "approve", payload);
      onSaved();
    }, remaining > 0 ? `Approved ${inr(payload.approvedAmount)} (${inr(remaining)} remaining)` : "Expense approved");
  };

  return (
    <Modal
      title={`Approve expense · ${row.employeeName}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="approve-expense-form" busy={busy}>Approve</Button>
        </>
      }
    >
      <form id="approve-expense-form" className="form" onSubmit={submit}>
        <p className="muted small">
          {inDate(row.expenseDate)} · {row.category}
          {row.description ? ` · ${row.description}` : ""}
        </p>
        <div className="grid-2">
          <Field label="Claimed amount">{(id) => <input id={id} value={inr(claimed)} disabled />}</Field>
          <Field label="Approve amount" required>
            {(id) => (
              <input
                id={id}
                type="number"
                min="0.01"
                max={claimed}
                step="0.01"
                value={amountStr}
                onChange={(e) => { setAmountStr(e.target.value); setError(""); }}
              />
            )}
          </Field>
        </div>
        <div className="cell-sub" style={{ padding: "8px 10px", borderRadius: 6, background: remaining > 0 ? "#fef3c7" : "#f1f5f9", color: remaining > 0 ? "#92400e" : "#475569" }}>
          {validNum
            ? remaining > 0
              ? `Approving ${inr(Math.round(parsed * 100) / 100)} of ${inr(claimed)} · ${inr(remaining)} remaining (deducted)`
              : `Approving full claimed amount (${inr(claimed)}) · ₹0 remaining`
            : `Enter an amount between ₹0.01 and ${inr(claimed)}`}
        </div>
        <Field
          label="Description / reason"
          required={remaining > 0}
          hint={remaining > 0 ? `Required for the ${inr(remaining)} remaining deduction.` : "Optional approval note or description."}
        >
          {(id) => (
            <textarea
              id={id}
              rows={3}
              maxLength={500}
              placeholder={remaining > 0 ? `Why ${inr(remaining)} is deducted / remaining...` : "Optional approval note..."}
              value={reason}
              onChange={(e) => { setReason(e.target.value); setError(""); }}
            />
          )}
        </Field>
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

// ── Leave and holidays ──────────────────────────────────────────────────────────

export function Leaves() {
  const viewer = useViewer();
  const canApprove = can(viewer, "leaves.approve");
  const canManageHolidays = can(viewer, "holidays.manage");
  const [tab, setTab] = useState<"calendar" | "pending" | "approved" | "rejected">("calendar");
  const [month, setMonth] = useState(todayIn().slice(0, 7));
  const [messaging, setMessaging] = useState<Row | null>(null);
  const [rejecting, setRejecting] = useState<Row | null>(null);
  const [adding, setAdding] = useState(false);
  const { confirm } = useFeedback();
  const { run } = useAction();
  const list = usePaged((page) => (tab === "calendar" ? Promise.resolve({ items: [], meta: { page: 1, limit: 20, total: 0, pages: 1 } }) : eco.leaves({ page, limit: 20, status: tab, sort: "fromDate", order: tab === "pending" ? "asc" : "desc" })), [tab]);
  const holidays = useAsync(() => eco.holidays(month.slice(0, 4)), [month.slice(0, 4)]);
  const monthLeaves = useAsync(() => (tab === "calendar" ? eco.leaves({ status: "approved", from: `${month}-01`, to: `${month}-31`, limit: 100 }) : Promise.resolve(null)), [tab, month]);

  const events = useMemo(() => {
    const out: CalEvent[] = (holidays.data ?? []).map((h) => ({ date: h.holidayDate, label: h.name, kind: "holiday" }));
    for (const l of monthLeaves.data?.items ?? []) {
      for (let d = new Date(`${l.fromDate}T12:00:00`); d <= new Date(`${l.toDate}T12:00:00`); d.setDate(d.getDate() + 1)) out.push({ date: d.toLocaleDateString("en-CA"), label: `${l.employeeName} (leave)`, kind: "event" as const });
    }
    return out;
  }, [holidays.data, monthLeaves.data]);

  const approve = async (r: Row) => {
    if (await confirm({ title: "Approve leave?", message: `${r.employeeName} · ${inDate(r.fromDate)} to ${inDate(r.toDate)} · ${words(r.leaveType)}`, confirmLabel: "Approve" }))
      await run(() => list.optimistic(changeRow(r.id, null), () => eco.leaveAction(r.id, "approve")), "Leave approved");
  };
  const removeHoliday = async (h: Row) => {
    if (await confirm({ title: `Remove ${h.name}?`, message: inDate(h.holidayDate), confirmLabel: "Remove", danger: true }))
      await run(() => holidays.optimistic((all) => all.filter((x) => x.id !== h.id), () => eco.deleteHoliday(h.id)), "Holiday removed");
  };

  return (
    <>
      <PageHeader title="Leave and holidays" actions={canManageHolidays && <Button variant="primary" icon={<Plus size={16} />} onClick={() => setAdding(true)}>Add holiday</Button>} />
      <div className="card">
        <div className="toolbar">
          <Tabs value={tab} onChange={(t) => (setTab(t), list.setPage(1))} items={[{ value: "calendar", label: "Calendar" }, { value: "pending", label: "To approve" }, { value: "approved", label: "Approved" }, { value: "rejected", label: "Rejected" }]} />
        </div>
        {tab === "calendar" ? (
          <MonthCalendar month={month} onMonth={setMonth} events={events} />
        ) : (
          <DataTable
            state={list}
            empty={tab === "pending" ? "No leave to approve" : `No ${tab} leave`}
            emptyHint={tab === "pending" ? "Requests from the Employee app appear here." : undefined}
            emptyIcon={<CalendarDays size={28} />}
            columns={[
              { key: "employeeName", label: "Employee" },
              { key: "dates", label: "Dates", render: (r) => `${inDate(r.fromDate)} – ${inDate(r.toDate)}` },
              { key: "leaveType", label: "Type", render: (r) => words(r.leaveType) },
              { key: "reason", label: "Reason", render: (r) => r.reason || "—" },
              { key: "status", label: "Status", render: (r) => (<><StatusBadge status={r.status} />{r.decisionNote && <div className="cell-sub">{r.decisionNote}</div>}{r.lastMessage && <div className="cell-sub">Message: {r.lastMessage}</div>}</>) },
              {
                key: "actions",
                label: "",
                render: (r) =>
                  canApprove && r.status === "pending" && r.employeeId !== viewer.employeeId && (
                    <div className="row-actions">
                      <Button size="sm" icon={<MessageSquare size={14} />} onClick={() => setMessaging(r)}>Message</Button>
                      <Button size="sm" variant="success" icon={<Check size={14} />} onClick={() => approve(r)}>Approve</Button>
                      <Button size="sm" variant="danger" icon={<X size={14} />} onClick={() => setRejecting(r)}>Reject</Button>
                    </div>
                  ),
              },
            ]}
          />
        )}
      </div>
      <div className="card">
        <div className="card-head"><h2>Holidays {month.slice(0, 4)}</h2></div>
        {holidays.error ? (
          <ErrorBox error={holidays.error} onRetry={() => holidays.reload()} />
        ) : !holidays.data ? (
          <ListSkeleton rows={3} picture={false} />
        ) : !holidays.data.length ? (
          <Empty icon={<CalendarDays size={28} />} title={`No holidays for ${month.slice(0, 4)} yet`} action={canManageHolidays && <Button icon={<Plus size={16} />} onClick={() => setAdding(true)}>Add holiday</Button>}>
            Payroll and leave leave out the days you add here.
          </Empty>
        ) : (
          <ul className="list">{holidays.data.map((h) => <li key={h.id} className="list-row"><div className="list-main"><div className="cell-title">{h.name}</div><div className="cell-sub">{inDate(h.holidayDate)}{h.isOptional ? " · optional" : ""}</div></div>{canManageHolidays && <Button size="sm" variant="ghost" icon={<Trash2 size={14} />} aria-label="Remove" onClick={() => removeHoliday(h)} />}</li>)}</ul>
        )}
      </div>
      {messaging && <LeaveMessageModal leave={messaging} onClose={() => setMessaging(null)} onSent={() => list.reload(true)} />}
      {rejecting && <ReasonModal title="Reject leave" label="Note to the employee" danger confirmLabel="Reject" onClose={() => setRejecting(null)} onSubmit={async (note) => (await eco.leaveAction(rejecting.id, "reject", { note }), list.reload(true))} />}
      {adding && <HolidayModal onClose={() => setAdding(false)} onSaved={() => (setAdding(false), holidays.reload(true))} />}
    </>
  );
}

/** Modal to send a message (e.g. document/certificate request) to an employee's notifications before deciding on leave. */
export function LeaveMessageModal({ leave, onClose, onSent }: { leave: Row; onClose: () => void; onSent: () => void }) {
  const [message, setMessage] = useState("");
  const { busy, run } = useAction();
  const history = useAsync(() => eco.leaveMessages(leave.id).catch(() => []), [leave.id]);

  const send = async (e: FormEvent) => {
    e.preventDefault();
    if (!message.trim()) return;
    const ok = await run(async () => {
      await eco.messageLeave(leave.id, message.trim());
      setMessage("");
      history.reload(true);
      onSent();
    }, "Message sent to employee notification");
    if (ok) onClose();
  };

  return (
    <Modal
      title={`Message · ${leave.employeeName}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="leave-message-form" busy={busy} disabled={!message.trim()}>
            Send message
          </Button>
        </>
      }
    >
      <form id="leave-message-form" className="form" onSubmit={send}>
        <p className="muted small">
          {inDate(leave.fromDate)} – {inDate(leave.toDate)} · {words(leave.leaveType)}
          {leave.reason ? ` · ${leave.reason}` : ""}
        </p>
        {(history.data ?? []).length > 0 && (
          <div className="field">
            <span className="field-label">Previous messages sent</span>
            <ul className="list">
              {(history.data ?? []).map((m) => (
                <li key={m.id} className="list-row">
                  <div className="list-main">
                    <div>{m.message}</div>
                    <div className="cell-sub">{m.title} · {inDateTime(m.createdAt)}</div>
                  </div>
                </li>
              ))}
            </ul>
          </div>
        )}
        <Field label="Message to employee" required hint="Sent to the employee's notifications (e.g. ask for medical certificate, guarantee, or supporting document).">
          {(id) => (
            <textarea
              id={id}
              rows={3}
              maxLength={500}
              placeholder="Please upload or share supporting documents / medical certificate for this leave request."
              value={message}
              onChange={(e) => setMessage(e.target.value)}
              autoFocus
            />
          )}
        </Field>
      </form>
    </Modal>
  );
}

function HolidayModal({ onClose, onSaved }: { onClose: () => void; onSaved: () => void }) {
  const [f, setF] = useState({ holidayDate: todayIn(), name: "", isOptional: false });
  const { busy, run } = useAction();
  return (
    <Modal title="Add holiday" onClose={onClose} footer={<><Button onClick={onClose}>Cancel</Button><Button variant="primary" busy={busy} disabled={!f.name.trim()} onClick={() => run(async () => (await eco.createHoliday({ ...f, name: f.name.trim() }), onSaved()), "Holiday added")}>Add</Button></>}>
      <div className="form">
        <Field label="Date" required>{(id) => <input id={id} type="date" value={f.holidayDate} onChange={(e) => setF({ ...f, holidayDate: e.target.value })} />}</Field>
        <Field label="Name" required>{(id) => <input id={id} maxLength={120} value={f.name} onChange={(e) => setF({ ...f, name: e.target.value })} />}</Field>
        <label className="check"><input type="checkbox" checked={f.isOptional} onChange={(e) => setF({ ...f, isOptional: e.target.checked })} /> Optional holiday (not counted in payroll)</label>
      </div>
    </Modal>
  );
}

// ── Payroll ─────────────────────────────────────────────────────────────────────

export function Payroll() {
  const [month, setMonth] = useState(todayIn().slice(0, 7));
  const [adjusting, setAdjusting] = useState<Row | null>(null);
  const { confirm, toast } = useFeedback();
  const { busy, run } = useAction();
  const list = usePaged((page) => eco.payroll({ page, limit: 50, month, sort: "name", order: "asc" }), [month]);
  const rows = list.data?.items ?? [];
  const allFinal = rows.length > 0 && rows.every((r) => r.status === "finalized");
  const total = rows.reduce((s, r) => s + (Number(r.netPayable) || 0), 0);

  const generate = async () => {
    const r = await (async () => {
      let out: Row | null = null;
      const ok = await run(async () => (out = await eco.generatePayroll(month)));
      return ok ? out : null;
    })();
    if (r) {
      toast(`Generated: ${(r as Row).created} new, ${(r as Row).updated} refreshed${(r as Row).skipped?.length ? `, ${(r as Row).skipped.length} locked` : ""}`);
      list.reload(true);
    }
  };
  const step = async (r: Row, action: "approve" | "finalize") => {
    const ok = await confirm({
      title: action === "approve" ? `Approve ${r.employeeName}'s payroll?` : `Finalize ${r.employeeName}'s payroll?`,
      message: action === "finalize" ? <>Net payable {inr(r.netPayable)}. <b>Once finalized it is locked and cannot be changed.</b></> : `Net payable ${inr(r.netPayable)}.`,
      confirmLabel: action === "approve" ? "Approve" : "Finalize",
      danger: action === "finalize",
    });
    if (ok && (await run(() => eco.payrollAction(r.id, action), action === "approve" ? "Approved" : "Finalized and locked"))) list.reload(true);
  };
  const bulk = async (from: string, action: "approve" | "finalize") => {
    const targets = rows.filter((r) => r.status === from);
    if (!targets.length) return;
    const ok = await confirm({ title: `${action === "approve" ? "Approve" : "Finalize"} ${targets.length} record(s)?`, message: action === "finalize" ? "Finalized records are locked permanently." : "Approved records can no longer be adjusted.", confirmLabel: action === "approve" ? "Approve all" : "Finalize all", danger: action === "finalize" });
    if (!ok) return;
    await run(async () => {
      for (const r of targets) await eco.payrollAction(r.id, action);
    }, `${targets.length} record(s) ${action === "approve" ? "approved" : "finalized"}`);
    list.reload(true);
  };

  return (
    <>
      <PageHeader
        title="Payroll"
        subtitle="Fixed salary ÷ calculation days × payable days + adjustments. Day rules come from the payroll settings."
        actions={
          <>
            <input type="month" aria-label="Month" value={month} max={todayIn().slice(0, 7)} onChange={(e) => (setMonth(e.target.value), list.setPage(1))} style={{ width: "auto" }} />
            <Button variant="primary" busy={busy} disabled={allFinal} onClick={generate}>Generate {monthLabel(month)}</Button>
            <Button icon={<Download size={16} />} onClick={() => eco.reportCsv("hr", { section: "payroll", from: `${month}-01`, to: `${month}-28` }).catch((e) => toast(String(e.message ?? e), "error"))}>CSV</Button>
          </>
        }
      />
      {allFinal && <div className="locked-banner"><Lock size={16} /> {monthLabel(month)} is finalized and locked.</div>}
      <div className="card">
        <div className="toolbar">
          <span className="muted">{list.data ? <>{rows.length} employee(s) · total net payable <b>{inr(total)}</b></> : "Loading…"}</span>
          <div className="button-row">
            <Button size="sm" disabled={!rows.some((r) => r.status === "draft")} onClick={() => bulk("draft", "approve")}>Approve all drafts</Button>
            <Button size="sm" variant="danger" disabled={!rows.some((r) => r.status === "approved")} onClick={() => bulk("approved", "finalize")}>Finalize all approved</Button>
          </div>
        </div>
        <DataTable
          state={list}
          empty={`No payroll for ${monthLabel(month)} yet`}
          emptyHint="It is calculated from attendance, leave and holidays."
          emptyIcon={<Wallet size={28} />}
          emptyAction={<Button variant="primary" busy={busy} onClick={generate}>Generate {monthLabel(month)}</Button>}
          columns={[
            { key: "employeeName", label: "Employee", render: (r) => (<><div>{r.employeeName}</div><div className="cell-sub">{r.employeeCode}</div></>) },
            { key: "fixedSalary", label: "Fixed salary", className: "num", render: (r) => inr(r.fixedSalary) },
            { key: "calcDays", label: "Calc. days", className: "num" },
            { key: "payableDays", label: "Payable days", className: "num" },
            { key: "unpaidLeaveDays", label: "Unpaid days", className: "num" },
            { key: "adjustments", label: "Adjustments", className: "num", render: (r) => (<><div>{inr(r.adjustments)}</div>{r.adjustmentNote && <div className="cell-sub">{r.adjustmentNote}</div>}</>) },
            { key: "netPayable", label: "Net payable", className: "num", render: (r) => <b>{inr(r.netPayable)}</b> },
            { key: "status", label: "Status", render: (r) => (<><StatusBadge status={r.status} />{r.finalizedAt && <div className="cell-sub">{inDateTime(r.finalizedAt)}</div>}</>) },
            {
              key: "actions",
              label: "",
              render: (r) =>
                r.status === "finalized" ? (
                  <Lock size={15} className="muted" aria-label="Locked" />
                ) : (
                  <div className="row-actions">
                    {r.status === "draft" && <Button size="sm" icon={<Pencil size={14} />} onClick={() => setAdjusting(r)}>Adjust</Button>}
                    {r.status === "draft" && <Button size="sm" onClick={() => step(r, "approve")}>Approve</Button>}
                    {r.status === "approved" && <Button size="sm" variant="danger" onClick={() => step(r, "finalize")}>Finalize</Button>}
                  </div>
                ),
            },
          ]}
        />
      </div>
      {adjusting && <AdjustModal row={adjusting} onClose={() => setAdjusting(null)} onSaved={() => (setAdjusting(null), list.reload(true))} />}
    </>
  );
}

function AdjustModal({ row, onClose, onSaved }: { row: Row; onClose: () => void; onSaved: () => void }) {
  const [amount, setAmount] = useState(String(row.adjustments ?? 0));
  const [note, setNote] = useState(row.adjustmentNote ?? "");
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const n = Number(amount);
  const preview = Number.isFinite(n) ? (row.fixedSalary / row.calcDays) * row.payableDays + n : NaN;
  const save = async () => {
    if (!Number.isFinite(n) || !/^-?\d+(\.\d{1,2})?$/.test(amount)) return setError("Enter an amount (negative for a deduction).");
    if (n !== 0 && !note.trim()) return setError("A note is required for an adjustment.");
    if (await run(() => eco.adjustPayroll(row.id, n, note.trim() || undefined), "Adjustment saved")) onSaved();
  };
  return (
    <Modal title={`Adjust ${row.employeeName}`} onClose={onClose} footer={<><Button onClick={onClose}>Cancel</Button><Button variant="primary" busy={busy} onClick={save}>Save</Button></>}>
      <div className="form">
        <Field label="Adjustment (₹)" hint="Bonus as a positive amount, deduction as negative.">{(id) => <input id={id} type="number" step="0.01" value={amount} onChange={(e) => (setAmount(e.target.value), setError(""))} />}</Field>
        <Field label="Note" required={n !== 0}>{(id) => <input id={id} maxLength={300} value={note} onChange={(e) => (setNote(e.target.value), setError(""))} />}</Field>
        <p>New net payable: <b>{Number.isFinite(preview) ? inr(Math.round(preview * 100) / 100) : "—"}</b></p>
        {error && <ErrorBox error={error} />}
      </div>
    </Modal>
  );
}
