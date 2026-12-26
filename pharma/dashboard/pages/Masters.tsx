import { useState, type FormEvent, type ReactNode } from "react";
import { useSearchParams } from "react-router-dom";
import { MapPin, Pencil, Plus } from "lucide-react";
import type { Row } from "../../../admin-dashboard/src/eco/api";
import { inr, words } from "../../../admin-dashboard/src/eco/format";
import { DOSAGE_FORMS, pharma, STOCKIST_KINDS, type MasterKind } from "../pharmaApi";
import { DataTable, StatusBadge, useAction, usePaged, type Col } from "../../../admin-dashboard/src/eco/ui";
import { useViewer } from "../../../admin-dashboard/src/eco/viewer";
import { can, ROLE_NAMES } from "../../../admin-dashboard/src/eco/access";
import { Button, Field, Modal, PageHeader, SearchBox } from "../../../admin-dashboard/src/components/ui";
import { PincodeField } from "../../../admin-dashboard/src/components/PincodeField";
import { useAsync } from "../../../admin-dashboard/src/hooks";
import { fillAddress } from "../../../admin-dashboard/src/pincode";

/** One form field of a master record. */
interface FieldDef {
  key: string;
  label: string;
  type?: "text" | "number" | "textarea" | "select" | "employee" | "stockist" | "email" | "tel";
  options?: readonly { value: string; label: string }[];
  required?: boolean;
  max?: number;
  hint?: string;
  wide?: boolean;
}

interface MasterConfig {
  kind: MasterKind;
  title: string;
  singular: string;
  subtitle: string;
  view: string[];
  manage: string;
  searchHint: string;
  nameKey: string;
  columns: Col[];
  fields: FieldDef[];
  /** Show the "assigned to" filter (doctors, chemists, stockists). */
  assigned: boolean;
}

const ADDRESS: FieldDef[] = [
  { key: "pin", label: "PIN code", max: 6 },
  { key: "address", label: "Address", type: "textarea", max: 500, wide: true },
  { key: "city", label: "City", max: 80 },
  { key: "state", label: "State", max: 80 },
  { key: "assignedEmployeeId", label: "Assigned to", type: "employee", hint: "The field employee who calls here. Leave empty to keep it with yourself." },
];
const NOTES: FieldDef = { key: "notes", label: "Notes", type: "textarea", max: 1000, wide: true };

const place = (r: Row) => [r.city, r.state].filter(Boolean).join(", ") || "—";
const located = (r: Row) => (r.lat != null ? <span title="Location saved (from the first GPS visit or entered)"><MapPin size={13} className="muted" /></span> : null);
const assignedCol: Col = { key: "assigned", label: "Assigned to", render: (r) => r.assignedEmployeeName ?? <span className="muted">—</span> };
const statusCol: Col = { key: "isActive", label: "Status", render: (r) => <StatusBadge status={r.isActive ? "active" : "inactive"} /> };

export const DOCTORS: MasterConfig = {
  kind: "doctors",
  title: "Doctors",
  singular: "doctor",
  subtitle: "Doctors your field force calls on, as professional contacts. No patient information is kept.",
  view: ["doctors.view"],
  manage: "doctors.manage",
  searchHint: "Name, clinic, specialization, mobile…",
  nameKey: "name",
  assigned: true,
  columns: [
    { key: "name", label: "Doctor", render: (r) => (<><div className="cell-title inline-gap">{r.name} {located(r)}</div><div className="cell-sub">{[r.qualification, r.specialization].filter(Boolean).join(" · ") || "—"}</div></>) },
    { key: "clinic", label: "Clinic / hospital", render: (r) => (<><div>{r.clinicName ?? "—"}</div><div className="cell-sub">{place(r)}</div></>) },
    { key: "category", label: "Class", render: (r) => r.category ?? "—" },
    { key: "visitsPerMonth", label: "Visits / month" },
    assignedCol,
    statusCol,
  ],
  fields: [
    { key: "name", label: "Doctor's name", required: true, max: 120 },
    { key: "qualification", label: "Qualification", max: 120, hint: "e.g. MBBS, MD" },
    { key: "specialization", label: "Specialization", max: 120 },
    { key: "clinicName", label: "Clinic or hospital", max: 160 },
    { key: "registrationNo", label: "Registration number", max: 60 },
    { key: "mobile", label: "Mobile", type: "tel", max: 20 },
    { key: "email", label: "Email", type: "email", max: 160 },
    { key: "category", label: "Class", max: 30, hint: "Your company's grading, e.g. A, B or C." },
    { key: "visitsPerMonth", label: "Planned visits per month", type: "number" },
    { key: "preferredTime", label: "Best time to meet", max: 80, hint: "e.g. 6–8 pm" },
    ...ADDRESS,
    NOTES,
  ],
};

