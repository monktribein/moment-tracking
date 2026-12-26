import { useState, type FormEvent } from "react";
import { Building2, ClipboardList, Copy, ImagePlus, KeyRound, Plus, Power, RefreshCw, Settings2, Trash2, Unlink, UserPlus, Users } from "lucide-react";
import { platformApi, type CompanyInput } from "../../api";
import { DetailsSkeleton, TableSkeleton, TextSkeleton } from "../../components/Skeleton";
import { Badge, Button, Drawer, Empty, ErrorBox, Field, Modal, PageHeader, Pagination, Photo, SearchBox, StatCard, errorText, useFeedback } from "../../components/ui";
import { fmtDate, fmtDateTime, generatePassword } from "../../format";
import { changeRow, useAsync } from "../../hooks";
import { INDUSTRIES, industryLabel, moduleLabel, modulesFor, toggleModules, type Industry, type ModuleKey } from "../../modules";
import type { Company, CompanyAdmin, CompanyDetail } from "../../types";
import { companySignInLink, domainProblem, normalizeDomain, slugFromName, slugProblem } from "../../brand";

/** Sign-in details to show once (the password is never shown again). */
interface Credentials {
  title: string;
  intro: string;
  company: string;
  name: string;
  email: string;
  password: string;
}

const isEmail = (v: string) => /^\S+@\S+\.\S+$/.test(v.trim());

function CompanyStatus({ status }: { status: string }) {
  return status === "active" ? <Badge tone="green">Active</Badge> : <Badge tone="red">Suspended</Badge>;
}

/** The module keys a company of this industry can have. */
const keysFor = (industry: Industry | string | undefined): ModuleKey[] => modulesFor(industry).map((m) => m.key);

/** How many of its industry's paid modules a company has, with their names on hover. */
function ModulesBadge({ modules, industry }: { modules: string[]; industry?: Industry }) {
  const all = keysFor(industry);
  const names = modules.map(moduleLabel).join(", ") || "No modules";
  if (all.every((m) => modules.includes(m))) return <Badge tone="green" title={names}>All {all.length}</Badge>;
  return (
    <Badge tone={modules.length ? "amber" : "red"} title={names}>
      {modules.length} of {all.length}
    </Badge>
  );
}

/** Marketing or pharma, as a small badge. */
function IndustryBadge({ industry }: { industry?: Industry }) {
  return industry === "pharma" ? <Badge tone="violet">Pharma</Badge> : <Badge tone="blue">Marketing</Badge>;
}

/** The longest side of a stored logo, in pixels: big enough for the sidebar, small enough to store inline. */
const LOGO_PX = 256;
const LOGO_MAX_CHARS = 300_000;

/** Reads an image file and shrinks it to a data: URL the API accepts: WebP, a fraction of the size of PNG. */
async function readLogo(file: File): Promise<string> {
  if (!["image/png", "image/jpeg", "image/webp"].includes(file.type)) throw new Error("Choose a PNG, JPG or WEBP image.");
  if (file.size > 5 * 1024 * 1024) throw new Error("The image is larger than 5 MB.");
  const url = URL.createObjectURL(file);
  try {
    const img = await new Promise<HTMLImageElement>((resolve, reject) => {
      const i = new Image();
      i.onload = () => resolve(i);
      i.onerror = () => reject(new Error("That file could not be read as an image."));
      i.src = url;
    });
    const scale = Math.min(1, LOGO_PX / Math.max(img.naturalWidth, img.naturalHeight));
    const canvas = document.createElement("canvas");
    canvas.width = Math.max(1, Math.round(img.naturalWidth * scale));
    canvas.height = Math.max(1, Math.round(img.naturalHeight * scale));
    canvas.getContext("2d")!.drawImage(img, 0, 0, canvas.width, canvas.height);
    // A browser that cannot write WebP (Safari) returns a PNG instead; JPEG is the last resort.
    let data = canvas.toDataURL("image/webp", 0.9);
    if (data.length > LOGO_MAX_CHARS) data = canvas.toDataURL("image/jpeg", 0.85);
    if (data.length > LOGO_MAX_CHARS) throw new Error("The logo is too detailed to store. Try a simpler image.");
    return data;
  } finally {
    URL.revokeObjectURL(url);
  }
}

/** Pick, preview and remove a logo. `value` is a data: URL or "". */
function LogoPicker({ value, onChange, busy }: { value: string; onChange: (logo: string) => void; busy?: boolean }) {
  const [error, setError] = useState("");
  return (
    <div className="stack">
      {value ? <img className="logo-preview" src={value} alt="Company logo" /> : <span className="muted small">No logo yet: the dashboard shows the company name.</span>}
      <div className="inline-gap">
        <label className={`btn btn-secondary btn-sm`} style={{ width: "fit-content" }}>
          <ImagePlus size={15} /> {value ? "Replace logo" : "Choose logo"}
          <input
            type="file"
            accept="image/png,image/jpeg,image/webp"
            hidden
            disabled={busy}
            onChange={async (e) => {
              const file = e.target.files?.[0];
              e.target.value = "";
              if (!file) return;
              setError("");
              try {
                onChange(await readLogo(file));
              } catch (err) {
                setError((err as Error).message);
              }
            }}
          />
        </label>
        {value && (
          <Button size="sm" icon={<Trash2 size={14} />} disabled={busy} onClick={() => onChange("")}>
            Remove
          </Button>
        )}
      </div>
      {error && <span className="field-error">{error}</span>}
      <span className="field-hint">PNG, JPG or WEBP. It is shrunk to {LOGO_PX} px and shown in the sidebar for the company's Super Admins and staff.</span>
    </div>
  );
}

