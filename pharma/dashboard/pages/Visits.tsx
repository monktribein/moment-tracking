import { useMemo, useRef, useState } from "react";
import { useSearchParams } from "react-router-dom";
import { Crosshair, MapPin, Plus, Trash2, Users } from "lucide-react";
import type { Row } from "../../../admin-dashboard/src/eco/api";
import { inDate, inDateTime, todayIn, words } from "../../../admin-dashboard/src/eco/format";
import { clientRef, currentFix, pharma, type PartyType } from "../pharmaApi";
import { DataTable, KV, useAction, usePaged } from "../../../admin-dashboard/src/eco/ui";
import { useViewer } from "../../../admin-dashboard/src/eco/viewer";
import { can, hasMod } from "../../../admin-dashboard/src/eco/access";
import { DetailsSkeleton } from "../../../admin-dashboard/src/components/Skeleton";
import { Badge, Button, Drawer, ErrorBox, Field, Modal, PageHeader, SearchBox } from "../../../admin-dashboard/src/components/ui";
import { useAsync, useDebounced } from "../../../admin-dashboard/src/hooks";

const PARTY_LABEL: Record<PartyType, string> = { doctor: "Doctor", chemist: "Chemist", stockist: "Stockist" };
const PARTY_TONE: Record<PartyType, "blue" | "green" | "violet"> = { doctor: "blue", chemist: "green", stockist: "violet" };

/** How far the GPS fix was from the saved clinic or shop location. */
export function DistanceBadge({ metres }: { metres: number | null | undefined }) {
  if (metres == null) return <span className="muted small">no saved location</span>;
  const tone = metres <= 200 ? "green" : metres <= 1000 ? "amber" : "red";
  return <Badge tone={tone} title="Distance between the GPS fix and the saved location">{metres < 1000 ? `${Math.round(metres)} m away` : `${(metres / 1000).toFixed(1)} km away`}</Badge>;
}

export default function PharmaVisits() {
  const viewer = useViewer();
  const record = can(viewer, "pharma_visits.record") && !!viewer.employeeId;
  const [params, setParams] = useSearchParams();
  const [from, setFrom] = useState(params.get("from") ?? todayIn().slice(0, 8) + "01");
  const [to, setTo] = useState(params.get("to") ?? todayIn());
  const [partyType, setPartyType] = useState("");
  const [employeeId, setEmployeeId] = useState(params.get("employeeId") ?? "");
  const [term, setTerm] = useState("");
  const [recording, setRecording] = useState(params.get("record") === "1" && record);
  const [open, setOpen] = useState<string | null>(null);
  const team = useAsync(() => pharma.team(), []);
  // A medical representative has no team; for the others the filter stands in its place from the start.
  const byPerson = team.data ? team.data.length > 1 : !team.error && viewer.role !== "mr";
  const list = usePaged((page) => pharma.visits({ page, limit: 25, from, to, partyType, employeeId, search: term, sort: "checkinAt", order: "desc" }), [from, to, partyType, employeeId, term]);

  return (
    <>
      <PageHeader
        title="Field visits"
        subtitle="Every call on a doctor, chemist or stockist, stamped with the GPS position where it was recorded."
        actions={record && <Button variant="primary" icon={<Plus size={16} />} onClick={() => setRecording(true)}>Record visit</Button>}
      />
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <SearchBox placeholder="Employee, doctor, store…" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
            <input type="date" value={from} max={to} onChange={(e) => (setFrom(e.target.value), list.setPage(1))} aria-label="From" />
            <input type="date" value={to} min={from} onChange={(e) => (setTo(e.target.value), list.setPage(1))} aria-label="To" />
            <select value={partyType} onChange={(e) => (setPartyType(e.target.value), list.setPage(1))} aria-label="Type">
              <option value="">Doctors, chemists and stockists</option>
              <option value="doctor">Doctors</option>
              <option value="chemist">Chemists</option>
              <option value="stockist">Stockists</option>
            </select>
            {byPerson && (
              <select value={employeeId} onChange={(e) => (setEmployeeId(e.target.value), list.setPage(1))} aria-label="Employee">
                <option value="">Whole team</option>
                {(team.data ?? []).map((e) => (
                  <option key={e.id} value={e.id}>{e.name}</option>
                ))}
              </select>
            )}
          </div>
        </div>
        <DataTable
          state={list}
          filtered={Boolean(term || partyType || employeeId)}
          empty="No visits in this period"
          emptyIcon={<MapPin size={28} />}
          emptyHint={record ? "Record each call while you are there." : "Visits that the field force records appear here."}
          emptyAction={record && <Button icon={<Plus size={16} />} onClick={() => setRecording(true)}>Record visit</Button>}
          onRow={(r) => setOpen(r.id)}
          columns={[
            { key: "when", label: "When", render: (r) => (<><div>{inDate(r.visitDate)}</div><div className="cell-sub">{inDateTime(r.checkinAt).split(",").pop()}</div></>) },
            { key: "employee", label: "Employee", render: (r) => (<><div className="cell-title">{r.employeeName}</div>{r.jointEmployeeName && <div className="cell-sub inline-gap"><Users size={12} /> with {r.jointEmployeeName}</div>}</>) },
            { key: "party", label: "Visited", render: (r) => (<><div className="inline-gap"><Badge tone={PARTY_TONE[r.partyType as PartyType]}>{PARTY_LABEL[r.partyType as PartyType]}</Badge> <span className="cell-title">{r.partyName}</span></div><div className="cell-sub">{[r.doctorSpecialization, r.partyCity].filter(Boolean).join(" · ")}</div></>) },
            { key: "products", label: "Products", render: (r) => (r.productsDetailed?.length ? `${r.productsDetailed.length} detailed` : "—") },
            { key: "gps", label: "GPS", render: (r) => <DistanceBadge metres={r.distanceM} /> },
          ]}
        />
      </div>
      {recording && <RecordVisit onClose={() => (setRecording(false), params.get("record") && setParams({}, { replace: true }))} onSaved={() => (setRecording(false), list.reload(true))} />}
      {open && <VisitDrawer id={open} onClose={() => setOpen(null)} />}
    </>
  );
}

