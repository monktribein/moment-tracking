import { useState } from "react";
import { useSearchParams } from "react-router-dom";
import { Check, ClipboardCheck, Plus, X } from "lucide-react";
import type { Row } from "../../../admin-dashboard/src/eco/api";
import { inDate, inDateTime, todayIn, words } from "../../../admin-dashboard/src/eco/format";
import { pharma, WORK_TYPES, type PartyType } from "../pharmaApi";
import { DataTable, KV, ReasonModal, StatusBadge, useAction, usePaged } from "../../../admin-dashboard/src/eco/ui";
import { useViewer } from "../../../admin-dashboard/src/eco/viewer";
import { can } from "../../../admin-dashboard/src/eco/access";
import { ListSkeleton, TableSkeleton, TextSkeleton } from "../../../admin-dashboard/src/components/Skeleton";
import { Badge, Button, Drawer, Empty, ErrorBox, Field, PageHeader, SearchBox, Tabs } from "../../../admin-dashboard/src/components/ui";
import { changeRow, useAsync } from "../../../admin-dashboard/src/hooks";
import { DistanceBadge, RecordVisit } from "./Visits";

const addDays = (day: string, n: number) => {
  const d = new Date(`${day}T00:00:00Z`);
  d.setUTCDate(d.getUTCDate() + n);
  return d.toISOString().slice(0, 10);
};

const PARTY: Record<PartyType, { label: string; tone: "blue" | "green" | "violet" }> = {
  doctor: { label: "Doctor", tone: "blue" },
  chemist: { label: "Chemist", tone: "green" },
  stockist: { label: "Stockist", tone: "violet" },
};

export default function DcrPage() {
  const viewer = useViewer();
  const mine = can(viewer, "dcr.submit") && !!viewer.employeeId;
  const review = can(viewer, "dcr.approve");
  const [params] = useSearchParams();
  const [tab, setTab] = useState<"day" | "team">(mine && params.get("tab") !== "team" ? "day" : "team");
  return (
    <>
      <PageHeader title="Daily Call Reports" subtitle="The day's calls come from the visits recorded, so nothing is typed twice. Managers approve their team's reports." />
      {mine && review && (
        <Tabs
          value={tab}
          onChange={setTab}
          items={[
            { value: "day", label: "My day" },
            { value: "team", label: "Team reports" },
          ]}
        />
      )}
      {tab === "day" && mine ? <MyDay /> : <TeamReports />}
    </>
  );
}