/** The module checkboxes: one row per module with what it includes. */
function ModulePicks({
  value,
  onToggle,
  busy,
  disabled,
  columns = 1,
  industry,
}: {
  value: string[];
  onToggle: (key: ModuleKey, on: boolean) => void;
  busy?: ModuleKey | null;
  disabled?: boolean;
  columns?: 1 | 2;
  /** Only this industry's modules are offered. */
  industry?: Industry;
}) {
  return (
    <div className={`module-picks${columns === 2 ? " two" : ""}`}>
      {modulesFor(industry).map((m) => {
        const on = value.includes(m.key);
        return (
          <label key={m.key} className={`module-pick${on ? "" : " is-off"}${busy === m.key ? " is-busy" : ""}`}>
            <input type="checkbox" checked={on} disabled={disabled} onChange={(e) => onToggle(m.key, e.target.checked)} />
            <span className="module-main">
              <span className="cell-title">{m.label}</span>
              <span className="cell-sub" style={{ display: "block" }}>
                {m.description}
              </span>
            </span>
            {columns === 1 && <Badge tone={on ? "green" : "gray"}>{busy === m.key ? "Saving…" : on ? "On" : "Off"}</Badge>}
          </label>
        );
      })}
    </div>
  );
}

async function copy(text: string, toast: (t: string) => void) {
  try {
    await navigator.clipboard.writeText(text);
    toast("Copied");
  } catch {
    /* clipboard blocked: the text is on screen to copy by hand */
  }
}

const PAGE_SIZE = 20;

export default function Companies() {
  const { toast, confirm } = useFeedback();
  const [term, setTerm] = useState("");
  const [status, setStatus] = useState("");
  const [page, setPage] = useState(1);
  const list = useAsync(() => platformApi.companies({ page, limit: PAGE_SIZE, search: term || undefined, status: status || undefined }), [page, term, status]);
  const [creating, setCreating] = useState(false);
  const [openId, setOpenId] = useState<string | null>(null);
  const [credentials, setCredentials] = useState<Credentials | null>(null);
  const [busy, setBusy] = useState<string | null>(null);

  const totals = list.data?.totals;
  const filtered = Boolean(term || status);
  const refresh = () => list.reload(true);

  const toggleStatus = async (c: Company) => {
    const suspend = c.status === "active";
    if (
      suspend &&
      !(await confirm({
        title: `Suspend ${c.name}?`,
        message:
          "Its Super Admins and all its staff are signed out at once and cannot sign in until you activate the company again. Nothing is deleted.",
        confirmLabel: "Suspend company",
        danger: true,
      }))
    )
      return;
    setBusy(c.id);
    try {
      const next = suspend ? "suspended" : "active";
      await list.optimistic(changeRow(c.id, { status: next }), () => platformApi.updateCompany(c.id, { status: next }));
      toast(suspend ? `${c.name} suspended` : `${c.name} is active again`);
    } catch (err) {
      toast(errorText(err), "error");
    } finally {
      setBusy(null);
    }
  };

  return (
    <>
      <PageHeader
        title="Companies"
        subtitle="Each company has its own Super Admin, staff, leads and tracking. Companies never see each other's data."
        actions={
          <>
            <Button icon={<RefreshCw size={16} />} onClick={refresh}>
              Refresh
            </Button>
            <Button variant="primary" icon={<Plus size={16} />} onClick={() => setCreating(true)}>
              Add company
            </Button>
          </>
        }
      />

      <div className="stat-grid">
        <StatCard label="Companies" value={totals?.companies ?? "—"} hint={totals ? `${totals.active} active` : "\u00a0"} icon={<Building2 size={20} />} />
        <StatCard label="Staff accounts" value={totals?.staff ?? "—"} hint="Across every company" tone="blue" icon={<Users size={20} />} />
        <StatCard label="Leads" value={totals?.leads ?? "—"} hint="Across every company" tone="violet" icon={<ClipboardList size={20} />} />
      </div>

      <div className="card">
        <div className="toolbar">
          <div className="toolbar-right">
            <SearchBox placeholder="Search company or contact…" value={term} onSearch={(t) => (setTerm(t), setPage(1))} />
            <select value={status} onChange={(e) => (setStatus(e.target.value), setPage(1))} aria-label="Status">
              <option value="">Any status</option>
              <option value="active">Active</option>
              <option value="suspended">Suspended</option>
            </select>
          </div>
        </div>

        {list.error ? (
          <ErrorBox error={list.error} onRetry={() => list.reload()} />
        ) : !list.data ? (
          <TableSkeleton head={["Company", "Super Admins", "Staff", "Leads", "Modules", "Added", "Status"]} />
        ) : !list.data.items.length ? (
          <Empty
            icon={<Building2 size={28} />}
            title={filtered ? "No company matches" : "No companies yet"}
            action={!filtered && <Button variant="primary" icon={<Plus size={16} />} onClick={() => setCreating(true)}>Add company</Button>}
          >
            {filtered ? "Try another search or status." : "Add your first company. You create its Super Admin at the same time."}
          </Empty>
        ) : (
          <>
          <div className={`table-wrap${list.loading ? " is-reloading" : ""}`}>
            <table className="table table-cards">
              <thead>
                <tr>
                  <th>Company</th>
                  <th className="num">Super Admins</th>
                  <th className="num">Staff</th>
                  <th className="num">Leads</th>
                  <th>Modules</th>
                  <th>Added</th>
                  <th>Status</th>
                  <th className="actions-col">
                    <span className="sr-only">Actions</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {list.data.items.map((c) => (
                  // Clicking a company opens its details: modules, Super Admins, totals.
                  <tr key={c.id} className="clickable" onClick={() => setOpenId(c.id)}>
                    <td>
                      <div className="inline-gap">
                        <Photo className="company-cell-logo" src={c.logo} alt="" size={32}>
                          <Building2 size={17} className="muted" />
                        </Photo>
                        <div>
                          <div className="cell-title inline-gap">
                            {c.name} <IndustryBadge industry={c.industry} />
                          </div>
                          <div className="cell-sub">{[c.contactPerson, c.contactPhone, c.contactEmail].filter(Boolean).join(" · ") || "—"}</div>
                        </div>
                      </div>
                    </td>
                    <td data-label="Super Admins" className="num">{c.counts.superAdmins}</td>
                    <td data-label="Staff" className="num" title={`${c.counts.activeStaff} active`}>
                      {c.counts.staff}
                    </td>
                    <td data-label="Leads" className="num">{c.counts.leads}</td>
                    <td data-label="Modules">
                      <ModulesBadge modules={c.modules ?? keysFor(c.industry)} industry={c.industry} />
                    </td>
                    <td data-label="Added" className="nowrap">{fmtDate(c.createdAt)}</td>
                    <td data-label="Status">
                      <CompanyStatus status={c.status} />
                    </td>
                    <td className="actions-col" onClick={(e) => e.stopPropagation()}>
                      <div className="row-actions">
                        <button type="button" className="icon-btn" title="Manage" aria-label={`Manage ${c.name}`} onClick={() => setOpenId(c.id)}>
                          <Settings2 size={16} />
                        </button>
                        <button
                          type="button"
                          className={`icon-btn${c.status === "active" ? "" : " text-green"}`}
                          title={c.status === "active" ? "Suspend company" : "Activate company"}
                          aria-label={`${c.status === "active" ? "Suspend" : "Activate"} ${c.name}`}
                          onClick={() => toggleStatus(c)}
                          disabled={busy === c.id}
                        >
                          <Power size={16} />
                        </button>
                      </div>
                    </td>
                  </tr>
                ))}
              </tbody>
            </table>
          </div>
          <Pagination page={page} limit={PAGE_SIZE} total={list.data.total} onPage={setPage} />
          </>
        )}
      </div>

      {creating && (
        <CreateCompany
          onClose={() => setCreating(false)}
          onCreated={(company, admin, password) => {
            setCreating(false);
            // The newest company is the first one of the first page.
            setPage(1);
            refresh();
            if (password === null) {
              toast(`${company.name} created. ${admin.name} can now switch to it from their dashboard with their usual sign-in.`);
              return;
            }
            setCredentials({
              title: "Company created",
              intro: `Share these sign-in details with ${admin.name}, the Super Admin of ${company.name}.`,
              company: company.name,
              name: admin.name,
              email: admin.email,
              password,
            });
          }}
        />
      )}

      {openId && (
        <CompanyDrawer
          id={openId}
          onClose={() => setOpenId(null)}
          onChanged={refresh}
          onCredentials={setCredentials}
        />
      )}

      {credentials && <CredentialsModal credentials={credentials} onClose={() => setCredentials(null)} />}
    </>
  );
}

