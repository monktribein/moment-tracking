import { useEffect, useState } from "react";
import { useNavigate } from "react-router-dom";
import { getSession } from "../api";
import { tokenExpiry } from "../auth";
import { eco, type WeeklyPerformance } from "../eco/api";
import { inDate } from "../eco/format";
import { PerformanceCard } from "./PerformanceReport";
import { Button, Modal } from "./ui";

const SEEN_KEY = "mt-weekly-report-seen";

/**
 * Right after a Super Admin signs in: the week's report of every employee below half of their target.
 * Once per sign-in (a page refresh does not repeat it), and nothing when nobody is below.
 */
export function WeeklyReportPopup() {
  const navigate = useNavigate();
  const [report, setReport] = useState<WeeklyPerformance | null>(null);

  useEffect(() => {
    // Every sign-in and company switch gets a new token, so its expiry tells sign-ins apart.
    const token = getSession()?.token;
    const signIn = token ? String(tokenExpiry(token)) : "";
    if (!signIn || localStorage.getItem(SEEN_KEY) === signIn) return;
    let live = true;
    eco
      .weeklyPerformance()
      .then((r) => {
        if (!live) return;
        localStorage.setItem(SEEN_KEY, signIn);
        if (r.lowCount) setReport(r);
      })
      .catch(() => undefined); // the dashboard works without it; the next page load tries again
    return () => {
      live = false;
    };
  }, []);

  if (!report) return null;
  const close = () => setReport(null);
  return (
    <Modal
      wide
      title={`Weekly report: ${report.lowCount} employee${report.lowCount === 1 ? "" : "s"} below ${report.threshold}% of target`}
      onClose={close}
      footer={
        <>
          <Button onClick={close}>Close</Button>
          <Button variant="primary" onClick={() => (close(), navigate("/performance"))}>
            See all employees
          </Button>
        </>
      }
    >
      <p className="muted small">
        {inDate(report.from)} to {inDate(report.to)}, against the week's share of the monthly target.
        {report.noTargetCount > 0 && ` ${report.noTargetCount} employee(s) have no target yet, so they are not judged.`}
      </p>
      {report.rows.filter((r) => r.low).map((r) => (
        <PerformanceCard key={r.employeeId} row={r} threshold={report.threshold} />
      ))}
    </Modal>
  );
}
