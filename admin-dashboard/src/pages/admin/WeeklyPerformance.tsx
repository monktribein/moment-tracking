import { useState, type FormEvent } from "react";
import { Target, Users } from "lucide-react";
import { METRIC_LABELS, PerformanceCard } from "../../components/PerformanceReport";
import { Button, Empty, ErrorBox, Field, Modal, PageHeader, Spinner, Tabs } from "../../components/ui";
import { eco, type PerformanceMetric, type PerformanceRow } from "../../eco/api";
import { inDate, monthLabel, todayIn } from "../../eco/format";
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
  const rows = (x?.rows ?? []).filter((r) => show === "all" || (show === "low" ? r.low : !r.hasTarget));

  return (
    <>
      <PageHeader title="Weekly performance" subtitle={x ? `${inDate(x.from)} to ${inDate(x.to)}, against the week's share of the monthly target.` : undefined} />
      {data.error ? (
        <ErrorBox error={data.error} onRetry={() => data.reload()} />
      ) : !x ? (
        <Spinner />
      ) : (
        <div className="card">
          <div className="toolbar">
            <Tabs<Show>
              value={show}
              onChange={setShow}
              items={[
                { value: "all", label: "All employees", count: x.rows.length },
                { value: "low", label: `Below ${x.threshold}%`, count: x.lowCount },
                { value: "none", label: "No target", count: x.noTargetCount },
              ]}
            />
            <div className="filters">
              <Field label="Week ending">{(id) => <input id={id} type="date" max={todayIn()} value={to || x.to} onChange={(e) => setTo(e.target.value)} />}</Field>
            </div>
          </div>
          {rows.length ? (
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