function CredentialsModal({ credentials: c, onClose }: { credentials: Credentials; onClose: () => void }) {
  const { toast } = useFeedback();
  return (
    <Modal
      title={c.title}
      onClose={onClose}
      footer={
        <Button variant="primary" onClick={onClose}>
          Done
        </Button>
      }
    >
      <p>{c.intro} The password is not shown again.</p>
      <div className="credentials">
        <div>
          <span className="muted">Signs in at</span>
          <strong>This dashboard, with Email</strong>
        </div>
        <div>
          <span className="muted">Company</span>
          <strong>{c.company}</strong>
        </div>
        <div>
          <span className="muted">Email</span>
          <strong>{c.email}</strong>
        </div>
        <div>
          <span className="muted">Password</span>
          <strong className="mono">{c.password}</strong>
        </div>
      </div>
      <Button icon={<Copy size={16} />} onClick={() => copy(`Company: ${c.company}\nEmail: ${c.email}\nPassword: ${c.password}`, toast)}>
        Copy details
      </Button>
    </Modal>
  );
}

function PasswordField({ value, onChange, error }: { value: string; onChange: (v: string) => void; error?: string }) {
  return (
    <Field label="Password" required error={error} hint="At least 6 characters. They can change it under My account.">
      {(id) => (
        <div className="input-with-button">
          <input id={id} className="mono" value={value} onChange={(e) => onChange(e.target.value)} autoComplete="new-password" />
          <Button onClick={() => onChange(generatePassword(14))}>New</Button>
        </div>
      )}
    </Field>
  );
}