/** The caller's day: visits so far, then the DCR form (work type, area, remarks). */
function MyDay() {
  const today = todayIn();
  const [date, setDate] = useState(today);
  const [recording, setRecording] = useState(false);
  const day = useAsync(() => pharma.dcrDay({ date }), [date]);
  // After changing the date, the data on hand still belongs to the day before.
  const d = day.data?.date === date ? day.data : undefined;
  const [workType, setWorkType] = useState("field");
  const [area, setArea] = useState("");
  const [remarks, setRemarks] = useState("");
  const { busy, run } = useAction();

  const submit = async () => {
    if (await run(() => pharma.submitDcr({ date, workType, area: area.trim() || undefined, remarks: remarks.trim() || undefined }), "Daily Call Report submitted")) day.reload(true);
  };

  return (
    <div className="stack">
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <input type="date" value={date} max={today} min={addDays(today, -31)} onChange={(e) => setDate(e.target.value)} aria-label="Day" />
            {d?.planned && (
              <span className="muted small">
                Planned: {words(d.planned.workType)}
                {d.planned.area ? ` · ${d.planned.area}` : ""} · {d.planned.doctorIds.length} doctors, {d.planned.chemistIds.length} chemists
              </span>
            )}
          </div>
          {date === today && (!d?.dcr || d.dcr.status === "rejected") && (
            <Button icon={<Plus size={15} />} onClick={() => setRecording(true)}>Record visit</Button>
          )}
        </div>
        {day.error ? (
          <ErrorBox error={day.error} onRetry={() => day.reload()} />
        ) : !d ? (
          <TableSkeleton head={["Time", "Visited", "Joint working", "GPS"]} rows={4} lines={1} />
        ) : (
          <>
            <div className="kpi-row">
              <Badge tone="blue">{d.counts.doctorCalls} doctor calls</Badge>
              <Badge tone="green">{d.counts.chemistCalls} chemist calls</Badge>
              <Badge tone="violet">{d.counts.stockistCalls} stockist calls</Badge>
            </div>
            {!d.visits.length ? (
              <Empty icon={<ClipboardCheck size={28} />} title="No visits recorded for this day">
                Record each call while you are there; it appears here and in the report.
              </Empty>
            ) : (
              <div className="table-wrap">
                <table className="table table-cards">
                  <thead>
                    <tr><th>Time</th><th>Visited</th><th>Joint working</th><th>GPS</th></tr>
                  </thead>
                  <tbody>
                    {d.visits.map((v: Row) => (
                      <tr key={v.id}>
                        <td>{inDateTime(v.checkinAt).split(",").pop()}</td>
                        <td data-label="Visited"><span className="inline-gap"><Badge tone={PARTY[v.partyType as PartyType].tone}>{PARTY[v.partyType as PartyType].label}</Badge> {v.partyName}</span></td>
                        <td data-label="Joint working">{v.jointEmployeeName ?? "—"}</td>
                        <td data-label="GPS"><DistanceBadge metres={v.distanceM} /></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </>
        )}
      </div>

      {!d && !day.error && (
        <div className="card">
          <TextSkeleton lines={5} />
        </div>
      )}
      {d && (
        <div className="card">
          <h3 style={{ marginTop: 0 }}>Report for {inDate(date)}</h3>
          {d.dcr && (
            <div className="stack" style={{ marginBottom: 12 }}>
              <div className="inline-gap">
                <StatusBadge status={d.dcr.status} /> <span className="muted small">submitted {inDateTime(d.dcr.submittedAt)}</span>
              </div>
              {d.dcr.reviewedByName && (
                <p className="small">
                  {d.dcr.status === "approved" ? "Approved" : "Returned"} by {d.dcr.reviewedByName}
                  {d.dcr.reviewNote ? `: “${d.dcr.reviewNote}”` : ""}
                </p>
              )}
            </div>
          )}
          {d.canSubmit ? (
            <div className="form">
              <div className="grid-2">
                <Field label="Work type" required>
                  {(id) => (
                    <select id={id} value={workType} onChange={(e) => setWorkType(e.target.value)}>
                      {WORK_TYPES.map((w) => (
                        <option key={w} value={w}>{words(w)}</option>
                      ))}
                    </select>
                  )}
                </Field>
                <Field label="Area worked">{(id) => <input id={id} maxLength={200} value={area} placeholder={d.planned?.area ?? "e.g. Saket, South Delhi"} onChange={(e) => setArea(e.target.value)} />}</Field>
              </div>
              <Field label="Remarks">{(id) => <textarea id={id} rows={2} maxLength={2000} value={remarks} onChange={(e) => setRemarks(e.target.value)} />}</Field>
              <div>
                <Button variant="primary" busy={busy} onClick={submit} icon={<Check size={15} />}>
                  {d.dcr?.status === "rejected" ? "Submit again" : "Submit report"}
                </Button>
                <p className="muted small">Once submitted, no more visits can be added for this day unless your manager returns the report.</p>
              </div>
            </div>
          ) : (
            !d.dcr && <p className="muted">Reports can be filed for today and the last 3 days.</p>
          )}
        </div>
      )}
      {recording && <RecordVisit onClose={() => setRecording(false)} onSaved={() => (setRecording(false), day.reload(true))} />}
    </div>
  );
}

function TeamReports() {
  const viewer = useViewer();
  const review = can(viewer, "dcr.approve");
  const [status, setStatus] = useState(review ? "submitted" : "");
  const [from, setFrom] = useState(addDays(todayIn(), -30));
  const [to, setTo] = useState(todayIn());
  const [term, setTerm] = useState("");
  const [open, setOpen] = useState<Row | null>(null);
  const list = usePaged((page) => pharma.dcrs({ page, limit: 25, status, from, to, search: term, sort: "reportDate", order: "desc" }), [status, from, to, term]);
  const { run } = useAction();
  // Approved on screen at once; the report comes back if the server refuses.
  const approve = (r: Row) => {
    setOpen(null);
    void run(() => list.optimistic(changeRow(r.id, status === "submitted" ? null : { status: "approved" }), () => pharma.approveDcr(r.id)), "Report approved");
  };

  return (
    <div className="card">
      <div className="toolbar">
        <div className="filters">
          <SearchBox placeholder="Employee, area…" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
          <select value={status} onChange={(e) => (setStatus(e.target.value), list.setPage(1))} aria-label="Status">
            <option value="">All</option>
            <option value="submitted">Waiting for approval</option>
            <option value="approved">Approved</option>
            <option value="rejected">Returned</option>
          </select>
          <input type="date" value={from} max={to} onChange={(e) => (setFrom(e.target.value), list.setPage(1))} aria-label="From" />
          <input type="date" value={to} min={from} onChange={(e) => (setTo(e.target.value), list.setPage(1))} aria-label="To" />
        </div>
      </div>
      <DataTable
        state={list}
        filtered={Boolean(term)}
        empty={status === "submitted" ? "No reports waiting for approval" : "No reports in this period"}
        emptyIcon={<ClipboardCheck size={28} />}
        emptyHint={status === "submitted" ? "Reports that your team submits appear here." : "Choose other dates or another status."}
        onRow={setOpen}
        columns={[
          { key: "date", label: "Day", render: (r) => inDate(r.reportDate) },
          { key: "employee", label: "Employee", render: (r) => (<><div className="cell-title">{r.employeeName}</div><div className="cell-sub">{r.employeeCode}</div></>) },
          { key: "work", label: "Work", render: (r) => (<><div>{words(r.workType)}</div><div className="cell-sub">{r.area ?? ""}</div></>) },
          { key: "calls", label: "Calls (Dr / Ch / St)", render: (r) => `${r.doctorCalls} / ${r.chemistCalls} / ${r.stockistCalls}` },
          { key: "status", label: "Status", render: (r) => <StatusBadge status={r.status} label={r.status === "submitted" ? "Waiting" : r.status === "rejected" ? "Returned" : undefined} /> },
        ]}
      />
      {open && <DcrDrawer dcr={open} canReview={review && open.employeeId !== viewer.employeeId} onClose={() => setOpen(null)} onApprove={() => approve(open)} onChanged={() => (setOpen(null), list.reload(true))} />}
    </div>
  );
}

function DcrDrawer({ dcr, canReview, onClose, onApprove, onChanged }: { dcr: Row; canReview: boolean; onClose: () => void; onApprove: () => void; onChanged: () => void }) {
  const day = useAsync(() => pharma.dcrDay({ date: dcr.reportDate, employeeId: dcr.employeeId }), [dcr.id]);
  const [rejecting, setRejecting] = useState(false);
  const waiting = dcr.status === "submitted" && canReview;
  return (
    <Drawer
      title={`${dcr.employeeName} · ${inDate(dcr.reportDate)}`}
      subtitle={`${words(dcr.workType)}${dcr.area ? ` · ${dcr.area}` : ""}`}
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
      <div className="stack">
        <KV
          items={[
            ["Status", <StatusBadge key="s" status={dcr.status} />],
            ["Calls", `${dcr.doctorCalls} doctors · ${dcr.chemistCalls} chemists · ${dcr.stockistCalls} stockists`],
            ["Submitted", inDateTime(dcr.submittedAt)],
            ["Reviewed", dcr.reviewedByName ? `${dcr.reviewedByName}, ${inDateTime(dcr.reviewedAt)}` : "—"],
            ["Remarks", dcr.remarks ?? "—"],
          ]}
        />
        {dcr.reviewNote && <p className="small">Review note: “{dcr.reviewNote}”</p>}
        <h3>Visits</h3>
        {day.error ? (
          <ErrorBox error={day.error} />
        ) : !day.data ? (
          <ListSkeleton rows={3} picture={false} />
        ) : !day.data.visits.length ? (
          <p className="muted">No visits recorded that day.</p>
        ) : (
          <ul className="mini-list">
            {day.data.visits.map((v: Row) => (
              <li key={v.id}>
                <div className="mini-main">
                  <div className="cell-title inline-gap"><Badge tone={PARTY[v.partyType as PartyType].tone}>{PARTY[v.partyType as PartyType].label}</Badge> {v.partyName}</div>
                  <div className="cell-sub">{inDateTime(v.checkinAt).split(",").pop()}{v.jointEmployeeName ? ` · with ${v.jointEmployeeName}` : ""}{v.feedback ? ` · ${v.feedback}` : ""}</div>
                </div>
                <span className="mini-side"><DistanceBadge metres={v.distanceM} /></span>
              </li>
            ))}
          </ul>
        )}
        {day.data?.planned && (
          <p className="muted small">
            Planned that day: {day.data.planned.doctorIds.length} doctors, {day.data.planned.chemistIds.length} chemists, {day.data.planned.stockistIds.length} stockists
            {day.data.planned.area ? ` in ${day.data.planned.area}` : ""}.
          </p>
        )}
      </div>
      {rejecting && (
        <ReasonModal
          title="Return this report"
          message="The employee can add the missing visits and submit it again."
          label="What needs fixing"
          confirmLabel="Return"
          danger
          onSubmit={(note) => pharma.rejectDcr(dcr.id, note).then(onChanged)}
          onClose={() => setRejecting(false)}
        />
      )}
    </Drawer>
  );
}