function VisitDrawer({ id, onClose }: { id: string; onClose: () => void }) {
  const visit = useAsync(() => pharma.visit(id), [id]);
  const v = visit.data;
  return (
    <Drawer title={v ? v.partyName : "Visit"} subtitle={v ? `${PARTY_LABEL[v.partyType as PartyType]} · ${inDateTime(v.checkinAt)}` : undefined} onClose={onClose}>
      {visit.error ? (
        <ErrorBox error={visit.error} />
      ) : !v ? (
        <DetailsSkeleton rows={7} />
      ) : (
        <div className="stack">
          <KV
            items={[
              ["Employee", v.employeeName],
              ["Joint working", v.jointEmployeeName ?? "—"],
              ["GPS", <span key="gps" className="inline-gap"><a href={`https://www.google.com/maps?q=${v.lat},${v.lng}`} target="_blank" rel="noreferrer">{Number(v.lat).toFixed(5)}, {Number(v.lng).toFixed(5)}</a>{v.accuracy ? <span className="muted small">±{Math.round(v.accuracy)} m</span> : null}</span>],
              ["Distance", <DistanceBadge key="d" metres={v.distanceM} />],
              ["Products detailed", v.products.length ? v.products.map((p: Row) => p.name).join(", ") : "—"],
              ["Samples given", v.samples.length ? v.samples.map((s: Row) => `${s.productName} × ${s.quantity}`).join(", ") : "—"],
              ["Next follow-up", v.nextFollowupDate ? inDate(v.nextFollowupDate) : "—"],
            ]}
          />
          {v.feedback && (
            <div>
              <div className="muted small">Feedback</div>
              <p style={{ whiteSpace: "pre-wrap" }}>{v.feedback}</p>
            </div>
          )}
        </div>
      )}
    </Drawer>
  );
}