export const CHEMISTS: MasterConfig = {
  kind: "chemists",
  title: "Chemists",
  singular: "chemist",
  subtitle: "Medical stores your field force calls on, with the stockist that supplies them.",
  view: ["chemists.view"],
  manage: "chemists.manage",
  searchHint: "Store, contact person, mobile, city…",
  nameKey: "firmName",
  assigned: true,
  columns: [
    { key: "firmName", label: "Medical store", render: (r) => (<><div className="cell-title inline-gap">{r.firmName} {located(r)}</div><div className="cell-sub">{r.contactPerson ?? "—"}{r.mobile ? ` · ${r.mobile}` : ""}</div></>) },
    { key: "place", label: "City", render: place },
    { key: "stockist", label: "Supplied by", render: (r) => r.stockistName ?? <span className="muted">—</span> },
    { key: "drugLicenceNo", label: "Drug licence", render: (r) => (r.drugLicenceNo ? <span className="mono">{r.drugLicenceNo}</span> : "—") },
    assignedCol,
    statusCol,
  ],
  fields: [
    { key: "firmName", label: "Store name", required: true, max: 160 },
    { key: "contactPerson", label: "Proprietor / contact", max: 120 },
    { key: "mobile", label: "Mobile", type: "tel", max: 20 },
    { key: "email", label: "Email", type: "email", max: 160 },
    { key: "drugLicenceNo", label: "Drug licence number", max: 60 },
    { key: "gstin", label: "GSTIN", max: 15 },
    { key: "category", label: "Class", max: 30 },
    { key: "stockistId", label: "Supplied by (stockist)", type: "stockist" },
    ...ADDRESS,
    NOTES,
  ],
};

export const STOCKISTS: MasterConfig = {
  kind: "stockists",
  title: "Stockists",
  singular: "stockist",
  subtitle: "Stockists, super stockists, distributors and C&F agents you sell through.",
  view: ["stockists.view"],
  manage: "stockists.manage",
  searchHint: "Firm, contact, mobile, territory…",
  nameKey: "firmName",
  assigned: true,
  columns: [
    { key: "firmName", label: "Firm", render: (r) => (<><div className="cell-title inline-gap">{r.firmName} {located(r)}</div><div className="cell-sub">{STOCKIST_KINDS.find((k) => k.value === r.kind)?.label ?? words(r.kind)}</div></>) },
    { key: "contact", label: "Contact", render: (r) => (<><div>{r.contactPerson ?? "—"}</div><div className="cell-sub">{r.mobile ?? ""}</div></>) },
    { key: "territory", label: "Territory", render: (r) => r.territory ?? place(r) },
    { key: "gstin", label: "GSTIN", render: (r) => (r.gstin ? <span className="mono">{r.gstin}</span> : "—") },
    assignedCol,
    statusCol,
  ],
  fields: [
    { key: "firmName", label: "Firm name", required: true, max: 160 },
    { key: "kind", label: "Type", type: "select", options: STOCKIST_KINDS },
    { key: "contactPerson", label: "Contact person", max: 120 },
    { key: "mobile", label: "Mobile", type: "tel", max: 20 },
    { key: "email", label: "Email", type: "email", max: 160 },
    { key: "gstin", label: "GSTIN", max: 15 },
    { key: "drugLicenceNo", label: "Drug licence number", max: 60 },
    { key: "territory", label: "Territory", max: 120 },
    ...ADDRESS,
    NOTES,
  ],
};

