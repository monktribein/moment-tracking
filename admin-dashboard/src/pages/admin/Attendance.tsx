import { useMemo, useState } from "react";
import { useNavigate } from "react-router-dom";
import { CalendarCheck, CalendarX, Clock, LogOut, RefreshCw, Users } from "lucide-react";
import { adminApi } from "../../api";
import { RoleBadge } from "../../components/badges";
import { TableSkeleton } from "../../components/Skeleton";
import { Badge, Button, Empty, ErrorBox, PageHeader, SearchBox, StatCard, Tabs } from "../../components/ui";
import { fmtDate, fmtDuration, fmtKm, fmtTime, place } from "../../format";
import { useAsync, useInterval } from "../../hooks";

type Show = "all" | "duty" | "out" | "absent";

export default function Attendance() {
  const navigate = useNavigate();
  const data = useAsync(() => Promise.all([adminApi.allStaff(), adminApi.attendanceSummary()]), []);
  useInterval(() => data.reload(true), 60_000);
  const [show, setShow] = useState<Show>("all");
  const [search, setSearch] = useState("");

  const rows = useMemo(() => {
    if (!data.data) return [];
    const [staff, attendance] = data.data;
    return staff
      .filter((s) => s.role === "field_agent" || s.role === "field_supervisor" || attendance.todayMap[s._id])
      .map((s) => {
        const today = attendance.todayMap[s._id] ?? null;
        const totals = attendance.summaryMap[s._id];
        const onDuty = Boolean(today?.checkedIn && !today?.checkedOut);
        const out = Boolean(today?.checkedOut);
        return { staff: s, today, totals, onDuty, out, absent: !today?.checkedIn };
      })
      .sort((a, b) => Number(b.onDuty) - Number(a.onDuty) || Number(b.out) - Number(a.out) || a.staff.name.localeCompare(b.staff.name));
  }, [data.data]);

  const counts = {
    all: rows.length,
    duty: rows.filter((r) => r.onDuty).length,
    out: rows.filter((r) => r.out).length,
    absent: rows.filter((r) => r.absent).length,
  };
  const count = (key: Show) => (data.data ? counts[key] : "—");

  const shown = rows.filter((r) => {
    if (show === "duty" && !r.onDuty) return false;
    if (show === "out" && !r.out) return false;
    if (show === "absent" && !r.absent) return false;
    const q = search.toLowerCase();
    return !q || [r.staff.name, r.staff.phone, r.staff.district, r.staff.employeeCode].some((v) => String(v ?? "").toLowerCase().includes(q));
  });

  return (
    <>
      <PageHeader
        title="Attendance"
        subtitle={`Today, ${fmtDate(new Date())}. Open someone to see their shifts and routes.`}
        actions={
          <Button icon={<RefreshCw size={16} />} onClick={() => data.reload(true)}>
            Refresh
          </Button>
        }
      />
      {data.error && !data.data ? (
        <ErrorBox error={data.error} onRetry={() => data.reload()} />
      ) : (
        <>
          <div className="stat-grid stat-grid-4">
            <StatCard label="Field team" value={count("all")} icon={<CalendarCheck size={20} />} onClick={() => setShow("all")} />
            <StatCard label="On duty now" value={count("duty")} tone="green" icon={<Clock size={20} />} onClick={() => setShow("duty")} />
            <StatCard label="Checked out" value={count("out")} tone="blue" icon={<LogOut size={20} />} onClick={() => setShow("out")} />
            <StatCard label="Not checked in" value={count("absent")} tone="amber" icon={<CalendarX size={20} />} onClick={() => setShow("absent")} />
          </div>
          <div className="card">
            <div className="toolbar">
              <Tabs<Show>
                value={show}
                onChange={setShow}
                items={[
                  { value: "all", label: "Everyone", count: count("all") },
                  { value: "duty", label: "On duty", count: count("duty") },
                  { value: "out", label: "Checked out", count: count("out") },
                  { value: "absent", label: "Not checked in", count: count("absent") },
                ]}
              />
              <div className="toolbar-right">
                <SearchBox placeholder="Search name, phone, district…" value={search} onSearch={setSearch} />
              </div>
            </div>
            {!data.data ? (
              <TableSkeleton head={["Name", "District", "Today", "Check-in", "Check-out", "Hours", "Distance", "Days present", "Last present"]} />
            ) : !shown.length ? (
              <Empty
                icon={<Users size={28} />}
                title={rows.length ? (search ? "Nobody matches" : "Nobody here right now") : "No field agents yet"}
                action={!rows.length && <Button variant="primary" onClick={() => navigate("/staff")}>Go to Staff</Button>}
              >
                {rows.length ? "Try another search or tab." : "Add your field agents under Staff. Their check-ins then appear here."}
              </Empty>
            ) : (
              <div className="table-wrap">
                <table className="table table-cards">
                  <thead>
                    <tr>
                      <th>Name</th>
                      <th>District</th>
                      <th>Today</th>
                      <th>Check-in</th>
                      <th>Check-out</th>
                      <th className="num">Hours</th>
                      <th className="num">Distance</th>
                      <th className="num">Days present</th>
                      <th>Last present</th>
                    </tr>
                  </thead>
                  <tbody>
                    {shown.map(({ staff, today, totals, onDuty, out }) => (
                      <tr key={staff._id} className="clickable" onClick={() => navigate(`/tracking?agent=${staff._id}&tab=shifts`)}>
                        <td>
                          <div className="cell-title">{staff.name}</div>
                          <div className="cell-sub">
                            <RoleBadge role={staff.role} />
                          </div>
                        </td>
                        <td data-label="District">{place(staff) || "—"}</td>
                        <td data-label="Today">{onDuty ? <Badge tone="green">On duty</Badge> : out ? <Badge tone="blue">Checked out</Badge> : <Badge tone="amber">Not checked in</Badge>}</td>
                        <td data-label="Check-in" className="nowrap">{today?.checkInTime ? fmtTime(today.checkInTime) : "—"}</td>
                        <td data-label="Check-out" className="nowrap">{today?.checkOutTime ? fmtTime(today.checkOutTime) : "—"}</td>
                        <td data-label="Hours" className="num">{today?.totalWorkingMinutes ? fmtDuration(today.totalWorkingMinutes) : "—"}</td>
                        <td data-label="Distance" className="num">{today?.distanceKm !== null && today?.distanceKm !== undefined ? fmtKm(today.distanceKm) : "—"}</td>
                        <td data-label="Days present" className="num">{totals?.daysPresent ?? 0}</td>
                        <td data-label="Last present" className="nowrap">{totals?.lastAttendanceDate ? fmtDate(totals.lastAttendanceDate) : "—"}</td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
            )}
          </div>
        </>
      )}
    </>
  );
}
