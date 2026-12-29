import { useRef, useState, type FormEvent } from "react";
import { useNavigate, useParams } from "react-router-dom";
import { ArrowLeft, Plus, Wrench } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { ClosurePanel } from "../../eco/ComplaintClosure";
import { COMPLAINT_CATEGORIES, categoriesFor } from "../../eco/complaints";
import { inDate, inDateTime, todayIn, uuid, words } from "../../eco/format";
import { Stars } from "../../eco/Stars";
import { KV, PagedList, StatusBadge, Timeline, useAction, usePaged } from "../../eco/ui";
import { PincodeField } from "../../components/PincodeField";
import { ListSkeleton, RecordSkeleton } from "../../components/Skeleton";
import { Button, ErrorBox, Field, PageHeader, SearchBox, Tabs } from "../../components/ui";
import { useAsync } from "../../hooks";
import { fillAddress, fullAddress, withPin } from "../../pincode";

const issue = (c: string) => COMPLAINT_CATEGORIES[c] ?? words(c);

/** Complaints the distributor or dealer raised, and those of customers who bought from them. */
export function PortalComplaints() {
  const navigate = useNavigate();
  const [status, setStatus] = useState("");
  const [term, setTerm] = useState("");
  const list = usePaged((page) => eco.complaints({ page, limit: 15, status, search: term }), [status, term]);
  return (
    <>
      <PageHeader
        title="Complaints"
        subtitle="Product complaints of your customers."
        actions={<Button variant="primary" icon={<Plus size={16} />} onClick={() => navigate("/portal/complaints/new")}>New complaint</Button>}
      />
      <Tabs
        value={status}
        onChange={(s) => (setStatus(s), list.setPage(1))}
        items={[{ value: "", label: "All" }, { value: "open", label: "Open" }, { value: "in_progress", label: "In progress" }, { value: "resolved", label: "To close" }, { value: "closed", label: "Closed" }, { value: "cancelled", label: "Cancelled" }]}
      />
      <div style={{ margin: "10px 0" }}>
        <SearchBox placeholder="Complaint no., customer, model or serial" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
      </div>
      <PagedList
        state={list}
        skeleton={<ListSkeleton card rows={6} picture={false} />}
        filtered={Boolean(term || status)}
        empty="No complaints yet"
        emptyIcon={<Wrench size={28} />}
        emptyHint="When a customer's inverter or battery has a problem, raise it here and we send an engineer."
        emptyAction={<Button variant="primary" icon={<Plus size={16} />} onClick={() => navigate("/portal/complaints/new")}>New complaint</Button>}
      >
        {(rows) => (
          <div className="portal-card-list">
            {rows.map((r) => (
              <button key={r.id} type="button" className="portal-request" onClick={() => navigate(`/portal/complaints/${r.id}`)}>
                <div>
                  <div className="cell-title mono">{r.complaintNo}</div>
                  <div>{r.customerName} · {issue(r.category)}</div>
                  <div className="cell-sub">{r.model} · {inDateTime(r.createdAt)}</div>
                </div>
                <div style={{ textAlign: "right" }}>
                  <StatusBadge status={r.status} />
                  {r.feedbackRating && <div><Stars value={Number(r.feedbackRating)} size={13} /></div>}
                </div>
              </button>
            ))}
          </div>
        )}
      </PagedList>
    </>
  );
}

const EMPTY = { customerName: "", customerMobile: "", productCategory: "inverter", model: "", serialNo: "", purchaseDate: "", category: "", description: "", serviceAddress: "", city: "", state: "", pin: "" };