function CreateCompany({
  onClose,
  onCreated,
}: {
  onClose: () => void;
  /** `password` is null when the company went to an existing Super Admin (their sign-in does not change). */
  onCreated: (company: Company, admin: CompanyAdmin, password: string | null) => void;
}) {
  // A new Super Admin, or one who already runs another company and gets this one in their switcher.
  const [adminMode, setAdminMode] = useState<"new" | "existing">("new");
  const [existingAdminId, setExistingAdminId] = useState("");
  const superAdmins = useAsync(() => platformApi.superAdmins(), []);
  const [f, setF] = useState({
    name: "",
    contactPerson: "",
    contactPhone: "",
    contactEmail: "",
    notes: "",
    adminName: "",
    adminEmail: "",
    adminPassword: generatePassword(14),
  });
  // What the company does decides which modules it can have; it cannot be changed later.
  const [industry, setIndustry] = useState<Industry>("marketing");
  // Every module of its industry to start with; untick the ones this company does not pay for.
  const [modules, setModules] = useState<ModuleKey[]>(keysFor("marketing"));
  const [logo, setLogo] = useState("");
  // The web name follows the company name until the owner types one of their own.
  const [slugTyped, setSlugTyped] = useState<string | null>(null);
  const slug = slugTyped ?? slugFromName(f.name);
  const [domain, setDomain] = useState("");
  const pickIndustry = (next: Industry) => {
    setIndustry(next);
    setModules(keysFor(next));
  };
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const set = (key: keyof typeof f, value: string) => setF((s) => ({ ...s, [key]: value }));

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError("");
    const next: Record<string, string> = {};
    if (f.name.trim().length < 2) next.name = "Enter the company name.";
    if (slug && slugProblem(slug)) next.slug = slugProblem(slug);
    if (normalizeDomain(domain) && domainProblem(normalizeDomain(domain))) next.domain = domainProblem(normalizeDomain(domain));
    if (f.contactEmail.trim() && !isEmail(f.contactEmail)) next.contactEmail = "Enter a valid email or leave it empty.";
    if (adminMode === "existing") {
      if (!existingAdminId) next.existingAdminId = "Choose the Super Admin who will run this company.";
    } else {
      if (f.adminName.trim().length < 2) next.adminName = "Enter the Super Admin's name.";
      if (!isEmail(f.adminEmail)) next.adminEmail = "Enter the email they will sign in with.";
      if (f.adminPassword.length < 6) next.adminPassword = "At least 6 characters.";
    }
    setErrors(next);
    if (Object.keys(next).length) return;

    setBusy(true);
    try {
      const result = await platformApi.createCompany({
        name: f.name.trim(),
        contactPerson: f.contactPerson.trim(),
        contactPhone: f.contactPhone.trim(),
        contactEmail: f.contactEmail.trim(),
        notes: f.notes.trim(),
        ...(adminMode === "existing"
          ? { existingAdminId }
          : { adminName: f.adminName.trim(), adminEmail: f.adminEmail.trim(), adminPassword: f.adminPassword }),
        industry,
        modules,
        ...(logo ? { logo } : {}),
        // A typed web name is checked by the server; a generated one is made free there (-2, -3 ...).
        ...(slugTyped ? { slug: slugTyped } : {}),
        ...(normalizeDomain(domain) ? { customDomain: normalizeDomain(domain) } : {}),
      });
      onCreated(result.company, result.admin, adminMode === "existing" ? null : f.adminPassword);
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
    }
  };

  return (
    <Modal
      title="Add company"
      onClose={onClose}
      wide
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="company-form" busy={busy}>
            Create company
          </Button>
        </>
      }
    >
      <form id="company-form" className="form" onSubmit={submit} noValidate>
        <h3 className="form-section">Type of company</h3>
        <p className="muted small">Decides the menus, modules and roles its Super Admin and staff get. It cannot be changed after the company is created.</p>
        <div className="module-picks two">
          {INDUSTRIES.map((i) => (
            <label key={i.key} className={`module-pick${industry === i.key ? "" : " is-off"}`}>
              <input type="radio" name="industry" checked={industry === i.key} onChange={() => pickIndustry(i.key)} />
              <span className="module-main">
                <span className="cell-title">{i.label}</span>
                <span className="cell-sub" style={{ display: "block" }}>
                  {i.description}
                </span>
              </span>
            </label>
          ))}
        </div>

        <h3 className="form-section">Company</h3>
        <Field label="Company name" required error={errors.name}>
          {(id) => <input id={id} value={f.name} onChange={(e) => set("name", e.target.value)} autoFocus />}
        </Field>
        <Field label="Logo">{() => <LogoPicker value={logo} onChange={setLogo} />}</Field>
        <Field
          label="Web address"
          error={errors.slug}
          hint={
            slug ? (
              <>
                The company&apos;s own sign-in page: <b style={{ wordBreak: "break-all" }}>{companySignInLink(slug)}</b>. It shows only the company&apos;s name and logo.
              </>
            ) : (
              "Made from the company name. The company's own sign-in page, showing only its name and logo."
            )
          }
        >
          {(id) => (
            <input
              id={id}
              value={slug}
              placeholder="company-name"
              onChange={(e) => setSlugTyped(e.target.value.toLowerCase().replace(/\s+/g, "-"))}
            />
          )}
        </Field>
        <Field
          label="Company's own domain (optional)"
          error={errors.domain}
          hint="If the company has bought a domain, e.g. indopride.com, the whole site opens there with only its name and logo. You can add it later too."
        >
          {(id) => <input id={id} value={domain} placeholder="indopride.com" onChange={(e) => setDomain(e.target.value)} />}
        </Field>
        <div className="grid-2">
          <Field label="Contact person">
            {(id) => <input id={id} value={f.contactPerson} onChange={(e) => set("contactPerson", e.target.value)} />}
          </Field>
          <Field label="Contact phone">
            {(id) => <input id={id} type="tel" value={f.contactPhone} onChange={(e) => set("contactPhone", e.target.value)} />}
          </Field>
        </div>
        <Field label="Contact email" error={errors.contactEmail}>
          {(id) => <input id={id} type="email" value={f.contactEmail} onChange={(e) => set("contactEmail", e.target.value)} />}
        </Field>
        <Field label="Notes">
          {(id) => <textarea id={id} rows={2} value={f.notes} onChange={(e) => set("notes", e.target.value)} />}
        </Field>

        <h3 className="form-section">Modules</h3>
        <p className="muted small">
          What this company may use. You can switch any module on or off later from the company&apos;s details. Dashboard, employees, reports
          and the audit log are always included.
        </p>
        <ModulePicks
          columns={2}
          industry={industry}
          value={modules}
          onToggle={(key, on) => setModules((cur) => toggleModules(cur, key, on, industry))}
        />

        <h3 className="form-section">Super Admin</h3>
        <div className="module-picks two">
          <label className={`module-pick${adminMode === "new" ? "" : " is-off"}`}>
            <input type="radio" name="admin-mode" checked={adminMode === "new"} onChange={() => setAdminMode("new")} />
            <span className="module-main">
              <span className="cell-title">New Super Admin</span>
              <span className="cell-sub" style={{ display: "block" }}>
                Create a new sign-in for the person who runs this company.
              </span>
            </span>
          </label>
          <label className={`module-pick${adminMode === "existing" ? "" : " is-off"}`}>
            <input type="radio" name="admin-mode" checked={adminMode === "existing"} onChange={() => setAdminMode("existing")} />
            <span className="module-main">
              <span className="cell-title">Existing Super Admin (another company)</span>
              <span className="cell-sub" style={{ display: "block" }}>
                Someone who already runs a company here. They keep their sign-in and switch between their companies from one dashboard.
              </span>
            </span>
          </label>
        </div>
        {adminMode === "existing" ? (
          <Field
            label="Super Admin"
            required
            error={errors.existingAdminId ?? (superAdmins.error ? errorText(superAdmins.error) : undefined)}
            hint="This company is added to their company switcher. Their email and password stay the same."
          >
            {(id) => (
              <select id={id} value={existingAdminId} onChange={(e) => setExistingAdminId(e.target.value)} disabled={superAdmins.loading && !superAdmins.data}>
                <option value="">{superAdmins.loading && !superAdmins.data ? "Loading…" : "Choose a Super Admin"}</option>
                {(superAdmins.data ?? [])
                  .filter((a) => a.status === "active")
                  .map((a) => (
                    <option key={a.id} value={a.id}>
                      {a.name} · {a.email} ({a.companies.map((c) => c.name).join(", ") || "no company"})
                    </option>
                  ))}
              </select>
            )}
          </Field>
        ) : (
          <>
            <p className="muted small">
              This person runs the company: they sign in with this email and create the company's staff. They see only the companies you give them.
            </p>
            <div className="grid-2">
              <Field label="Name" required error={errors.adminName}>
                {(id) => <input id={id} value={f.adminName} onChange={(e) => set("adminName", e.target.value)} />}
              </Field>
              <Field label="Email" required error={errors.adminEmail}>
                {(id) => <input id={id} type="email" value={f.adminEmail} onChange={(e) => set("adminEmail", e.target.value)} autoComplete="off" />}
              </Field>
            </div>
            <PasswordField value={f.adminPassword} onChange={(v) => set("adminPassword", v)} error={errors.adminPassword} />
          </>
        )}
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