export const PRODUCTS: MasterConfig = {
  kind: "products",
  title: "Products",
  singular: "product",
  subtitle: "The pharmaceutical product master your field force details and samples.",
  view: ["products.view", "pharma_products.manage"],
  manage: "pharma_products.manage",
  searchHint: "Brand, code, composition, category…",
  nameKey: "name",
  assigned: false,
  columns: [
    { key: "name", label: "Product", render: (r) => (<><div className="cell-title">{r.name}{r.strength ? ` ${r.strength}` : ""}</div><div className="cell-sub mono">{r.productCode}</div></>) },
    { key: "composition", label: "Composition", render: (r) => r.composition ?? "—" },
    { key: "dosageForm", label: "Form", render: (r) => words(r.dosageForm) },
    { key: "packSize", label: "Pack", render: (r) => r.packSize ?? "—" },
    { key: "price", label: "MRP / PTR", render: (r) => (<>{r.mrp != null ? inr(r.mrp) : "—"}<div className="cell-sub">{r.ptr != null ? `PTR ${inr(r.ptr)}` : ""}</div></>) },
    statusCol,
  ],
  fields: [
    { key: "productCode", label: "Product code", required: true, max: 40, hint: "Unique in your company (SKU)." },
    { key: "name", label: "Brand name", required: true, max: 160 },
    { key: "composition", label: "Composition", max: 500, wide: true, hint: "e.g. Paracetamol 500 mg" },
    { key: "strength", label: "Strength", max: 80 },
    { key: "dosageForm", label: "Dosage form", type: "select", options: DOSAGE_FORMS.map((d) => ({ value: d, label: words(d) })) },
    { key: "therapeuticCategory", label: "Therapeutic category", max: 120 },
    { key: "packSize", label: "Pack size", max: 80, hint: "e.g. 10 x 10 tablets" },
    { key: "mrp", label: "MRP (₹)", type: "number" },
    { key: "ptr", label: "PTR (₹)", type: "number", hint: "Price to retailer." },
    { key: "description", label: "Approved description", type: "textarea", max: 2000, wide: true },
  ],
};

/** The list page of one master. */
export function MasterPage({ config }: { config: MasterConfig }) {
  const viewer = useViewer();
  const manage = can(viewer, config.manage);
  const [params, setParams] = useSearchParams();
  const [term, setTerm] = useState("");
  const [active, setActive] = useState("true");
  const [assigned, setAssigned] = useState("");
  const [editing, setEditing] = useState<Row | "new" | null>(params.get("new") && manage ? "new" : null);
  const team = useAsync(() => (config.assigned ? pharma.team() : Promise.resolve([] as Row[])), [config.kind]);
  // A medical representative has no team; for the others the filter stands in its place from the start.
  const byPerson = config.assigned && (team.data ? team.data.length > 1 : !team.error && viewer.role !== "mr");
  const list = usePaged(
    (page) => pharma.masters(config.kind, { page, limit: 20, search: term, active, assignedEmployeeId: assigned, sort: config.nameKey, order: "asc" }),
    [config.kind, term, active, assigned],
  );

  return (
    <>
      <PageHeader
        title={config.title}
        subtitle={config.subtitle}
        actions={manage && <Button variant="primary" icon={<Plus size={16} />} onClick={() => setEditing("new")}>Add {config.singular}</Button>}
      />
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <SearchBox placeholder={config.searchHint} value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
            {byPerson && (
              <select value={assigned} onChange={(e) => (setAssigned(e.target.value), list.setPage(1))} aria-label="Assigned to">
                <option value="">Everyone in my view</option>
                {(team.data ?? []).map((e) => (
                  <option key={e.id} value={e.id}>{e.name}</option>
                ))}
              </select>
            )}
            <select value={active} onChange={(e) => (setActive(e.target.value), list.setPage(1))} aria-label="Status">
              <option value="true">Active</option>
              <option value="false">Inactive</option>
              <option value="">Active and inactive</option>
            </select>
          </div>
        </div>
        <DataTable
          state={list}
          filtered={Boolean(term || assigned || active === "false")}
          empty={`No ${config.title.toLowerCase()} yet`}
          emptyAction={manage && <Button variant="primary" icon={<Plus size={16} />} onClick={() => setEditing("new")}>Add your first {config.singular}</Button>}
          onRow={manage ? (r) => setEditing(r) : undefined}
          columns={[
            ...config.columns,
            ...(manage ? [{ key: "edit", label: "", render: (r: Row) => <Button size="sm" icon={<Pencil size={14} />} onClick={(e) => (e.stopPropagation(), setEditing(r))} aria-label="Edit" /> }] : []),
          ]}
        />
      </div>
      {editing && (
        <MasterForm
          config={config}
          record={editing === "new" ? null : editing}
          team={team.data ?? []}
          onClose={() => (setEditing(null), params.get("new") && setParams({}, { replace: true }))}
          onSaved={() => (setEditing(null), list.reload(true))}
        />
      )}
    </>
  );
}