export function NewPortalComplaint() {
  const navigate = useNavigate();
  const [f, setF] = useState(EMPTY);
  const [photos, setPhotos] = useState<File[]>([]);
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  // Kept across retries, so pressing Submit again after a lost connection does not raise it twice.
  const key = useRef(uuid());
  const uploaded = useRef(new Map<File, string>());
  const set = (k: keyof typeof EMPTY, v: string) => setF((x) => ({ ...x, [k]: v }));

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!/^[6-9]\d{9}$/.test(f.customerMobile.replace(/\D/g, "").slice(-10))) return setError("Enter the customer's 10-digit WhatsApp number.");
    if (f.pin && f.pin.length !== 6) return setError("PIN must be 6 digits.");
    if (photos.length > 5) return setError("At most 5 photos.");
    setError("");
    await run(async () => {
      for (const p of photos) if (!uploaded.current.has(p)) uploaded.current.set(p, (await eco.uploadPhoto(p)).key);
      const body: Row = Object.fromEntries(Object.entries({ ...f, serviceAddress: withPin(f.serviceAddress, f.pin) }).map(([k, v]) => [k, v.trim()]).filter(([, v]) => v));
      if (photos.length) body.photos = photos.map((p) => uploaded.current.get(p));
      const c = await eco.createCustomerComplaint(body, key.current);
      navigate(`/portal/complaints/${c.id}`, { replace: true });
    }, "Complaint registered");
  };

  const input = (k: keyof typeof EMPTY, label: string, extra: React.InputHTMLAttributes<HTMLInputElement> = {}, hint?: string) => (
    <Field label={label} required={extra.required} hint={hint}>{(id) => <input id={id} value={f[k]} onChange={(e) => set(k, e.target.value)} {...extra} />}</Field>
  );

  return (
    <>
      <PageHeader title="New complaint" subtitle="For a customer's product, or for your own stock with your own details." />
      <form className="form card" onSubmit={submit}>
        <div className="section-title">Customer</div>
        <div className="grid-2">
          {input("customerName", "Customer name", { required: true, maxLength: 120 })}
          {input("customerMobile", "Customer's WhatsApp number", { required: true, inputMode: "numeric", maxLength: 20 }, "The rating request and the closing OTP go to this number.")}
          <PincodeField
            value={f.pin}
            onChange={(v) => set("pin", v)}
            onPlace={(p, before) => setF((x) => ({ ...x, city: p.district, state: p.state, serviceAddress: fillAddress(x.serviceAddress, before ? fullAddress(before) : "", fullAddress(p)) }))}
          />
        </div>
        <Field label="Service address" required>{(id) => <textarea id={id} rows={2} maxLength={300} required value={f.serviceAddress} onChange={(e) => set("serviceAddress", e.target.value)} />}</Field>

        <div className="section-title">Product and problem</div>
        <div className="grid-2">
          <Field label="Product" required>
            {(id) => (
              <select id={id} value={f.productCategory} onChange={(e) => setF((x) => ({ ...x, productCategory: e.target.value, category: "" }))}>
                <option value="inverter">Inverter</option>
                <option value="battery">Battery</option>
              </select>
            )}
          </Field>
          {input("model", "Model", { required: true, maxLength: 80 })}
          {input("serialNo", "Serial number", { required: true, maxLength: 80 })}
          {input("purchaseDate", "Purchase date", { type: "date", max: todayIn() })}
          <Field label="Issue" required>
            {(id) => (
              <select id={id} required value={f.category} onChange={(e) => set("category", e.target.value)}>
                <option value="">Choose…</option>
                {categoriesFor(f.productCategory).map(([k, label]) => <option key={k} value={k}>{label}</option>)}
              </select>
            )}
          </Field>
          <Field label="Photos (up to 5)">{(id) => <input id={id} type="file" accept="image/jpeg,image/png" multiple onChange={(e) => setPhotos([...(e.target.files ?? [])])} />}</Field>
        </div>
        <Field label="What is wrong?" required>{(id) => <textarea id={id} rows={3} maxLength={2000} required value={f.description} onChange={(e) => set("description", e.target.value)} />}</Field>
        {error && <ErrorBox error={error} />}
        <div className="button-row">
          <Button onClick={() => navigate("/portal/complaints")}>Cancel</Button>
          <Button variant="primary" type="submit" busy={busy}>Submit complaint</Button>
        </div>
      </form>
    </>
  );
}

export function PortalComplaint() {
  const { id = "" } = useParams();
  const navigate = useNavigate();
  const c = useAsync(() => eco.complaint(id), [id]);
  const x = c.data;
  return (
    <>
      <Button size="sm" icon={<ArrowLeft size={15} />} onClick={() => navigate("/portal/complaints")}>Complaints</Button>
      <div style={{ height: 10 }} />
      {c.error ? <ErrorBox error={c.error} onRetry={() => c.reload()} /> : !x ? <RecordSkeleton heading single /> : (
        <>
          <PageHeader title={x.complaintNo} subtitle={<>{issue(x.category)} · raised {inDateTime(x.createdAt)} · <StatusBadge status={x.status} /></>} />
          <ClosurePanel complaint={x} onChange={(n) => c.setData(n)} />
          <div className="card">
            <KV
              items={[
                ["Customer", x.customerName],
                ["Mobile", <a href={`tel:${x.customerMobile}`}>{x.customerMobile}</a>],
                ["Service address", x.serviceAddress],
                ["Product", `${words(x.productCategory)} · ${x.model}`],
                ["Serial number", <span className="mono">{x.serialNo}</span>],
                ["Engineer", x.engineerName ? `${x.engineerName} (${x.engineerMobile})` : "Not assigned yet"],
                ...(x.status === "closed" && x.feedbackRating ? ([["Customer's rating", <Stars value={Number(x.feedbackRating)} />]] as [string, React.ReactNode][]) : []),
                ["Problem", x.description],
              ]}
            />
          </div>
          <div className="card">
            <div className="card-head"><h2>Timeline</h2></div>
            <Timeline
              format={inDateTime}
              items={(x.timeline ?? []).map((t: Row) => ({
                at: t.at,
                status: t.to ?? (t.type === "service_report" ? "resolved" : t.type === "assigned" ? "assigned" : "in_progress"),
                title: t.type === "status" ? words(t.to) : t.type === "assigned" ? `Assigned to ${t.engineer}` : t.type === "engineer_check_in" ? `${t.engineer} reached the site` : `Service report by ${t.engineer}`,
                sub: t.reason ?? t.diagnosis ?? (t.scheduledDate ? `visit ${inDate(t.scheduledDate)}` : undefined),
              }))}
            />
          </div>
        </>
      )}
    </>
  );
}