function CompanyDrawer({
  id,
  onClose,
  onChanged,
  onCredentials,
}: {
  id: string;
  onClose: () => void;
  /** Something the list shows has changed. */
  onChanged: () => void;
  onCredentials: (c: Credentials) => void;
}) {
  const { toast, confirm } = useFeedback();
  const data = useAsync(() => platformApi.company(id), [id]);
  const [form, setForm] = useState<CompanyInput | null>(null);
  const [saving, setSaving] = useState(false);
  const [adding, setAdding] = useState(false);
  const [resetting, setResetting] = useState<CompanyAdmin | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [moduleBusy, setModuleBusy] = useState<ModuleKey | null>(null);
  const [logoBusy, setLogoBusy] = useState(false);
  const [slugBusy, setSlugBusy] = useState(false);

  const company = data.data;
  const f: CompanyInput = form ?? {
    name: company?.name ?? "",
    contactPerson: company?.contactPerson ?? "",
    contactPhone: company?.contactPhone ?? "",
    contactEmail: company?.contactEmail ?? "",
    notes: company?.notes ?? "",
  };
  const set = (key: keyof CompanyInput, value: string) => setForm({ ...f, [key]: value });

  const setDetail = (next: Company, admins?: CompanyAdmin[]) =>
    data.setData((cur) => ({ ...(cur as CompanyDetail), ...next, admins: admins ?? cur?.admins ?? [] }));

  const save = async (e: FormEvent) => {
    e.preventDefault();
    if (!company || !form) return;
    if ((form.name ?? "").trim().length < 2) return toast("Enter the company name.", "error");
    if (form.contactEmail?.trim() && !isEmail(form.contactEmail)) return toast("Enter a valid contact email or leave it empty.", "error");
    setSaving(true);
    try {
      const saved = await platformApi.updateCompany(company.id, {
        name: form.name?.trim(),
        contactPerson: form.contactPerson?.trim(),
        contactPhone: form.contactPhone?.trim(),
        contactEmail: form.contactEmail?.trim(),
        notes: form.notes?.trim(),
      });
      setDetail(saved);
      onChanged();
      setForm(null);
      toast("Company saved");
    } catch (err) {
      toast(errorText(err), "error");
    } finally {
      setSaving(false);
    }
  };

  /** Saves at once. Off: the company's Super Admins and staff lose the module from their next request. */
  const toggleModule = async (key: ModuleKey, on: boolean) => {
    if (!company || moduleBusy) return;
    const label = moduleLabel(key);
    const current = company.modules ?? keysFor(company.industry);
    // Dependencies move together: Daily Call Reports goes with Field visits; ticking it brings Visits back.
    const next = toggleModules(current, key, on, company.industry);
    const alsoOff = current.filter((m) => m !== key && !next.includes(m)).map(moduleLabel);
    const alsoOn = next.filter((m) => m !== key && !current.includes(m)).map(moduleLabel);
    if (
      !on &&
      !(await confirm({
        title: `Switch off ${label} for ${company.name}?`,
        message: `Its Super Admins and staff lose ${label} at once: the pages leave their menu and the server refuses every ${label} request, in the dashboard and in the apps.${alsoOff.length ? ` ${alsoOff.join(" and ")} cannot work without it and switch off too.` : ""} Nothing is deleted. Switch it on again to give the access back.`,
        confirmLabel: `Switch off ${label}`,
        danger: true,
      }))
    )
      return;
    setModuleBusy(key);
    try {
      await data.optimistic((d) => ({ ...d, modules: next }), () => platformApi.updateCompany(company.id, { modules: next }), (d, saved) => ({ ...d, ...saved }));
      onChanged();
      toast(on ? `${[label, ...alsoOn].join(", ")} switched on for ${company.name}` : `${[label, ...alsoOff].join(", ")} switched off for ${company.name}`);
    } catch (err) {
      toast(errorText(err), "error");
    } finally {
      setModuleBusy(null);
    }
  };

  /** Changes the web name: the old link stops working at once. */
  const saveSlug = async (slug: string) => {
    if (!company) return false;
    if (company.slug && !(await confirm({ title: "Change the web address?", message: `The old link ${companySignInLink(company.slug)} stops working. Send the company the new one.`, confirmLabel: "Change" })))
      return false;
    setSlugBusy(true);
    try {
      const saved = await platformApi.updateCompany(company.id, { slug });
      setDetail(saved);
      onChanged();
      toast("Web address saved");
      return true;
    } catch (err) {
      toast(errorText(err), "error");
      return false;
    } finally {
      setSlugBusy(false);
    }
  };

  /** Sets or removes the company's own domain. */
  const saveDomain = async (customDomain: string) => {
    if (!company) return false;
    setSlugBusy(true);
    try {
      const saved = await platformApi.updateCompany(company.id, { customDomain });
      setDetail(saved);
      onChanged();
      toast(customDomain ? "Domain saved" : "Domain removed");
      return true;
    } catch (err) {
      toast(errorText(err), "error");
      return false;
    } finally {
      setSlugBusy(false);
    }
  };

  /** Saves the logo at once; the company's dashboards show it from their next page load. */
  const saveLogo = async (logo: string) => {
    if (!company) return;
    setLogoBusy(true);
    try {
      const saved = await platformApi.updateCompany(company.id, { logo });
      setDetail(saved);
      onChanged();
      toast(logo ? "Logo saved" : "Logo removed");
    } catch (err) {
      toast(errorText(err), "error");
    } finally {
      setLogoBusy(false);
    }
  };

  const toggleAdmin = async (a: CompanyAdmin) => {
    const suspend = a.status === "active";
    if (
      suspend &&
      !(await confirm({
        title: `Suspend ${a.name}?`,
        message: "They are signed out at once and cannot sign in until you activate the account again.",
        confirmLabel: "Suspend",
        danger: true,
      }))
    )
      return;
    setBusy(a.id);
    try {
      const status = suspend ? "suspended" : "active";
      const withAdmin = (d: CompanyDetail, next: CompanyAdmin) => ({ ...d, admins: d.admins.map((x) => (x.id === next.id ? next : x)) });
      await data.optimistic((d) => withAdmin(d, { ...a, status }), () => platformApi.updateAdmin(a.id, { status }), withAdmin);
      toast(suspend ? `${a.name} suspended` : `${a.name} is active again`);
    } catch (err) {
      toast(errorText(err), "error");
    } finally {
      setBusy(null);
    }
  };

  /** Takes this company out of the switcher of a Super Admin who was given it later. */
  const unlinkAdmin = async (a: CompanyAdmin) => {
    if (!company) return;
    if (
      !(await confirm({
        title: `Remove ${company.name} from ${a.name}?`,
        message: "They can no longer switch to this company and are signed out once. Their own company and account stay as they are.",
        confirmLabel: "Remove access",
        danger: true,
      }))
    )
      return;
    setBusy(a.id);
    try {
      await platformApi.unlinkAdmin(company.id, a.id);
      setDetail(company, company.admins.filter((x) => x.id !== a.id));
      onChanged();
      toast(`${a.name} no longer runs ${company.name}`);
    } catch (err) {
      toast(errorText(err), "error");
    } finally {
      setBusy(null);
    }
  };

  return (
    <Drawer
      title={company?.name ?? "Company"}
      subtitle={company ? <CompanyStatus status={company.status} /> : undefined}
      onClose={onClose}
    >
      {data.error ? (
        <ErrorBox error={data.error} onRetry={() => data.reload()} />
      ) : !company ? (
        <>
          <section className="card">
            <TextSkeleton lines={4} />
          </section>
          <section className="card">
            <DetailsSkeleton rows={7} />
          </section>
        </>
      ) : (
        <>
          <section className="card">
            <div className="card-head">
              <h2>Type and logo</h2>
              <IndustryBadge industry={company.industry} />
            </div>
            <p className="muted small">
              {industryLabel(company.industry)} company. The type was chosen when the company was created and cannot be changed.
            </p>
            <LogoPicker value={company.logo ?? ""} onChange={saveLogo} busy={logoBusy} />
          </section>

          <section className="card">
            <div className="card-head">
              <h2>Sign-in link</h2>
            </div>
            <p className="muted small">
              Share this link with the company. It opens the company&apos;s own sign-in page, with only its name and logo; after the first
              sign-in the browser remembers it, so staff never see the platform&apos;s name.
            </p>
            {company.slug || company.customDomain ? (
              <div className="inline-gap">
                <code className="small" style={{ wordBreak: "break-all", flex: 1 }}>{companySignInLink(company.slug ?? "", company.customDomain)}</code>
                <Button variant="secondary" size="sm" onClick={() => copy(companySignInLink(company.slug ?? "", company.customDomain), toast)}>
                  <Copy size={15} /> Copy
                </Button>
              </div>
            ) : (
              <p className="muted small">No web address yet: the server needs migration 0016 (npm run db:migrate).</p>
            )}
            <SlugEditor
              value={company.slug ?? ""}
              busy={slugBusy}
              onSave={saveSlug}
            />
          </section>

          <section className="card">
            <div className="card-head">
              <h2>Company&apos;s own domain</h2>
              {company.customDomain ? <Badge tone="green">{company.customDomain}</Badge> : <Badge>None</Badge>}
            </div>
            <p className="muted small">
              If the company has its own domain (e.g. indopride.com), the whole site opens there with only its name and logo, and only
              its own accounts can sign in.
            </p>
            <DomainEditor value={company.customDomain ?? ""} busy={slugBusy} onSave={saveDomain} />
            {company.customDomain && (
              <div className="muted small">
                <b>To make {company.customDomain} work (once):</b>
                <ol style={{ margin: "6px 0 0", paddingLeft: 18 }}>
                  <li>Vercel → this dashboard&apos;s project → Settings → Domains → add <b>{company.customDomain}</b> (and www.{company.customDomain}).</li>
                  <li>
                    At the company&apos;s domain provider (GoDaddy, Hostinger …) add the DNS records Vercel shows: usually <code>A @ 76.76.21.21</code>{" "}
                    and <code>CNAME www cname.vercel-dns.com</code>.
                  </li>
                  <li>Wait for Vercel to show &quot;Valid&quot; (minutes to a few hours), then open https://{company.customDomain}.</li>
                </ol>
              </div>
            )}
          </section>

          <section className="card">
            <div className="card-head">
              <h2>Modules</h2>
              <ModulesBadge modules={company.modules ?? keysFor(company.industry)} industry={company.industry} />
            </div>
            <p className="muted small">
              Tick the modules this company pays for. Unticking one takes it away from the company&apos;s Super Admins and staff at once;
              ticking it again gives it back with all its data. Dashboard, employees, reports and the audit log are always included.
            </p>
            <ModulePicks industry={company.industry} value={company.modules ?? keysFor(company.industry)} onToggle={toggleModule} busy={moduleBusy} disabled={moduleBusy !== null} />
          </section>

          <section className="card">
            <div className="card-head">
              <h2>Super Admins</h2>
              <Button size="sm" icon={<UserPlus size={16} />} onClick={() => setAdding(true)}>
                Add Super Admin
              </Button>
            </div>
            <ul className="list">
              {company.admins.map((a) => (
                <li key={a.id} className="list-row">
                  <div className="list-main">
                    <div className="cell-title">
                      {a.name} {a.status !== "active" && <Badge tone="red">Suspended</Badge>}
                      {a.companyId !== company.id && <Badge tone="blue">Added from another company</Badge>}
                      {a.companyId === company.id && (a.companyIds?.length ?? 1) > 1 && <Badge tone="blue">Runs {a.companyIds!.length} companies</Badge>}
                    </div>
                    <div className="cell-sub">
                      {a.email} · {a.lastLoginAt ? `last sign-in ${fmtDateTime(a.lastLoginAt)}` : "never signed in"}
                    </div>
                  </div>
                  <div className="row-actions">
                    {a.companyId !== company.id && (
                      <button
                        type="button"
                        className="icon-btn"
                        title="Remove this company from them"
                        aria-label={`Remove ${company.name} from ${a.name}`}
                        onClick={() => unlinkAdmin(a)}
                        disabled={busy === a.id}
                      >
                        <Unlink size={16} />
                      </button>
                    )}
                    <button type="button" className="icon-btn" title="Reset password" aria-label={`Reset password of ${a.name}`} onClick={() => setResetting(a)}>
                      <KeyRound size={16} />
                    </button>
                    <button
                      type="button"
                      className={`icon-btn${a.status === "active" ? "" : " text-green"}`}
                      title={a.status === "active" ? "Suspend" : "Activate"}
                      aria-label={`${a.status === "active" ? "Suspend" : "Activate"} ${a.name}`}
                      onClick={() => toggleAdmin(a)}
                      disabled={busy === a.id}
                    >
                      <Power size={16} />
                    </button>
                  </div>
                </li>
              ))}
            </ul>
          </section>

          <section className="card">
            <div className="card-head">
              <h2>Totals</h2>
            </div>
            <dl className="kv">
              <div className="kv-row">
                <dt>Staff accounts</dt>
                <dd>
                  {company.counts.staff} ({company.counts.activeStaff} active)
                </dd>
              </div>
              <div className="kv-row">
                <dt>Leads</dt>
                <dd>{company.counts.leads}</dd>
              </div>
              <div className="kv-row">
                <dt>Added</dt>
                <dd>{fmtDateTime(company.createdAt)}</dd>
              </div>
            </dl>
            <p className="muted small">You see totals only. The company's staff, leads and tracking are visible to its own Super Admins.</p>
          </section>

          <section className="card">
            <div className="card-head">
              <h2>Details</h2>
            </div>
            <form className="form" onSubmit={save}>
              <Field label="Company name" required>
                {(fid) => <input id={fid} value={f.name ?? ""} onChange={(e) => set("name", e.target.value)} />}
              </Field>
              <div className="grid-2">
                <Field label="Contact person">
                  {(fid) => <input id={fid} value={f.contactPerson ?? ""} onChange={(e) => set("contactPerson", e.target.value)} />}
                </Field>
                <Field label="Contact phone">
                  {(fid) => <input id={fid} type="tel" value={f.contactPhone ?? ""} onChange={(e) => set("contactPhone", e.target.value)} />}
                </Field>
              </div>
              <Field label="Contact email">
                {(fid) => <input id={fid} type="email" value={f.contactEmail ?? ""} onChange={(e) => set("contactEmail", e.target.value)} />}
              </Field>
              <Field label="Notes">
                {(fid) => <textarea id={fid} rows={3} value={f.notes ?? ""} onChange={(e) => set("notes", e.target.value)} />}
              </Field>
              <Button type="submit" variant="primary" busy={saving} disabled={!form}>
                Save changes
              </Button>
            </form>
          </section>
        </>
      )}

      {adding && company && (
        <AddAdmin
          company={company}
          onClose={() => setAdding(false)}
          onAdded={(admin, password) => {
            setAdding(false);
            setDetail(company, [...company.admins, admin]);
            onChanged();
            if (password === null) {
              toast(`${admin.name} can now switch to ${company.name} from their dashboard.`);
              return;
            }
            onCredentials({
              title: "Super Admin added",
              intro: `Share these sign-in details with ${admin.name}.`,
              company: company.name,
              name: admin.name,
              email: admin.email,
              password,
            });
          }}
        />
      )}

      {resetting && company && (
        <ResetAdminPassword
          admin={resetting}
          onClose={() => setResetting(null)}
          onDone={(password) => {
            const a = resetting;
            setResetting(null);
            onCredentials({
              title: "Password reset",
              intro: `${a.name} was signed out everywhere. Share the new password with them.`,
              company: company.name,
              name: a.name,
              email: a.email,
              password,
            });
          }}
        />
      )}
    </Drawer>
  );
}