/** Records a visit on the spot: picks the party, reads the browser's GPS, products detailed and samples. */
export function RecordVisit({ onClose, onSaved, preset }: { onClose: () => void; onSaved: () => void; preset?: { partyType: PartyType; partyId: string } }) {
  const viewer = useViewer();
  // Only the kinds of party whose module the company has: Doctor CRM, or Chemists & stockists.
  const doctorsOn = hasMod(viewer, "pharma_doctors");
  const tradeOn = hasMod(viewer, "pharma_trade");
  const productsOn = hasMod(viewer, "pharma_products");
  const [partyType, setPartyType] = useState<PartyType>(preset?.partyType ?? (doctorsOn ? "doctor" : "chemist"));
  const [partyId, setPartyId] = useState(preset?.partyId ?? "");
  const [query, setQuery] = useState("");
  const term = useDebounced(query.trim());
  const [productIds, setProductIds] = useState<string[]>([]);
  const [samples, setSamples] = useState<{ productId: string; quantity: string }[]>([]);
  const [jointEmployeeId, setJoint] = useState("");
  const [feedback, setFeedback] = useState("");
  const [followup, setFollowup] = useState("");
  const [fix, setFix] = useState<Awaited<ReturnType<typeof currentFix>> | null>(null);
  const [fixError, setFixError] = useState("");
  const [locating, setLocating] = useState(false);
  const ref = useRef(clientRef());
  const { busy, run } = useAction();

  const kind = partyType === "doctor" ? "doctors" : partyType === "chemist" ? "chemists" : "stockists";
  const parties = useAsync(() => pharma.masters(kind, { limit: 50, active: true, search: term, sort: partyType === "doctor" ? "name" : "firmName", order: "asc" }).then((r) => r.items), [kind, term]);
  const products = useAsync(() => (productsOn ? pharma.masters("products", { limit: 100, active: true, sort: "name", order: "asc" }).then((r) => r.items) : Promise.resolve([] as Row[])), []);
  const team = useAsync(() => pharma.jointPartners(), []);
  const productName = useMemo(() => new Map((products.data ?? []).map((p) => [p.id, `${p.name}${p.strength ? ` ${p.strength}` : ""}`])), [products.data]);

  const locate = async () => {
    setLocating(true);
    setFixError("");
    try {
      setFix(await currentFix());
    } catch (e) {
      setFixError((e as Error).message);
    } finally {
      setLocating(false);
    }
  };

  const save = async () => {
    if (!partyId) return setFixError(`Choose the ${partyType} you visited.`);
    let position = fix;
    if (!position) {
      setLocating(true);
      try {
        position = await currentFix();
        setFix(position);
      } catch (e) {
        setLocating(false);
        return setFixError((e as Error).message);
      }
      setLocating(false);
    }
    const body = {
      partyType,
      partyId,
      ...position,
      productIds,
      samples: samples.filter((s) => s.productId && Number(s.quantity) > 0).map((s) => ({ productId: s.productId, quantity: Number(s.quantity) })),
      jointEmployeeId: jointEmployeeId || undefined,
      feedback: feedback.trim() || undefined,
      nextFollowupDate: followup || undefined,
      clientRef: ref.current,
    };
    await run(async () => {
      await pharma.recordVisit(body);
      onSaved();
    }, "Visit recorded");
  };

  return (
    <Modal
      wide
      title="Record a visit"
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" busy={busy || locating} onClick={save} icon={<MapPin size={15} />}>Save visit here</Button>
        </>
      }
    >
      <div className="form">
        {!preset && (
          <div className="grid-2">
            <Field label="Visiting a" required>
              {(id) => (
                <select id={id} value={partyType} onChange={(e) => (setPartyType(e.target.value as PartyType), setPartyId(""), setQuery(""))}>
                  {doctorsOn && <option value="doctor">Doctor</option>}
                  {tradeOn && <option value="chemist">Chemist</option>}
                  {tradeOn && <option value="stockist">Stockist</option>}
                </select>
              )}
            </Field>
            <Field label="Search">{(id) => <input id={id} placeholder="Type a name…" value={query} onChange={(e) => setQuery(e.target.value)} />}</Field>
            <Field label={PARTY_LABEL[partyType]} required className="span-2">
              {(id) => (
                <select id={id} value={partyId} onChange={(e) => setPartyId(e.target.value)}>
                  <option value="">{parties.loading ? "Loading…" : `Choose a ${partyType}`}</option>
                  {(parties.data ?? []).map((p) => (
                    <option key={p.id} value={p.id}>
                      {p.name ?? p.firmName}
                      {p.clinicName ? ` · ${p.clinicName}` : ""}
                      {p.city ? ` · ${p.city}` : ""}
                    </option>
                  ))}
                </select>
              )}
            </Field>
          </div>
        )}

        <div className="card" style={{ padding: 12 }}>
          <div className="between">
            <div className="inline-gap">
              <Crosshair size={16} />
              {fix ? (
                <span>
                  Location captured: {fix.lat.toFixed(5)}, {fix.lng.toFixed(5)} <span className="muted small">±{fix.accuracy} m</span>
                </span>
              ) : (
                <span className="muted">Your GPS location is captured when you save. Record the visit while you are at the clinic or shop.</span>
              )}
            </div>
            <Button size="sm" busy={locating} onClick={locate}>{fix ? "Refresh" : "Check location"}</Button>
          </div>
          {fixError && <p className="field-error" style={{ marginTop: 8 }}>{fixError}</p>}
        </div>

        {productsOn && (
        <Field label="Products detailed" hint="The products you discussed on this call.">
          {() => (
            <div className="chip-list">
              {(products.data ?? []).map((p) => {
                const on = productIds.includes(p.id);
                return (
                  <button key={p.id} type="button" className={`chip${on ? " chip-on" : ""}`} onClick={() => setProductIds((cur) => (on ? cur.filter((x) => x !== p.id) : [...cur, p.id]))}>
                    {productName.get(p.id)}
                  </button>
                );
              })}
              {products.data && !products.data.length && <span className="muted small">No products in the master yet.</span>}
            </div>
          )}
        </Field>

        )}

        {partyType === "doctor" && productsOn && (
          <Field label="Samples given" hint="Product and quantity, as handed over.">
            {() => (
              <div className="stack">
                {samples.map((s, i) => (
                  <div key={i} className="inline-gap">
                    <select value={s.productId} onChange={(e) => setSamples((cur) => cur.map((x, j) => (j === i ? { ...x, productId: e.target.value } : x)))} aria-label="Sample product">
                      <option value="">Product</option>
                      {(products.data ?? []).map((p) => (
                        <option key={p.id} value={p.id}>{productName.get(p.id)}</option>
                      ))}
                    </select>
                    <input type="number" min={1} max={10000} style={{ width: 90 }} value={s.quantity} onChange={(e) => setSamples((cur) => cur.map((x, j) => (j === i ? { ...x, quantity: e.target.value } : x)))} aria-label="Quantity" />
                    <Button size="sm" icon={<Trash2 size={14} />} onClick={() => setSamples((cur) => cur.filter((_, j) => j !== i))} aria-label="Remove" />
                  </div>
                ))}
                <Button size="sm" icon={<Plus size={14} />} onClick={() => setSamples((cur) => [...cur, { productId: "", quantity: "1" }])}>Add sample</Button>
              </div>
            )}
          </Field>
        )}

        <div className="grid-2">
          <Field label="Joint working with" hint="A manager who was on this call.">
            {(id) => (
              <select id={id} value={jointEmployeeId} onChange={(e) => setJoint(e.target.value)}>
                <option value="">Nobody</option>
                {(team.data ?? [])
                  .filter((m) => m.id !== viewer.employeeId)
                  .map((m) => (
                    <option key={m.id} value={m.id}>{m.name}{m.role ? ` (${words(m.role).toUpperCase()})` : ""}</option>
                  ))}
              </select>
            )}
          </Field>
          <Field label="Next follow-up">{(id) => <input id={id} type="date" min={todayIn()} value={followup} onChange={(e) => setFollowup(e.target.value)} />}</Field>
        </div>
        <Field label="Feedback" hint="What was discussed. No patient details.">
          {(id) => <textarea id={id} rows={3} maxLength={2000} value={feedback} onChange={(e) => setFeedback(e.target.value)} />}
        </Field>
      </div>
    </Modal>
  );
}
