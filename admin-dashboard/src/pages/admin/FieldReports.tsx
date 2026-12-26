import { useMemo, useState } from "react";
import { CalendarCheck, CheckCircle2, ClipboardList, Clock, Download, LogOut, SearchX, Sparkles, Users } from "lucide-react";
import { adminApi } from "../../api";
import { InterestBadge, LeadStatusBadge, RoleBadge, StaffStatusBadge } from "../../components/badges";
import { Kpi } from "../../eco/widgets";
import { TableSkeleton } from "../../components/Skeleton";
import { Badge, Button, Empty, ErrorBox, PageHeader, Pagination, SearchBox, Tabs, errorText, useFeedback } from "../../components/ui";
import { fmtDate, fmtDuration, fmtKm, fmtTime, place, ROLE_LABELS } from "../../format";
import { useAsync } from "../../hooks";
import type { Lead, LeadInterest, LeadStatus } from "../../types";

type Section = "leads" | "agents";
const PAGE_SIZE = 25;
const FIELD_ROLES = ["field_agent", "field_supervisor"] as const;

const csvCell = (value: unknown): string => {
  if (value === null || value === undefined) return "";
  let text = String(value);
  if (/^[=+\-@\t\r]/.test(text)) text = `'${text}`;
  return /[",\r\n]/.test(text) ? `"${text.replace(/"/g, '""')}"` : text;
};

function downloadCsv(filename: string, headers: string[], rows: Record<string, unknown>[], keys: string[]) {
  const csv = [headers.map(csvCell).join(","), ...rows.map((r) => keys.map((k) => csvCell(r[k])).join(","))].join("\r\n") + "\r\n";
  const blob = new Blob([csv], { type: "text/csv;charset=utf-8;" });
  const link = document.createElement("a");
  link.href = URL.createObjectURL(blob);
  link.download = filename;
  document.body.appendChild(link);
  link.click();
  link.remove();
  setTimeout(() => URL.revokeObjectURL(link.href), 1000);
}

/** Field tracking reports: leads and field agent attendance, with CSV export. */
export default function FieldReports() {
  const { toast } = useFeedback();
  const [section, setSection] = useState<Section>("leads");
  const [exporting, setExporting] = useState(false);

  // Leads filters
  const [status, setStatus] = useState<"" | LeadStatus>("");
  const [interest, setInterest] = useState<"" | LeadInterest>("");
  const [term, setTerm] = useState("");
  const [page, setPage] = useState(1);

  // Field agents filters
  const [agentRole, setAgentRole] = useState("");
  const [agentStatus, setAgentStatus] = useState("");
  const [agentSearch, setAgentSearch] = useState("");
  const [agentPage, setAgentPage] = useState(1);

  const leads = useAsync(
    () =>
      adminApi.leads({
        status: status || undefined,
        interest: interest || undefined,
        search: term || undefined,
        page,
        limit: PAGE_SIZE,
      }),
    [status, interest, term, page],
  );

  const leadStats = useAsync(() => adminApi.leadStats(), []);
  const support = useAsync(() => Promise.all([adminApi.allStaff(), adminApi.attendanceSummary()]), []);

  const agentRows = useMemo(() => {
    if (!support.data) return [];
    const [staff, attendance] = support.data;
    const q = agentSearch.toLowerCase();
    return staff
      .filter((s) => (FIELD_ROLES as readonly string[]).includes(s.role) || attendance.todayMap[s._id])
      .filter((s) => (!agentRole || s.role === agentRole) && (!agentStatus || s.status === agentStatus))
      .filter((s) => !q || [s.name, s.phone, s.employeeCode, s.district, s.state].some((v) => String(v ?? "").toLowerCase().includes(q)))
      .map((s) => {
        const today = attendance.todayMap[s._id] ?? null;
        const totals = attendance.summaryMap[s._id];
        const onDuty = Boolean(today?.checkedIn && !today?.checkedOut);
        const out = Boolean(today?.checkedOut);
        return {
          staff: s,
          today,
          totals,
          todayLabel: onDuty ? "On duty" : out ? "Checked out" : "Not checked in",
          todayTone: (onDuty ? "green" : out ? "blue" : "amber") as "green" | "blue" | "amber",
        };
      });
  }, [support.data, agentRole, agentStatus, agentSearch]);

  const shownAgents = agentRows.slice((agentPage - 1) * PAGE_SIZE, agentPage * PAGE_SIZE);
  const ls = leadStats.data;
  const onDutyCount = agentRows.filter((r) => r.todayLabel === "On duty").length;
  const checkedOutCount = agentRows.filter((r) => r.todayLabel === "Checked out").length;
  const notCheckedInCount = agentRows.filter((r) => r.todayLabel === "Not checked in").length;
  const totalAgentLeads = agentRows.reduce((sum, r) => sum + (r.staff.leadCount ?? 0), 0);

  const exportCsv = async () => {
    setExporting(true);
    try {
      const today = new Date().toISOString().slice(0, 10);
      if (section === "leads") {
        const all: Lead[] = [];
        for (let p = 1; p <= 50; p += 1) {
          const res = await adminApi.leads({
            status: status || undefined,
            interest: interest || undefined,
            search: term || undefined,
            page: p,
            limit: 100,
          });
          all.push(...(res.items ?? []));
          if (!res.items?.length || all.length >= Number(res.total ?? 0)) break;
        }
        downloadCsv(
          `field-tracking-leads-${today}.csv`,
          ["Property", "Owner", "Phone", "City", "District", "State", "Interest", "Assigned Agent", "Captured By", "Captured Date", "Field Visited", "Status"],
          all.map((l) => ({
            name: l.name,
            owner: l.contact?.ownerName ?? "",
            phone: l.contact?.phone ?? "",
            city: l.location?.city ?? "",
            district: l.location?.district ?? "",
            state: l.location?.state ?? "",
            interest: l.interest ?? "",
            agent: l.assignedAgentName ?? "",
            capturedBy: l.capturedByName ?? "",
            capturedAt: fmtDate(l.capturedAt ?? l.createdAt),
            visited: l.fieldVerified ? "Yes" : "No",
            status: l.status,
          })),
          ["name", "owner", "phone", "city", "district", "state", "interest", "agent", "capturedBy", "capturedAt", "visited", "status"],
        );
      } else {
        downloadCsv(
          `field-tracking-agents-${today}.csv`,
          ["Employee Code", "Name", "Mobile", "Role", "District", "Status", "Leads", "Today", "Check-in", "Check-out", "Hours", "Distance (km)", "Days Present", "Last Present"],
          agentRows.map(({ staff, today: t, totals, todayLabel }) => ({
            code: staff.employeeCode ?? "",
            name: staff.name,
            mobile: staff.phone,
            role: ROLE_LABELS[staff.role] ?? staff.role,
            district: place(staff),
            status: staff.status,
            leads: staff.leadCount ?? 0,
            today: todayLabel,
            checkIn: t?.checkInTime ? fmtTime(t.checkInTime) : "",
            checkOut: t?.checkOutTime ? fmtTime(t.checkOutTime) : "",
            hours: t?.totalWorkingMinutes ? fmtDuration(t.totalWorkingMinutes) : "",
            distance: t?.distanceKm !== null && t?.distanceKm !== undefined ? t.distanceKm : "",
            daysPresent: totals?.daysPresent ?? 0,
            lastPresent: totals?.lastAttendanceDate ? fmtDate(totals.lastAttendanceDate) : "",
          })),
          ["code", "name", "mobile", "role", "district", "status", "leads", "today", "checkIn", "checkOut", "hours", "distance", "daysPresent", "lastPresent"],
        );
      }
    } catch (err) {
      toast(errorText(err), "error");
    } finally {
      setExporting(false);
    }
  };

  return (
    <>
      <PageHeader
        title="Field tracking reports"
        subtitle="Operational reports for leads and field agents."
        actions={
          <Button variant="primary" icon={<Download size={16} />} busy={exporting} onClick={exportCsv}>
            Export CSV
          </Button>
        }
      />
      {section === "leads" ? (
        <div className="kpi-grid kpi-grid-4">
          <Kpi
            tone="blue"
            icon={<ClipboardList size={22} />}
            label="Total leads"
            value={ls?.total ?? "—"}
            hint={status || interest || term ? `${leads.data?.total ?? 0} matching filters` : ls ? `${ls.capturedLast7Days} in last 7 days` : "\u00a0"}
          />
          <Kpi tone="amber" icon={<Clock size={22} />} label="Pending review" value={ls?.pending ?? "—"} />
          <Kpi tone="green" icon={<CheckCircle2 size={22} />} label="Approved" value={ls?.approved ?? "—"} />
          <Kpi tone="violet" icon={<Sparkles size={22} />} label="Converted" value={ls?.converted ?? "—"} hint={ls ? `${ls.interested} interested` : "\u00a0"} />
        </div>
      ) : (
        <div className="kpi-grid kpi-grid-4">
          <Kpi tone="blue" icon={<Users size={22} />} label="Field team" value={support.data ? agentRows.length : "—"} hint={support.data ? `${notCheckedInCount} not checked in` : "\u00a0"} />
          <Kpi tone="green" icon={<CalendarCheck size={22} />} label="On duty now" value={support.data ? onDutyCount : "—"} />
          <Kpi tone="teal" icon={<LogOut size={22} />} label="Checked out" value={support.data ? checkedOutCount : "—"} />
          <Kpi tone="violet" icon={<ClipboardList size={22} />} label="Assigned leads" value={support.data ? totalAgentLeads : "—"} />
        </div>
      )}
      <div className="card">
        <div className="toolbar">
          <Tabs<Section>
            value={section}
            onChange={setSection}
            items={[
              { value: "leads", label: "Leads" },
              { value: "agents", label: "Field agents" },
            ]}
          />
          <div className="filters">
            {section === "leads" ? (
              <>
                <SearchBox placeholder="Property, owner, phone, city…" label="Search leads" value={term} onSearch={(t) => (setTerm(t), setPage(1))} />
                <select
                  value={status}
                  onChange={(e) => {
                    setStatus(e.target.value as "" | LeadStatus);
                    setPage(1);
                  }}
                  aria-label="Status"
                >
                  <option value="">All statuses</option>
                  <option value="pending">Pending</option>
                  <option value="approved">Approved</option>
                  <option value="converted">Converted</option>
                  <option value="rejected">Rejected</option>
                </select>
                <select
                  value={interest}
                  onChange={(e) => {
                    setInterest(e.target.value as "" | LeadInterest);
                    setPage(1);
                  }}
                  aria-label="Interest"
                >
                  <option value="">Any interest</option>
                  <option value="Interested">Interested</option>
                  <option value="Follow-up Required">Follow-up Required</option>
                  <option value="Not Interested">Not Interested</option>
                </select>
              </>
            ) : (
              <>
                <SearchBox placeholder="Name, mobile, code, district…" label="Search field agents" value={agentSearch} onSearch={(t) => (setAgentSearch(t), setAgentPage(1))} />
                <select
                  value={agentRole}
                  onChange={(e) => {
                    setAgentRole(e.target.value);
                    setAgentPage(1);
                  }}
                  aria-label="Role"
                >
                  <option value="">All field roles</option>
                  <option value="field_agent">Field agent</option>
                  <option value="field_supervisor">Supervisor</option>
                </select>
                <select
                  value={agentStatus}
                  onChange={(e) => {
                    setAgentStatus(e.target.value);
                    setAgentPage(1);
                  }}
                  aria-label="Status"
                >
                  <option value="">All statuses</option>
                  <option value="active">Active</option>
                  <option value="suspended">Suspended</option>
                </select>
              </>
            )}
          </div>
        </div>

        {section === "leads" ? (
          leads.error ? (
            <ErrorBox error={leads.error} onRetry={() => leads.reload()} />
          ) : !leads.data ? (
            <TableSkeleton head={["Property", "Owner", "Location", "Interest", "Field agent", "Captured", "Status"]} />
          ) : !leads.data.items.length ? (
            <Empty icon={term || status || interest ? <SearchX size={28} /> : <ClipboardList size={28} />} title={term || status || interest ? "No leads match" : "No leads yet"}>
              {term || status || interest ? "Try another search or filter." : "Leads that agents and lead executives add appear here."}
            </Empty>
          ) : (
            <>
              <div className={`table-wrap${leads.loading ? " is-reloading" : ""}`}>
                <table className="table table-cards">
                  <thead>
                    <tr>
                      <th>Property</th>
                      <th>Owner</th>
                      <th>Location</th>
                      <th>Interest</th>
                      <th>Field agent</th>
                      <th>Captured</th>
                      <th>Status</th>
                    </tr>
                  </thead>
                  <tbody>
                    {leads.data.items.map((l) => (
                      <tr key={l._id}>
                        <td>{l.name}</td>
                        <td data-label="Owner">
                          <div>{l.contact?.ownerName || "—"}</div>
                          <div className="cell-sub">{l.contact?.phone || "—"}</div>
                        </td>
                        <td data-label="Location">{[l.location?.city, l.location?.district, l.location?.state].filter(Boolean).join(", ") || "—"}</td>
                        <td data-label="Interest"><InterestBadge interest={l.interest} /></td>
                        <td data-label="Field agent">{l.assignedAgentName || <Badge>Unassigned</Badge>}</td>
                        <td data-label="Captured">
                          <div>{l.capturedByName || "—"}</div>
                          <div className="cell-sub">{fmtDate(l.capturedAt ?? l.createdAt)}</div>
                        </td>
                        <td data-label="Status"><LeadStatusBadge status={l.status} /></td>
                      </tr>
                    ))}
                  </tbody>
                </table>
              </div>
              <Pagination page={page} limit={PAGE_SIZE} total={leads.data.total} onPage={setPage} />
            </>
          )
        ) : support.error ? (
          <ErrorBox error={support.error} onRetry={() => support.reload()} />
        ) : !support.data ? (
          <TableSkeleton head={["Agent", "Role", "District", "Status", "Leads", "Today", "Hours", "Distance", "Days present"]} />
        ) : !shownAgents.length ? (
          <Empty icon={<Users size={28} />} title={agentSearch || agentRole || agentStatus ? "Nobody matches" : "No field agents yet"}>
            {agentSearch || agentRole || agentStatus ? "Try another search or filter." : "Add field agents under Staff."}
          </Empty>
        ) : (
          <>
            <div className="table-wrap">
              <table className="table table-cards">
                <thead>
                  <tr>
                    <th>Agent</th>
                    <th>Role</th>
                    <th>District</th>
                    <th>Status</th>
                    <th className="num">Leads</th>
                    <th>Today</th>
                    <th className="num">Hours</th>
                    <th className="num">Distance</th>
                    <th className="num">Days present</th>
                  </tr>
                </thead>
                <tbody>
                  {shownAgents.map(({ staff, today, totals, todayLabel, todayTone }) => (
                    <tr key={staff._id}>
                      <td>
                        <div className="cell-title">{staff.name}</div>
                        <div className="cell-sub">{[staff.employeeCode, staff.phone].filter(Boolean).join(" · ")}</div>
                      </td>
                      <td data-label="Role"><RoleBadge role={staff.role} /></td>
                      <td data-label="District">{place(staff) || "—"}</td>
                      <td data-label="Status"><StaffStatusBadge status={staff.status} /></td>
                      <td data-label="Leads" className="num">{staff.leadCount ?? 0}</td>
                      <td data-label="Today"><Badge tone={todayTone}>{todayLabel}</Badge></td>
                      <td data-label="Hours" className="num">{today?.totalWorkingMinutes ? fmtDuration(today.totalWorkingMinutes) : "—"}</td>
                      <td data-label="Distance" className="num">{today?.distanceKm !== null && today?.distanceKm !== undefined ? fmtKm(today.distanceKm) : "—"}</td>
                      <td data-label="Days present" className="num">{totals?.daysPresent ?? 0}</td>
                    </tr>
                  ))}
                </tbody>
              </table>
            </div>
            <Pagination page={agentPage} limit={PAGE_SIZE} total={agentRows.length} onPage={setAgentPage} />
          </>
        )}
      </div>
    </>
  );
}