function AddAdmin({
  company,
  onClose,
  onAdded,
}: {
  company: Company;
  onClose: () => void;
  /** `password` is null when an existing Super Admin was given this company. */
  onAdded: (admin: CompanyAdmin, password: string | null) => void;
}) {
  const [mode, setMode] = useState<"new" | "existing">("new");
  const [existingId, setExistingId] = useState("");
  const superAdmins = useAsync(() => platformApi.superAdmins(), []);
  // Those who do not run this company yet.
  const others = (superAdmins.data ?? []).filter((a) => a.status === "active" && !a.companies.some((c) => c.id === company.id));
  const [name, setName] = useState("");
  const [email, setEmail] = useState("");
  const [password, setPassword] = useState(() => generatePassword(14));
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError("");
    if (mode === "existing") {
      if (!existingId) return setError("Choose a Super Admin.");
      setBusy(true);
      try {
        onAdded(await platformApi.linkAdmin(company.id, existingId), null);
      } catch (err) {
        setError(errorText(err));
        setBusy(false);
      }
      return;
    }
    if (name.trim().length < 2) return setError("Enter their name.");
    if (!isEmail(email)) return setError("Enter the email they will sign in with.");
    if (password.length < 6) return setError("The password needs at least 6 characters.");
    setBusy(true);
    try {
      const result = await platformApi.addAdmin(company.id, { name: name.trim(), email: email.trim(), password });
      onAdded(result.admin, password);
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
    }
  };

  return (
    <Modal
      title={`Add Super Admin — ${company.name}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="add-admin-form" busy={busy}>
            {mode === "existing" ? "Give access" : "Create account"}
          </Button>
        </>
      }
    >
      <form id="add-admin-form" className="form" onSubmit={submit} noValidate>
        <div className="module-picks two">
          <label className={`module-pick${mode === "new" ? "" : " is-off"}`}>
            <input type="radio" name="add-admin-mode" checked={mode === "new"} onChange={() => setMode("new")} />
            <span className="module-main">
              <span className="cell-title">New account</span>
            </span>
          </label>
          <label className={`module-pick${mode === "existing" ? "" : " is-off"}`}>
            <input type="radio" name="add-admin-mode" checked={mode === "existing"} onChange={() => setMode("existing")} />
            <span className="module-main">
              <span className="cell-title">Existing Super Admin</span>
            </span>
          </label>
        </div>
        {mode === "existing" ? (
          <Field label="Super Admin" required hint="They keep their sign-in and switch to this company from their dashboard.">
            {(id) => (
              <select id={id} value={existingId} onChange={(e) => setExistingId(e.target.value)} disabled={superAdmins.loading && !superAdmins.data}>
                <option value="">{superAdmins.loading && !superAdmins.data ? "Loading…" : others.length ? "Choose a Super Admin" : "No other Super Admin"}</option>
                {others.map((a) => (
                  <option key={a.id} value={a.id}>
                    {a.name} · {a.email} ({a.companies.map((c) => c.name).join(", ")})
                  </option>
                ))}
              </select>
            )}
          </Field>
        ) : (
          <>
            <p className="muted small">They manage the same company's staff and data as its other Super Admins.</p>
            <Field label="Name" required>
              {(id) => <input id={id} value={name} onChange={(e) => setName(e.target.value)} autoFocus />}
            </Field>
            <Field label="Email" required>
              {(id) => <input id={id} type="email" value={email} onChange={(e) => setEmail(e.target.value)} autoComplete="off" />}
            </Field>
            <PasswordField value={password} onChange={setPassword} />
          </>
        )}
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

function ResetAdminPassword({
  admin,
  onClose,
  onDone,
}: {
  admin: CompanyAdmin;
  onClose: () => void;
  onDone: (password: string) => void;
}) {
  const [password, setPassword] = useState(() => generatePassword(14));
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (password.length < 6) return setError("At least 6 characters.");
    setBusy(true);
    setError("");
    try {
      await platformApi.resetAdminPassword(admin.id, password);
      onDone(password);
    } catch (err) {
      setError(errorText(err));
      setBusy(false);
    }
  };

  return (
    <Modal
      title={`Reset password — ${admin.name}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="reset-admin-form" busy={busy}>
            Reset password
          </Button>
        </>
      }
    >
      <form id="reset-admin-form" className="form" onSubmit={submit}>
        <p className="muted small">They are signed out of every device and must use the new password next time.</p>
        <PasswordField value={password} onChange={setPassword} error={error} />
      </form>
    </Modal>
  );
}

