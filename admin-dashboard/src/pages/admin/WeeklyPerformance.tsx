import { useState, type FormEvent } from "react";
import { Target, Users } from "lucide-react";
import { METRIC_LABELS, PerformanceCard } from "../../components/PerformanceReport";
import { Loading, Skeleton } from "../../components/Skeleton";
import { Button, Empty, ErrorBox, Field, Modal, PageHeader, Tabs } from "../../components/ui";
import { eco, type PerformanceMetric, type PerformanceRow } from "../../eco/api";
import { inDate, monthLabel, todayIn } from "../../eco/format";
import { addDays } from "../../format";
import { useAction } from "../../eco/ui";
import { useAsync } from "../../hooks";

type Show = "low" | "all" | "none";

/** Every employee's last 7 days against target, and where the Super Admin sets the monthly targets. */
export default function WeeklyPerformance() {
  const [to, setTo] = useState("");
  const [show, setShow] = useState<Show>("all");
  const [editing, setEditing] = useState<PerformanceRow | null>(null);
  const data = useAsync(() => eco.weeklyPerformance(to || undefined), [to]);
  const x = data.data;
  const until = to || addDays(todayIn(), -1); // the week the server takes by itself: up to yesterday
  const rows = (x?.rows ?? []).filter((r) => show === "all" || (show === "low" ? r.low : !r.hasTarget));

  return (
    <>
      <PageHeader title="Weekly performance" subtitle={`${inDate(x?.from ?? addDays(until, -6))} to ${inDate(x?.to ?? until)}, against the week's share of the monthly target.`} />
      {data.error ? (
        <ErrorBox error={data.error} onRetry={() => data.reload()} />
      ) : (
        <div className="card">
          <div className="toolbar">
            <Tabs<Show>
              value={show}
              onChange={setShow}
              items={[
                { value: "all", label: "All employees", count: x?.rows.length ?? "—" },
                { value: "low", label: `Below ${x?.threshold ?? 50}%`, count: x?.lowCount ?? "—" },
                { value: "none", label: "No target", count: x?.noTargetCount ?? "—" },
              ]}
            />
            <div className="filters">
              <Field label="Week ending">{(id) => <input id={id} type="date" max={todayIn()} value={to || x?.to || until} onChange={(e) => setTo(e.target.value)} />}</Field>
            </div>
          </div>
          {!x ? (
            <PerformanceSkeleton />
          ) : rows.length ? (
            rows.map((r) => (
              <PerformanceCard
                key={r.employeeId}
                row={r}
                threshold={x.threshold}
                actions={
                  <Button size="sm" icon={<Target size={14} />} onClick={() => setEditing(r)}>
                    {r.hasTarget ? "Edit target" : "Set target"}
                  </Button>
                }
              />
            ))
          ) : (
            <Empty icon={<Users size={28} />} title={show === "low" ? "Nobody is below target this week" : show === "none" ? "Everyone has a target" : "No employees yet"} />
          )}
        </div>
      )}
      {editing && x && <TargetModal row={editing} month={x.to.slice(0, 7)} onClose={() => setEditing(null)} onSaved={() => (setEditing(null), data.reload(true))} />}
    </>
  );
}

/** Cards of the size of a person's week. */
const PerformanceSkeleton = () => (
  <Loading>
    {[190, 150, 210, 170].map((width) => (
      <section key={width} className="perf-card">
        <Skeleton width={width} height={14} style={{ marginTop: 4 }} />
        <Skeleton width={120} height={11} style={{ marginTop: 9 }} />
        <div className="perf-facts" style={{ marginTop: 22 }}>
          {[0, 1].map((side) => (
            <div key={side}>
              <Skeleton width={56} height={10} />
              <Skeleton width="92%" height={12} style={{ marginTop: 11 }} />
              <Skeleton width="92%" height={12} style={{ marginTop: 9 }} />
            </div>
          ))}
        </div>
      </section>
    ))}
  </Loading>
);

const FIELD: Record<PerformanceMetric, string> = {
  units: "targetUnits",
  amount: "targetAmount",
  visits: "targetVisits",
  leads: "targetLeads",
  calls: "targetCalls",
  jobs: "targetJobs",
  attendance: "targetAttendance",
};

function TargetModal({ row, month, onClose, onSaved }: { row: PerformanceRow; month: string; onClose: () => void; onSaved: () => void }) {
  const [values, setValues] = useState<Partial<Record<PerformanceMetric, string>>>(() => Object.fromEntries(row.metrics.map((m) => [m, String(row.monthlyTarget[m] ?? 0)])));
  const { busy, run } = useAction();

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const targets = Object.fromEntries(row.metrics.map((m) => [FIELD[m], Number(values[m]) || 0]));
    if (await run(() => eco.savePerformanceTarget({ month, employeeId: row.employeeId, ...targets }), "Target saved")) onSaved();
  };

  return (
    <Modal
      title={`${row.employeeName}: target for ${monthLabel(month)}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="performance-target" busy={busy}>
            Save target
          </Button>
        </>
      }
    >
      <form id="performance-target" className="form" onSubmit={submit}>
        <div className="grid-2">
          {row.metrics.map((m) => (
            <Field key={m} label={`${METRIC_LABELS[m]}${m === "amount" ? " (₹)" : ""}`}>
              {(id) => (
                <input
                  id={id}
                  type="number"
                  min="0"
                  max={m === "attendance" ? 31 : undefined}
                  step={m === "amount" ? "0.01" : "1"}
                  value={values[m] ?? ""}
                  onChange={(e) => setValues((v) => ({ ...v, [m]: e.target.value }))}
                />
              )}
            </Field>
          ))}
        </div>
        <p className="muted small">Numbers are for the whole month; 0 means it is not measured. The target carries on to the next months until you change it.</p>
      </form>
    </Modal>
  );
}
