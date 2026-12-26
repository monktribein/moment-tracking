import { useEffect, useMemo, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { CalendarRange, Check, Pencil, Send, Trash2, X } from "lucide-react";
import type { Row } from "../../../admin-dashboard/src/eco/api";
import { inDate, inDateTime, monthLabel, todayIn, words } from "../../../admin-dashboard/src/eco/format";
import { pharma, WORK_TYPES } from "../pharmaApi";
import { DataTable, KV, ReasonModal, StatusBadge, useAction, usePaged } from "../../../admin-dashboard/src/eco/ui";
import { useViewer } from "../../../admin-dashboard/src/eco/viewer";
import { can, hasMod } from "../../../admin-dashboard/src/eco/access";
import { DetailsSkeleton, ListSkeleton, TableSkeleton, TextSkeleton } from "../../../admin-dashboard/src/components/Skeleton";
import { Badge, Button, Drawer, ErrorBox, Field, Modal, PageHeader, SearchBox, Tabs } from "../../../admin-dashboard/src/components/ui";
import { changeRow, useAsync } from "../../../admin-dashboard/src/hooks";

interface PlanDay {
  date: string;
  workType: string;
  area: string;
  doctorIds: string[];
  chemistIds: string[];
  stockistIds: string[];
  jointEmployeeId: string;
  notes: string;
}

const thisMonth = () => todayIn().slice(0, 7);
const shiftMonth = (month: string, n: number) => {
  const [y, m] = month.split("-").map(Number);
  const d = new Date(Date.UTC(y, m - 1 + n, 1));
  return d.toISOString().slice(0, 7);
};
const daysOf = (month: string) => {
  const [y, m] = month.split("-").map(Number);
  const n = new Date(Date.UTC(y, m, 0)).getUTCDate();
  return Array.from({ length: n }, (_, i) => `${month}-${String(i + 1).padStart(2, "0")}`);
};
const weekday = (day: string) => new Date(`${day}T00:00:00Z`).toLocaleDateString("en-IN", { weekday: "short", timeZone: "UTC" });
const fromServer = (d: Row): PlanDay => ({
  date: d.planDate,
  workType: d.workType,
  area: d.area ?? "",
  doctorIds: d.doctorIds ?? [],
  chemistIds: d.chemistIds ?? [],
  stockistIds: d.stockistIds ?? [],
  jointEmployeeId: d.jointEmployeeId ?? "",
  notes: d.notes ?? "",
});

export default function TourPlans() {
  const viewer = useViewer();
  const mine = can(viewer, "tour_plans.submit") && !!viewer.employeeId;
  const review = can(viewer, "tour_plans.approve");
  const [params] = useSearchParams();
  const [tab, setTab] = useState<"mine" | "team">(mine && params.get("tab") !== "team" ? "mine" : "team");
  return (
    <>
      <PageHeader title="Monthly Tour Plans" subtitle="Plan each working day: the area and the doctors, chemists and stockists to call on. Your manager approves the plan; the plan is then compared with the visits made." />
      {mine && review && (
        <Tabs
          value={tab}
          onChange={setTab}
          items={[
            { value: "mine", label: "My plan" },
            { value: "team", label: "Team plans" },
          ]}
        />
      )}
      {tab === "mine" && mine ? <MyPlan /> : <TeamPlans />}
    </>
  );
}

function MyPlan() {
  const [month, setMonth] = useState(thisMonth());
  const plan = useAsync(() => pharma.myTourPlan(month), [month]);
  const [days, setDays] = useState<PlanDay[]>([]);
  const [dirty, setDirty] = useState(false);
  const [editing, setEditing] = useState<string | null>(null);
  const { busy, run } = useAction();
  // After changing the month, the plan on hand still belongs to the month before.
  const p = plan.data?.month === month ? plan.data : undefined;
  const names: Record<string, string> = { ...(p?.names ?? {}) };
  const [extraNames, setExtraNames] = useState<Record<string, string>>({});
  Object.assign(names, extraNames);

  useEffect(() => {
    if (p) {
      setDays((p.days ?? []).map(fromServer));
      setDirty(false);
    }
  }, [p]);

  const byDate = useMemo(() => new Map(days.map((d) => [d.date, d])), [days]);
  const editable = !!p?.editable;
  const adherence = new Map<string, Row>((p?.adherence?.days ?? []).map((a: Row) => [a.date, a]));

  const putDay = (day: PlanDay | null, date: string, labels: Record<string, string>) => {
    setDays((cur) => [...cur.filter((d) => d.date !== date), ...(day ? [day] : [])].sort((a, b) => a.date.localeCompare(b.date)));
    setExtraNames((n) => ({ ...n, ...labels }));
    setDirty(true);
  };

  const save = () =>
    run(async () => {
      await pharma.saveTourPlan(
        month,
        days.map((d) => ({ date: d.date, workType: d.workType, area: d.area || undefined, doctorIds: d.doctorIds, chemistIds: d.chemistIds, stockistIds: d.stockistIds, jointEmployeeId: d.jointEmployeeId || undefined, notes: d.notes || undefined })),
      );
      plan.reload(true);
    }, "Tour plan saved");

  const submit = async () => {
    if (dirty && !(await save())) return;
    const id = (await pharma.myTourPlan(month)).id;
    if (id && (await run(() => pharma.submitTourPlan(id), "Tour plan sent for approval"))) plan.reload(true);
  };

  return (
    <div className="card">
      <div className="toolbar">
        <div className="filters inline-gap">
          <Button size="sm" onClick={() => setMonth(shiftMonth(month, -1))} disabled={month <= shiftMonth(thisMonth(), -6)}>‹</Button>
          <strong style={{ minWidth: 130, textAlign: "center" }}>{monthLabel(month)}</strong>
          <Button size="sm" onClick={() => setMonth(shiftMonth(month, 1))} disabled={month >= shiftMonth(thisMonth(), 2)}>›</Button>
          {p && <StatusBadge status={p.status} label={p.status === "submitted" ? "Waiting for approval" : p.status === "rejected" ? "Returned" : undefined} />}
          {p?.reviewNote && <span className="small">“{p.reviewNote}”</span>}
        </div>
        {editable && (
          <div className="inline-gap">
            <Button busy={busy} disabled={!dirty} onClick={save}>Save draft</Button>
            <Button variant="primary" busy={busy} disabled={!days.length} icon={<Send size={15} />} onClick={submit}>Submit for approval</Button>
          </div>
        )}
      </div>
      {p?.adherence && (
        <p className="small" style={{ margin: "0 0 12px" }}>
          Planned against actual so far: <b>{p.adherence.met}</b> of <b>{p.adherence.planned}</b> planned calls made{p.adherence.percent != null ? ` (${p.adherence.percent}%)` : ""}, {p.adherence.unplanned} unplanned.
        </p>
      )}
      {plan.error ? (
        <ErrorBox error={plan.error} onRetry={() => plan.reload()} />
      ) : !p ? (
        <TableSkeleton head={["Day", "Work", "Area", "Calls planned", "Joint working", ""]} rows={12} lines={1} />
      ) : (
        <div className="table-wrap">
          <table className="table table-cards">
            <thead>
              <tr><th>Day</th><th>Work</th><th>Area</th><th>Calls planned</th><th>Joint working</th>{p.adherence && <th>Done</th>}<th /></tr>
            </thead>
            <tbody>
              {daysOf(month).map((date) => {
                const d = byDate.get(date);
                const a = adherence.get(date);
                return (
                  <tr key={date} className={editable ? "clickable" : undefined} onClick={editable ? () => setEditing(date) : undefined}>
                    <td><b>{date.slice(8)}</b> <span className="muted small">{weekday(date)}</span></td>
                    <td data-label="Work" className={d ? undefined : "cell-none"}>{d ? words(d.workType) : <span className="muted">—</span>}</td>
                    <td data-label="Area" className={d?.area ? undefined : "cell-none"}>{d?.area || "—"}</td>
                    <td data-label="Calls planned" className="small">
                      {d ? (
                        [d.doctorIds.length && `${d.doctorIds.length} doctors`, d.chemistIds.length && `${d.chemistIds.length} chemists`, d.stockistIds.length && `${d.stockistIds.length} stockists`].filter(Boolean).join(", ") || "—"
                      ) : (
                        ""
                      )}
                    </td>
                    <td data-label="Joint working" className={d?.jointEmployeeId ? undefined : "cell-none"}>{d?.jointEmployeeId ? names[d.jointEmployeeId] ?? p.days.find((x: Row) => x.jointEmployeeId === d.jointEmployeeId)?.jointEmployeeName ?? "Manager" : "—"}</td>
                    {p.adherence && <td data-label="Done">{a ? (a.planned ? `${a.met}/${a.planned}` : "") + (a.unplanned ? ` +${a.unplanned}` : "") : ""}</td>}
                    <td className="cell-corner">{editable && <Pencil size={14} className="muted" />}</td>
                  </tr>
                );
              })}
            </tbody>
          </table>
        </div>
      )}
      {editing && <DayEditor date={editing} day={byDate.get(editing) ?? null} names={names} onClose={() => setEditing(null)} onSave={(day, labels) => (putDay(day, editing, labels), setEditing(null))} />}
    </div>
  );
}

/** Edits one planned day: work type, area, the parties to call on and a joint-working manager. */
function DayEditor({ date, day, names, onClose, onSave }: { date: string; day: PlanDay | null; names: Record<string, string>; onClose: () => void; onSave: (day: PlanDay | null, labels: Record<string, string>) => void }) {
  const [d, setD] = useState<PlanDay>(day ?? { date, workType: "field", area: "", doctorIds: [], chemistIds: [], stockistIds: [], jointEmployeeId: "", notes: "" });
  // Only the parties whose module the company has (Doctor CRM; Chemists & stockists).
  const viewer = useViewer();
  const on = (kind: string) => hasMod(viewer, kind === "doctors" ? "pharma_doctors" : "pharma_trade");
  const doctors = useAsync(() => (on("doctors") ? pharma.masters("doctors", { limit: 100, active: true, sort: "name", order: "asc" }).then((r) => r.items) : Promise.resolve([] as Row[])), []);
  const chemists = useAsync(() => (on("chemists") ? pharma.masters("chemists", { limit: 100, active: true, sort: "firmName", order: "asc" }).then((r) => r.items) : Promise.resolve([] as Row[])), []);
  const stockists = useAsync(() => (on("stockists") ? pharma.masters("stockists", { limit: 100, active: true, sort: "firmName", order: "asc" }).then((r) => r.items) : Promise.resolve([] as Row[])), []);
  const partners = useAsync(() => pharma.jointPartners(), []);
  const labels: Record<string, string> = { ...names };
  for (const r of [...(doctors.data ?? []), ...(chemists.data ?? []), ...(stockists.data ?? []), ...(partners.data ?? [])]) labels[r.id] = r.name ?? r.firmName;

  const picker = (title: string, key: "doctorIds" | "chemistIds" | "stockistIds", rows: Row[] | undefined) => (
    <Field label={title}>
      {() => (
        <div className="chip-list">
          {!rows && <TextSkeleton lines={2} />}
          {(rows ?? []).map((r) => {
            const on = d[key].includes(r.id);
            return (
              <button key={r.id} type="button" className={`chip${on ? " chip-on" : ""}`} onClick={() => setD((x) => ({ ...x, [key]: on ? x[key].filter((i) => i !== r.id) : [...x[key], r.id] }))}>
                {r.name ?? r.firmName}
                {r.city ? <span className="muted"> · {r.city}</span> : null}
              </button>
            );
          })}
          {rows && !rows.length && <span className="muted small">None in your list yet.</span>}
        </div>
      )}
    </Field>
  );

  return (
    <Modal
      wide
      title={`${weekday(date)} ${inDate(date)}`}
      onClose={onClose}
      footer={
        <>
          {day && <Button icon={<Trash2 size={15} />} onClick={() => onSave(null, {})}>Clear day</Button>}
          <span className="spacer" />
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" icon={<Check size={15} />} onClick={() => onSave(d.workType === "field" ? d : { ...d, doctorIds: [], chemistIds: [], stockistIds: [] }, labels)}>Done</Button>
        </>
      }
    >
      <div className="form">
        <div className="grid-2">
          <Field label="Work type" required>
            {(id) => (
              <select id={id} value={d.workType} onChange={(e) => setD((x) => ({ ...x, workType: e.target.value }))}>
                {WORK_TYPES.map((w) => (
                  <option key={w} value={w}>{words(w)}</option>
                ))}
              </select>
            )}
          </Field>
          <Field label="Area">{(id) => <input id={id} maxLength={200} value={d.area} onChange={(e) => setD((x) => ({ ...x, area: e.target.value }))} placeholder="e.g. Saket, South Delhi" />}</Field>
        </div>
        {d.workType === "field" && (
          <>
            {on("doctors") && picker("Doctors to call on", "doctorIds", doctors.data)}
            {on("chemists") && picker("Chemists", "chemistIds", chemists.data)}
            {on("stockists") && picker("Stockists", "stockistIds", stockists.data)}
            <Field label="Joint working with">
              {(id) => (
                <select id={id} value={d.jointEmployeeId} onChange={(e) => setD((x) => ({ ...x, jointEmployeeId: e.target.value }))}>
                  <option value="">Nobody</option>
                  {(partners.data ?? []).map((m) => (
                    <option key={m.id} value={m.id}>{m.name}{m.role ? ` (${String(m.role).toUpperCase()})` : ""}</option>
                  ))}
                </select>
              )}
            </Field>
          </>
        )}
        <Field label="Notes">{(id) => <textarea id={id} rows={2} maxLength={500} value={d.notes} onChange={(e) => setD((x) => ({ ...x, notes: e.target.value }))} />}</Field>
      </div>
    </Modal>
  );
}

function TeamPlans() {
  const viewer = useViewer();
  const review = can(viewer, "tour_plans.approve");
  const [status, setStatus] = useState(review ? "submitted" : "");
  const [month, setMonth] = useState("");
  const [term, setTerm] = useState("");
  const [open, setOpen] = useState<string | null>(null);
  const list = usePaged((page) => pharma.tourPlans({ page, limit: 25, status, month, search: term, sort: "month", order: "desc" }), [status, month, term]);
  const { run } = useAction();
  // Approved on screen at once; the plan comes back if the server refuses.
  const approve = (id: string) => {
    setOpen(null);
    void run(() => list.optimistic(changeRow(id, status === "submitted" ? null : { status: "approved" }), () => pharma.approveTourPlan(id)), "Tour plan approved");
  };

  return (
    <div className="card">
      <div className="toolbar">
        <div className="filters">
          <SearchBox placeholder="Employee…" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
          <select value={status} onChange={(e) => (setStatus(e.target.value), list.setPage(1))} aria-label="Status">
            <option value="">All</option>
            <option value="submitted">Waiting for approval</option>
            <option value="approved">Approved</option>
            <option value="rejected">Returned</option>
          </select>
          <input type="month" value={month} onChange={(e) => (setMonth(e.target.value), list.setPage(1))} aria-label="Month" />
        </div>
      </div>
      <DataTable
        state={list}
        filtered={Boolean(term || month)}
        empty={status === "submitted" ? "No plans waiting for approval" : "No tour plans yet"}
        emptyIcon={<CalendarRange size={28} />}
        emptyHint="Plans that your team submits appear here."
        onRow={(r) => setOpen(r.id)}
        columns={[
          { key: "month", label: "Month", render: (r) => monthLabel(r.month) },
          { key: "employee", label: "Employee", render: (r) => (<><div className="cell-title">{r.employeeName}</div><div className="cell-sub">{r.employeeCode}</div></>) },
          { key: "days", label: "Days planned", render: (r) => r.dayCount },
          { key: "submitted", label: "Submitted", render: (r) => (r.submittedAt ? inDateTime(r.submittedAt) : "—") },
          { key: "status", label: "Status", render: (r) => <StatusBadge status={r.status} label={r.status === "submitted" ? "Waiting" : r.status === "rejected" ? "Returned" : undefined} /> },
        ]}
      />
      {open && <PlanDrawer id={open} onClose={() => setOpen(null)} onApprove={() => approve(open)} onChanged={() => (setOpen(null), list.reload(true))} />}
    </div>
  );
}

function PlanDrawer({ id, onClose, onApprove, onChanged }: { id: string; onClose: () => void; onApprove: () => void; onChanged: () => void }) {
  const viewer = useViewer();
  const plan = useAsync(() => pharma.tourPlan(id), [id]);
  const [rejecting, setRejecting] = useState(false);
  const p = plan.data;
  const waiting = p && p.status === "submitted" && can(viewer, "tour_plans.approve") && p.employeeId !== viewer.employeeId;
  const adherence = new Map<string, Row>((p?.adherence?.days ?? []).map((a: Row) => [a.date, a]));
  const name = (i: string) => p?.names?.[i] ?? "—";

  return (
    <Drawer
      title={p ? `${p.employeeName} · ${monthLabel(p.month)}` : "Tour plan"}
      subtitle={p ? <StatusBadge status={p.status} /> : undefined}
      onClose={onClose}
      footer={
        waiting && (
          <>
            <Button icon={<X size={15} />} onClick={() => setRejecting(true)}>Return</Button>
            <Button variant="primary" icon={<Check size={15} />} onClick={onApprove}>Approve</Button>
          </>
        )
      }
    >
      {plan.error ? (
        <ErrorBox error={plan.error} />
      ) : !p ? (
        <div className="stack">
          <DetailsSkeleton rows={4} />
          <ListSkeleton rows={6} />
        </div>
      ) : (
        <div className="stack">
          <KV
            items={[
              ["Days planned", p.dayCount],
              ["Submitted", p.submittedAt ? inDateTime(p.submittedAt) : "—"],
              ["Reviewed", p.reviewedByName ? `${p.reviewedByName}, ${inDateTime(p.reviewedAt)}` : "—"],
              ["Planned vs actual", p.adherence ? `${p.adherence.met} of ${p.adherence.planned} planned calls made${p.adherence.percent != null ? ` (${p.adherence.percent}%)` : ""}, ${p.adherence.unplanned} unplanned` : "—"],
            ]}
          />
          {p.reviewNote && <p className="small">Review note: “{p.reviewNote}”</p>}
          {!p.days.length ? (
            <p className="muted">No days planned.</p>
          ) : (
            <ul className="mini-list">
              {p.days.map((d: Row) => {
                const a = adherence.get(d.planDate);
                return (
                  <li key={d.id}>
                    <span className="rank"><CalendarRange size={14} /></span>
                    <div className="mini-main">
                      <div className="between">
                        <span className="cell-title">{weekday(d.planDate)} {inDate(d.planDate)} · {words(d.workType)}{d.area ? ` · ${d.area}` : ""}</span>
                        {a && a.planned > 0 && <Badge tone={a.met === a.planned ? "green" : a.met ? "amber" : "red"}>{a.met}/{a.planned}</Badge>}
                      </div>
                      <div className="cell-sub">
                        {[...d.doctorIds.map((i: string) => `Dr: ${name(i)}`), ...d.chemistIds.map((i: string) => `Chemist: ${name(i)}`), ...d.stockistIds.map((i: string) => `Stockist: ${name(i)}`)].join(" · ") || "—"}
                      </div>
                      {d.jointEmployeeName && <div className="cell-sub">Joint working with {d.jointEmployeeName}</div>}
                      {a && (a.missedDoctorIds.length > 0 || a.missedChemistIds.length > 0) && (
                        <div className="cell-sub" style={{ color: "var(--red, #dc2626)" }}>Missed: {[...a.missedDoctorIds, ...a.missedChemistIds, ...a.missedStockistIds].map(name).join(", ")}</div>
                      )}
                    </div>
                  </li>
                );
              })}
            </ul>
          )}
        </div>
      )}
      {rejecting && (
        <ReasonModal
          title="Return this tour plan"
          message="The employee can change the plan and submit it again."
          label="What needs changing"
          confirmLabel="Return"
          danger
          onSubmit={(note) => pharma.rejectTourPlan(id, note).then(onChanged)}
          onClose={() => setRejecting(false)}
        />
      )}
    </Drawer>
  );
}