/** Change a company's web name (the /<web name> part of its sign-in link). */
function SlugEditor({ value, busy, onSave }: { value: string; busy: boolean; onSave: (slug: string) => Promise<boolean> }) {
  const [draft, setDraft] = useState(value);
  const [editing, setEditing] = useState(false);
  const problem = slugProblem(draft);
  if (!editing)
    return (
      <Button size="sm" style={{ width: "fit-content" }} onClick={() => (setDraft(value), setEditing(true))}>
        {value ? "Change web address" : "Set web address"}
      </Button>
    );
  return (
    <Field label="Web address" error={draft && problem ? problem : undefined} hint={draft && !problem ? companySignInLink(draft) : undefined}>
      {(id) => (
        <div className="inline-gap">
          <input id={id} value={draft} autoFocus onChange={(e) => setDraft(e.target.value.toLowerCase().replace(/\s+/g, "-"))} style={{ flex: 1 }} />
          <Button size="sm" variant="primary" busy={busy} disabled={Boolean(problem) || draft === value} onClick={async () => (await onSave(draft)) && setEditing(false)}>
            Save
          </Button>
          <Button size="sm" onClick={() => setEditing(false)}>
            Cancel
          </Button>
        </div>
      )}
    </Field>
  );
}

/** Set, change or remove a company's own domain. */
function DomainEditor({ value, busy, onSave }: { value: string; busy: boolean; onSave: (domain: string) => Promise<boolean> }) {
  const [draft, setDraft] = useState(value);
  const [editing, setEditing] = useState(false);
  const domain = normalizeDomain(draft);
  const problem = domain ? domainProblem(domain) : "";
  if (!editing)
    return (
      <div className="inline-gap">
        <Button size="sm" style={{ width: "fit-content" }} onClick={() => (setDraft(value), setEditing(true))}>
          {value ? "Change domain" : "Add domain"}
        </Button>
        {value && (
          <Button size="sm" variant="danger" busy={busy} onClick={() => onSave("")}>
            Remove
          </Button>
        )}
      </div>
    );
  return (
    <Field label="Domain" error={problem || undefined} hint={domain && !problem ? `https://${domain}` : "e.g. indopride.com"}>
      {(id) => (
        <div className="inline-gap">
          <input id={id} value={draft} autoFocus placeholder="indopride.com" onChange={(e) => setDraft(e.target.value)} style={{ flex: 1 }} />
          <Button size="sm" variant="primary" busy={busy} disabled={!domain || Boolean(problem) || domain === value} onClick={async () => (await onSave(domain)) && setEditing(false)}>
            Save
          </Button>
          <Button size="sm" onClick={() => setEditing(false)}>
            Cancel
          </Button>
        </div>
      )}
    </Field>
  );
}