function MasterForm({ config, record, team, onClose, onSaved }: { config: MasterConfig; record: Row | null; team: Row[]; onClose: () => void; onSaved: () => void }) {
  const initial: Record<string, string> = {};
  for (const f of config.fields) initial[f.key] = record?.[f.key] != null ? String(record[f.key]) : f.type === "select" ? (f.options?.[0]?.value ?? "") : f.key === "visitsPerMonth" ? "1" : "";
  const [values, setValues] = useState(initial);
  const [isActive, setIsActive] = useState<boolean>(record?.isActive ?? true);
  const stockists = useAsync(() => (config.fields.some((f) => f.type === "stockist") ? pharma.masters("stockists", { limit: 100, active: true, sort: "firmName", order: "asc" }).then((r) => r.items) : Promise.resolve([] as Row[])), [config.kind]);
  const { busy, run } = useAction();
  const set = (k: string, v: string) => setValues((x) => ({ ...x, [k]: v }));

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const body: Row = {};
    for (const f of config.fields) {
      const raw = values[f.key].trim();
      if (f.type === "number") body[f.key] = raw === "" ? (record ? null : undefined) : Number(raw);
      else if (raw === "" && !record) continue; // a new record leaves empty fields out
      else body[f.key] = raw; // "" clears a field on an existing record
    }
    if (record) body.isActive = isActive;
    for (const k of Object.keys(body)) if (body[k] === undefined) delete body[k];
    await run(async () => {
      await (record ? pharma.updateMaster(config.kind, record.id, body) : pharma.createMaster(config.kind, body));
      onSaved();
    }, record ? `${words(config.singular)} saved` : `${words(config.singular)} added`);
  };

  const control = (f: FieldDef, id: string): ReactNode => {
    const common = { id, value: values[f.key], onChange: (e: { target: { value: string } }) => set(f.key, e.target.value) };
    switch (f.type) {
      case "textarea":
        return <textarea {...common} rows={2} maxLength={f.max} />;
      case "number":
        return <input {...common} type="number" min={0} step="any" />;
      case "select":
        return (
          <select {...common}>
            {f.options!.map((o) => (
              <option key={o.value} value={o.value}>{o.label}</option>
            ))}
          </select>
        );
      case "employee":
        return (
          <select {...common}>
            <option value="">{record ? "Nobody" : "Myself"}</option>
            {team.map((m) => (
              <option key={m.id} value={m.id}>{m.name}{m.role ? ` (${ROLE_NAMES[m.role as keyof typeof ROLE_NAMES] ?? m.role})` : ""}</option>
            ))}
          </select>
        );
      case "stockist":
        return (
          <select {...common}>
            <option value="">None</option>
            {(stockists.data ?? []).map((s) => (
              <option key={s.id} value={s.id}>{s.firmName}</option>
            ))}
          </select>
        );
      default:
        return <input {...common} type={f.type ?? "text"} required={f.required} maxLength={f.max} />;
    }
  };

  return (
    <Modal
      wide
      title={record ? `Edit ${record[config.nameKey]}` : `Add ${config.singular}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="master-form" busy={busy}>Save</Button>
        </>
      }
    >
      <form id="master-form" className="form" onSubmit={submit}>
        <div className="grid-2">
          {config.fields.map((f) => f.key === "pin" ? (
            <PincodeField
              key={f.key}
              label={f.label}
              value={values.pin}
              onChange={(v) => set("pin", v)}
              onPlace={(p, before) => setValues((x) => ({ ...x, city: p.district, state: p.state, address: fillAddress(x.address, before?.area ?? "", p.area, 500) }))}
            />
          ) : (
            <Field key={f.key} label={f.label} required={f.required} hint={f.hint} className={f.wide ? "span-2" : ""}>
              {(id) => control(f, id)}
            </Field>
          ))}
        </div>
        {record && (
          <label className="inline-gap">
            <input type="checkbox" checked={isActive} onChange={(e) => setIsActive(e.target.checked)} /> Active (inactive records cannot be visited or planned)
          </label>
        )}
        {record && record.lat != null && (
          <p className="muted small">
            <MapPin size={12} /> Saved location {Number(record.lat).toFixed(5)}, {Number(record.lng).toFixed(5)}. Visits are measured against it.
          </p>
        )}
      </form>
    </Modal>
  );
}

export const Doctors = () => <MasterPage config={DOCTORS} />;
export const Chemists = () => <MasterPage config={CHEMISTS} />;
export const Stockists = () => <MasterPage config={STOCKISTS} />;
export const PharmaProducts = () => <MasterPage config={PRODUCTS} />;
