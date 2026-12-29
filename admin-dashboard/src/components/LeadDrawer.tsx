import { useEffect, useState, type ReactNode } from "react";
import { CheckCircle2, Clock, ExternalLink, ImageOff, MapPin, Pencil, Phone, Star, Trash2, UserCheck } from "lucide-react";
import { adminApi, staffApi, type LeadDecision } from "../api";
import { Stars } from "../eco/Stars";
import { fmtDateTime, fmtDuration, fmtKm, fmtMoney, hasFix, mapsUrl, place, roleLabel } from "../format";
import { useAsync } from "../hooks";
import type { Lead, LeadReview, LeadStatus, LeadVisit, Region, Staff } from "../types";
import { InterestBadge, LeadStatusBadge } from "./badges";
import { AgentOptions, LeadForm, type LeadMode } from "./LeadForm";
import { DetailsSkeleton } from "./Skeleton";
import { Badge, Button, Drawer, ErrorBox, Photo, errorText, useFeedback } from "./ui";

const DECISIONS: {
  decision: LeadDecision;
  label: string;
  done: string;
  variant: "success" | "danger" | "primary" | "secondary";
  next: LeadStatus;
  /** `done`: the agent has completed it. */
  when: (s: LeadStatus, done: boolean) => boolean;
}[] = [
  { decision: "approve", next: "approved", label: "Approve", done: "Lead approved", variant: "success", when: (s) => s === "pending" || s === "rejected" },
  { decision: "convert", next: "converted", label: "Mark converted", done: "Lead marked as converted", variant: "primary", when: (s) => s === "approved" },
  { decision: "reject", next: "rejected", label: "Reject", done: "Lead rejected", variant: "danger", when: (s) => s === "pending" || s === "approved" },
  { decision: "reopen", next: "pending", label: "Reopen for the agent", done: "Lead reopened. The agent can update it again.", variant: "secondary", when: (s, done) => s !== "pending" || done },
];

function Row({ label, children }: { label: string; children: ReactNode }) {
  return (
    <div className="kv-row">
      <dt>{label}</dt>
      <dd>{children || <span className="muted">—</span>}</dd>
    </div>
  );
}

/** A field agent's video is kept in the same list as the photos; its address tells it apart (as in the field app). */
const isVideo = (src: string) => /\.(mp4|mov|3gp|webm|mkv)$/i.test(src.split(/[?#]/)[0]);

function Photos({ images }: { images?: string[] }) {
  if (!images?.length) return null;
  return (
    <div className="thumbs">
      {images
        .filter((src) => /^(https?:|data:image\/)/.test(src))
        .map((src, i) => isVideo(src) ? (
          <video key={i} src={src} controls playsInline preload="metadata" height={120} style={{ maxWidth: "100%", borderRadius: 8, background: "#000" }} aria-label={`Video ${i + 1}`} />
        ) : (
          <a key={i} href={src} target="_blank" rel="noopener noreferrer">
            <Photo src={src} alt={`Photo ${i + 1}`} size={120}>
              <ImageOff size={20} />
            </Photo>
          </a>
        ))}
    </div>
  );
}

/** The agent's check-in and check-out at the shop, and whether the customer confirmed the visit. */
function VisitPanel({ visit }: { visit: LeadVisit }) {
  const at = visit.checkInLocation;
  const metres = visit.distanceFromShopM;
  return (
    <section className="panel">
      <h3 className="panel-title">
        <MapPin size={16} /> Shop visit
      </h3>
      <dl className="kv">
        <Row label="Field agent">{visit.agentName}</Row>
        <Row label="Checked in">
          <a href={mapsUrl(at.lat, at.lng)} target="_blank" rel="noopener noreferrer" className="inline-gap">
            {fmtDateTime(visit.checkedInAt)} <ExternalLink size={13} />
          </a>
        </Row>
        <Row label="Checked out">
          {visit.checkedOutAt
            ? `${fmtDateTime(visit.checkedOutAt)} · ${fmtDuration((Date.parse(visit.checkedOutAt) - Date.parse(visit.checkedInAt)) / 60_000)}`
            : "Not yet"}
        </Row>
        <Row label="From the shop">{metres === null || metres === undefined ? "" : metres < 1000 ? `${metres} m` : fmtKm(metres / 1000)}</Row>
        <Row label="Customer's OTP">{visit.otpVerifiedAt ? `Verified on ${fmtDateTime(visit.otpVerifiedAt)}` : "Not verified"}</Row>
      </dl>
    </section>
  );
}

function ReviewPanel({ review }: { review: LeadReview }) {
  return (
    <section className="panel">
      <h3 className="panel-title">
        <Star size={16} /> Customer's review of the visit
      </h3>
      {review.rating ? (
        <dl className="kv">
          <Row label="Rating">
            <Stars value={review.rating} size={18} />
          </Row>
          <Row label="Review">{review.comment && <span className="pre">{review.comment}</span>}</Row>
          <Row label="Reviewed on">{fmtDateTime(review.reviewedAt)}</Row>
          <Row label="Given">{review.otpVerified ? "In the customer app, confirmed with an OTP" : `Through the link sent to ${review.phone}`}</Row>
          <Row label="Field agent">{review.requestedByName}</Row>
        </dl>
      ) : (
        <p className="muted">
          {review.requestedByName} asked for it on {fmtDateTime(review.requestedAt)}. The customer has not answered yet.
        </p>
      )}
    </section>
  );
}

export function LeadDrawer({
  mode,
  leadId,
  fieldAgents,
  regions,
  fixedArea,
  onClose,
  onChanged,
}: {
  mode: LeadMode;
  leadId: string;
  fieldAgents: Staff[];
  regions?: Region[];
  fixedArea?: { state: string; district: string };
  onClose: () => void;
  /** After a change; null when the lead was deleted. */
  onChanged: (lead: Lead | null) => void;
}) {
  const api = mode === "admin" ? adminApi : staffApi;
  const { toast, confirm } = useFeedback();
  const { data: lead, error, reload, setData, optimistic } = useAsync(() => api.lead(leadId), [leadId, mode]);
  const [agentId, setAgentId] = useState("");
  const [note, setNote] = useState("");
  const [busy, setBusy] = useState<string | null>(null);
  const [editing, setEditing] = useState(false);

  useEffect(() => {
    setAgentId(lead?.assignedAgentId ? String(lead.assignedAgentId) : "");
  }, [lead?.assignedAgentId]);

  const changed = (next: Lead | null) => {
    if (next) setData(next);
    onChanged(next);
  };

  /** Shows `change` at once; the server's answer follows, or the old lead comes back with the error. */
  const run = async (key: string, change: Partial<Lead>, action: () => Promise<Lead>, message: string) => {
    setBusy(key);
    try {
      onChanged(await optimistic((l) => ({ ...l, ...change }), action, (_, saved) => saved));
      toast(message);
      return true;
    } catch (err) {
      toast(errorText(err), "error");
      return false;
    } finally {
      setBusy(null);
    }
  };

  if (error || !lead)
    return (
      <Drawer title="Lead" onClose={onClose}>
        {error ? (
          <ErrorBox error={error} onRetry={() => reload()} />
        ) : (
          [3, 9].map((rows) => (
            <section key={rows} className="panel">
              <DetailsSkeleton rows={rows} />
            </section>
          ))
        )}
      </Drawer>
    );

  const pending = lead.status === "pending";
  const canEdit = mode === "admin" || pending;
  const canAssign = mode === "admin" || pending;
  const currentId = lead.assignedAgentId ? String(lead.assignedAgentId) : "";
  const current = currentId ? { id: currentId, name: lead.assignedAgentName || "Assigned agent" } : null;
  const point = lead.location?.coordinates;
  const mapLink = lead.location?.googleMapsUrl || (hasFix(point) ? mapsUrl(point.lat, point.lng) : "");
  const rooms = lead.roomInventory ?? {};
  const done = lead.completion;

  const assign = () => {
    const agent = fieldAgents.find((a) => a._id === agentId);
    const change = { assignedAgentId: agentId || null, assignedAgentName: agent?.name ?? (agentId ? lead.assignedAgentName : ""), assignedAgentCode: agent?.employeeCode ?? "", fieldVerified: false };
    return run("assign", change, () => api.assignLead(lead._id, agentId || null), agentId ? "Lead assigned" : "Assignment removed");
  };

  const decide = async ({ decision, next, done }: (typeof DECISIONS)[number]) => {
    if (await run(decision, { status: next, ...(next === "pending" ? { completion: null } : {}) }, () => adminApi.decideLead(lead._id, decision, note), done)) setNote("");
  };

  const remove = async () => {
    const ok = await confirm({
      title: "Delete this lead?",
      message: (
        <>
          <strong>{lead.name}</strong> will be deleted for everyone, including the field agent it is assigned to. This cannot
          be undone.
        </>
      ),
      confirmLabel: "Delete lead",
      danger: true,
    });
    if (!ok) return;
    setBusy("delete");
    try {
      await adminApi.deleteLead(lead._id);
      toast("Lead deleted");
      onChanged(null);
      onClose();
    } catch (err) {
      toast(errorText(err), "error");
      setBusy(null);
    }
  };

  return (
    <>
      <Drawer
        title={lead.name}
        subtitle={
          <span className="inline-gap">
            <LeadStatusBadge status={lead.status} />
            <span>{[lead.location?.city, place(lead.location)].filter(Boolean).join(" · ")}</span>
          </span>
        }
        onClose={onClose}
        footer={
          <>
            {mode === "admin" && (
              <Button variant="ghost" icon={<Trash2 size={16} />} onClick={remove} busy={busy === "delete"} className="danger-text">
                Delete
              </Button>
            )}
            <span className="spacer" />
            {canEdit && (
              <Button icon={<Pencil size={16} />} onClick={() => setEditing(true)}>
                Edit
              </Button>
            )}
          </>
        }
      >
        <section className="panel">
          <h3 className="panel-title">
            <UserCheck size={16} /> Field agent
          </h3>
          {current ? (
            <div className="assignee">
              <div>
                <strong>{lead.assignedAgentName}</strong>
                {lead.assignedAgentCode && <span className="muted"> · {lead.assignedAgentCode}</span>}
              </div>
              {lead.fieldVerified ? (
                <Badge tone="green">
                  <CheckCircle2 size={13} /> Visited{lead.fieldVerifiedAt ? ` ${fmtDateTime(lead.fieldVerifiedAt)}` : ""}
                </Badge>
              ) : (
                <Badge tone="amber">
                  <Clock size={13} /> Visit pending
                </Badge>
              )}
            </div>
          ) : (
            <p className="muted">Not assigned to a field agent yet.</p>
          )}
          {canAssign ? (
            <div className="assign-row">
              <select value={agentId} onChange={(e) => setAgentId(e.target.value)} aria-label="Field agent">
                <AgentOptions agents={fieldAgents} district={mode === "staff" ? fixedArea?.district : lead.location?.district} current={current} />
              </select>
              <Button variant="primary" onClick={assign} busy={busy === "assign"} disabled={busy !== null || agentId === currentId}>
                {agentId ? (currentId ? "Reassign" : "Assign") : "Unassign"}
              </Button>
            </div>
          ) : (
            <p className="muted small">This lead has been reviewed, so it can no longer be reassigned.</p>
          )}
        </section>

        {lead.visit?.checkedInAt && <VisitPanel visit={lead.visit} />}
        {lead.review && <ReviewPanel review={lead.review} />}

        {done && (
          <section className="panel">
            <h3 className="panel-title">
              <CheckCircle2 size={16} /> Completed by field agent
            </h3>
            <dl className="kv">
              <Row label="Completed by">{[done.byName, done.byCode].filter(Boolean).join(" · ")}</Row>
              <Row label="Completed on">{fmtDateTime(done.completedAt)}</Row>
              <Row label="Location">
                <a href={mapsUrl(done.location.lat, done.location.lng)} target="_blank" rel="noopener noreferrer" className="inline-gap">
                  {done.location.lat.toFixed(5)}, {done.location.lng.toFixed(5)} <ExternalLink size={13} />
                </a>
              </Row>
              {done.note && (
                <Row label="Note">
                  <span className="pre">{done.note}</span>
                </Row>
              )}
            </dl>
            <Photos images={done.images} />
          </section>
        )}

        {mode === "admin" && (
          <section className="panel">
            <h3 className="panel-title">Review</h3>
            {lead.reviewedAt && (
              <p className="small">
                Last decision by <strong>{lead.reviewedByAdminName || "admin"}</strong> on {fmtDateTime(lead.reviewedAt)}
                {lead.reviewNote && <> — “{lead.reviewNote}”</>}
              </p>
            )}
            <textarea rows={2} placeholder="Note for this decision (optional)" value={note} onChange={(e) => setNote(e.target.value)} maxLength={1000} />
            <div className="button-row">
              {DECISIONS.filter((d) => d.when(lead.status, Boolean(done))).map((d) => (
                <Button key={d.decision} size="sm" variant={d.variant} disabled={busy !== null} onClick={() => decide(d)}>
                  {d.label}
                </Button>
              ))}
            </div>
          </section>
        )}

        <section className="panel">
          <h3 className="panel-title">Details</h3>
          <dl className="kv">
            <Row label="Owner">{lead.contact?.ownerName}</Row>
            <Row label="Mobile">
              {lead.contact?.phone && (
                <a href={`tel:${lead.contact.phone}`} className="inline-gap">
                  <Phone size={14} /> {lead.contact.phone}
                </a>
              )}
            </Row>
            <Row label="Address">{lead.location?.address}</Row>
            <Row label="City / area">{lead.location?.city}</Row>
            <Row label="District">{place(lead.location)}</Row>
            <Row label="Map">
              {mapLink && (
                <a href={mapLink} target="_blank" rel="noopener noreferrer" className="inline-gap">
                  Open in Google Maps <ExternalLink size={13} />
                </a>
              )}
            </Row>
            {rooms.totalRooms != null && (
            <Row label="Rooms">
              {rooms.totalRooms !== null && rooms.totalRooms !== undefined
                ? `${rooms.totalRooms} total` +
                  (rooms.onlineRooms !== null && rooms.onlineRooms !== undefined ? ` · ${rooms.onlineRooms} online` : "") +
                  (rooms.offlineRooms !== null && rooms.offlineRooms !== undefined ? ` · ${rooms.offlineRooms} offline` : "")
                : ""}
            </Row>
            )}
            {rooms.roomPrice != null && <Row label="Room price">{rooms.roomPrice !== null && rooms.roomPrice !== undefined ? fmtMoney(rooms.roomPrice) : ""}</Row>}
            <Row label="Interest">{lead.interest && <InterestBadge interest={lead.interest} />}</Row>
            <Row label="Meeting">
              {lead.meeting?.requested ? [lead.meeting.time || "Time not set", lead.meeting.mode].filter(Boolean).join(" · ") : "Not requested"}
            </Row>
            <Row label="Notes">{lead.notes && <span className="pre">{lead.notes}</span>}</Row>
            <Row label="Agent notes">{lead.agentNotes && <span className="pre">{lead.agentNotes}</span>}</Row>
          </dl>
          <Photos images={lead.images} />
        </section>

        <section className="panel">
          <h3 className="panel-title">History</h3>
          <dl className="kv">
            <Row label="Added">
              {lead.capturedByName || "—"} · {fmtDateTime(lead.capturedAt ?? lead.createdAt)}
            </Row>
            {lead.lastUpdatedByName && (
              <Row label="Last change">
                {lead.lastUpdatedByName}
                {lead.lastUpdatedByRole ? ` (${lead.lastUpdatedByRole === "super_admin" ? "Super Admin" : roleLabel(lead.lastUpdatedByRole)})` : ""} ·{" "}
                {fmtDateTime(lead.updatedAt)}
              </Row>
            )}
            {lead.fieldVerified && <Row label="Field visit">{[lead.fieldVerifiedByName, fmtDateTime(lead.fieldVerifiedAt)].filter(Boolean).join(" · ")}</Row>}
          </dl>
        </section>
      </Drawer>

      {editing && (
        <LeadForm
          mode={mode}
          lead={lead}
          regions={regions}
          fieldAgents={fieldAgents}
          fixedArea={fixedArea}
          onClose={() => setEditing(false)}
          onSaved={(saved) => {
            setEditing(false);
            changed(saved);
          }}
        />
      )}
    </>
  );
}
