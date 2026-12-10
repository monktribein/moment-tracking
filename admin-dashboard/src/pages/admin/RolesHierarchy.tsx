import { useMemo, useState, type FormEvent, type ReactNode } from "react";
import { AlertTriangle, ChevronDown, ChevronRight, GitBranch, Network, Pencil, Plus, Search, ShieldCheck, Trash2, UserPlus, Users } from "lucide-react";
import { eco } from "../../eco/api";
import { useAction } from "../../eco/ui";
import { Kpi } from "../../eco/widgets";
import { Badge, Button, Empty, ErrorBox, Field, Modal, PageHeader, Spinner, Tabs } from "../../components/ui";
import { useAsync } from "../../hooks";

interface Role {
  id: string;
  code: string;
  name: string;
  description: string;
  isSystem: boolean;
  isActive: boolean;
  parentRoleId: string | null;
  permissions: string[];
  memberCount: number;
  /** false for the distributor and customer logins, which sit outside the hierarchy. */
  staff: boolean;
}

interface Emp {
  id: string;
  name: string;
  employeeCode: string;
  mobile: string;
  designation: string | null;
  department: string | null;
  roleId: string | null;
  managerId: string | null;
  isActive: boolean;
}

/** The role tree: parents, children and the chain above each role. */
function buildTree(roles: Role[]) {
  const byId = new Map(roles.map((r) => [r.id, r]));
  const staff = roles.filter((r) => r.staff);
  const order = (a: Role, b: Role) => (a.code === "admin" ? -1 : b.code === "admin" ? 1 : a.name.localeCompare(b.name));
  const children = new Map<string, Role[]>();
  const roots: Role[] = [];
  for (const r of staff) {
    const parent = r.parentRoleId ? byId.get(r.parentRoleId) : undefined;
    if (parent && parent.staff) children.set(parent.id, [...(children.get(parent.id) ?? []), r]);
    else roots.push(r);
  }
  roots.sort(order);
  for (const list of children.values()) list.sort(order);
  /** The roles above `id`, nearest first. */
  const chain = (id: string | null): Role[] => {
    const out: Role[] = [];
    let cursor = id ? byId.get(id)?.parentRoleId : null;
    while (cursor && out.length < 50 && !out.some((r) => r.id === cursor)) {
      const r = byId.get(cursor);
      if (!r) break;
      out.push(r);
      cursor = r.parentRoleId;
    }
    return out;
  };
  /** `id` and every role under it. */
  const subtree = (id: string): Set<string> => {
    const out = new Set<string>([id]);
    const walk = (k: string) => (children.get(k) ?? []).forEach((c) => !out.has(c.id) && (out.add(c.id), walk(c.id)));
    walk(id);
    return out;
  };
  return { byId, roots, children, chain, subtree, external: roles.filter((r) => !r.staff) };
}
type Tree = ReturnType<typeof buildTree>;

/**
 * The company's chain of command (Super Admin only): roles arranged in a tree (each role reports to a
 * parent role), new custom roles, who holds each role, and who reports to whom. A person can only
 * report to someone whose role is above theirs.
 */
export default function RolesHierarchy() {
  const data = useAsync(() => eco.roleHierarchy(), []);
  const [tab, setTab] = useState<"roles" | "people">("roles");
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [editing, setEditing] = useState<{ role: Role | null; parentId: string | null } | null>(null);
  const [permsOf, setPermsOf] = useState<Role | null>(null);
  const [assignTo, setAssignTo] = useState<Role | null>(null);
  const [deleting, setDeleting] = useState<Role | null>(null);

  const roles = (data.data?.roles ?? []) as Role[];
  const employees = (data.data?.employees ?? []) as Emp[];
  const tree = useMemo(() => buildTree(roles), [roles]);
  const selected = (selectedId && tree.byId.get(selectedId)) || tree.roots[0] || null;
  const reload = () => data.reload(true);

  if (data.error) return <ErrorBox error={data.error} onRetry={() => data.reload()} />;
  if (data.loading && !data.data) return <Spinner />;

  const active = employees.filter((e) => e.isActive);
  const noManager = active.filter((e) => !e.managerId && tree.chain(e.roleId).length > 0).length;
  const depth = (r: Role): number => tree.chain(r.id).length + 1;
  const levels = Math.max(0, ...roles.filter((r) => r.staff).map(depth));

  return (
    <>
      <PageHeader
        title="Roles & hierarchy"
        subtitle="Build your chain of command: add roles, place each role under the one it reports to, then assign people and set who reports to whom."
        actions={
          <Button variant="primary" icon={<Plus size={16} />} onClick={() => setEditing({ role: null, parentId: tree.roots.find((r) => r.code === "admin")?.id ?? null })}>
            Add role
          </Button>
        }
      />
      <div className="kpi-grid kpi-grid-4">
        <Kpi icon={<ShieldCheck size={22} />} tone="blue" label="Staff roles" value={roles.filter((r) => r.staff).length} hint={`${roles.filter((r) => r.staff && !r.isSystem).length} custom`} />
        <Kpi icon={<GitBranch size={22} />} tone="violet" label="Hierarchy levels" value={levels} />
        <Kpi icon={<Users size={22} />} tone="green" label="Active employees" value={active.length} />
        <Kpi icon={<AlertTriangle size={22} />} tone="amber" label="No manager set" value={noManager} hint="below the top level" />
      </div>
      <Tabs
        value={tab}
        onChange={setTab}
        items={[
          { value: "roles", label: "Role hierarchy" },
          { value: "people", label: "People & reporting", count: active.length },
        ]}
      />

      {tab === "roles" ? (
        <div className="rh-layout">
          <div className="card">
            <div className="card-head">
              <h2>Role tree</h2>
              <span className="muted small">Top = most senior</span>
            </div>
            {tree.roots.length ? (
              <RoleBranch nodes={tree.roots} tree={tree} selectedId={selected?.id ?? null} onSelect={setSelectedId} onAddChild={(r) => setEditing({ role: null, parentId: r.id })} />
            ) : (
              <Empty title="No roles yet" />
            )}
            {tree.external.length > 0 && (
              <div className="rh-external">
                <div className="muted small">Outside the hierarchy (portal logins)</div>
                <div className="chips">
                  {tree.external.map((r) => (
                    <Badge key={r.id}>{r.name}</Badge>
                  ))}
                </div>
              </div>
            )}
          </div>
          {selected && (
            <RoleDetail
              role={selected}
              tree={tree}
              employees={employees}
              onEdit={() => setEditing({ role: selected, parentId: selected.parentRoleId })}
              onAddChild={() => setEditing({ role: null, parentId: selected.id })}
              onPermissions={() => setPermsOf(selected)}
              onAssign={() => setAssignTo(selected)}
              onDelete={() => setDeleting(selected)}
              onChanged={reload}
            />
          )}
        </div>
      ) : (
        <PeopleView tree={tree} employees={employees} onChanged={reload} />
      )}

      {editing && (
        <RoleForm
          role={editing.role}
          parentId={editing.parentId}
          tree={tree}
          onClose={() => setEditing(null)}
          onSaved={(id) => {
            setEditing(null);
            if (id) setSelectedId(id);
            reload();
          }}
        />
      )}
      {permsOf && <PermissionsForm role={permsOf} catalogue={data.data?.catalogue ?? {}} onClose={() => setPermsOf(null)} onSaved={() => (setPermsOf(null), reload())} />}
      {assignTo && <AssignForm role={assignTo} tree={tree} employees={employees} onClose={() => setAssignTo(null)} onSaved={() => (setAssignTo(null), reload())} />}
      {deleting && (
        <DeleteRole
          role={deleting}
          parent={deleting.parentRoleId ? tree.byId.get(deleting.parentRoleId) : undefined}
          onClose={() => setDeleting(null)}
          onDeleted={() => {
            setDeleting(null);
            setSelectedId(null);
            reload();
          }}
        />
      )}
    </>
  );
}

function RoleBranch({ nodes, tree, selectedId, onSelect, onAddChild }: { nodes: Role[]; tree: Tree; selectedId: string | null; onSelect: (id: string) => void; onAddChild: (r: Role) => void }) {
  return (
    <ul className="rh-tree">
      {nodes.map((r) => (
        <RoleNode key={r.id} role={r} tree={tree} selectedId={selectedId} onSelect={onSelect} onAddChild={onAddChild} />
      ))}
    </ul>
  );
}

function RoleNode({ role, tree, selectedId, onSelect, onAddChild }: { role: Role; tree: Tree; selectedId: string | null; onSelect: (id: string) => void; onAddChild: (r: Role) => void }) {
  const [open, setOpen] = useState(true);
  const kids = tree.children.get(role.id) ?? [];
  return (
    <li>
      <div className={`rh-node${selectedId === role.id ? " selected" : ""}${role.isActive ? "" : " inactive"}`} onClick={() => onSelect(role.id)}>
        {kids.length ? (
          <button type="button" className="icon-btn rh-toggle" onClick={(e) => (e.stopPropagation(), setOpen((v) => !v))} aria-label={open ? "Collapse" : "Expand"}>
            {open ? <ChevronDown size={16} /> : <ChevronRight size={16} />}
          </button>
        ) : (
          <span className="rh-toggle" />
        )}
        <span className="rh-name">{role.name}</span>
        {!role.isSystem && <Badge tone="violet">Custom</Badge>}
        {!role.isActive && <Badge tone="red">Disabled</Badge>}
        <span className="rh-count" title="Active employees in this role">
          <Users size={13} /> {role.memberCount}
        </span>
        <button type="button" className="icon-btn rh-add" title={`Add a role under ${role.name}`} aria-label={`Add a role under ${role.name}`} onClick={(e) => (e.stopPropagation(), onAddChild(role))}>
          <Plus size={15} />
        </button>
      </div>
      {open && kids.length > 0 && <RoleBranch nodes={kids} tree={tree} selectedId={selectedId} onSelect={onSelect} onAddChild={onAddChild} />}
    </li>
  );
}

function RoleDetail({
  role,
  tree,
  employees,
  onEdit,
  onAddChild,
  onPermissions,
  onAssign,
  onDelete,
  onChanged,
}: {
  role: Role;
  tree: Tree;
  employees: Emp[];
  onEdit: () => void;
  onAddChild: () => void;
  onPermissions: () => void;
  onAssign: () => void;
  onDelete: () => void;
  onChanged: () => void;
}) {
  const above = tree.chain(role.id);
  const below = tree.children.get(role.id) ?? [];
  const members = employees.filter((e) => e.roleId === role.id && e.isActive);
  const isAdmin = role.code === "admin";
  return (
    <div className="card">
      <div className="card-head">
        <div>
          <h2>{role.name}</h2>
          <div className="cell-sub">{role.description || (role.isSystem ? "Built-in role" : "Custom role")}</div>
        </div>
        <div className="row-actions">
          <Button size="sm" icon={<Pencil size={14} />} onClick={onEdit}>
            Edit
          </Button>
          {!role.isSystem && <Button size="sm" variant="danger" icon={<Trash2 size={14} />} onClick={onDelete} aria-label="Delete role" title="Delete role" />}
        </div>
      </div>

      <div className="rh-chain" aria-label="Chain of command">
        {[...above].reverse().map((r) => (
          <span key={r.id} className="rh-chain-step">
            {r.name} <ChevronRight size={13} />
          </span>
        ))}
        <b>{role.name}</b>
        {below.length > 0 && (
          <span className="muted">
            {" "}
            <ChevronRight size={13} /> {below.map((r) => r.name).join(", ")}
          </span>
        )}
      </div>

      <div className="rh-actions">
        <Button size="sm" icon={<ShieldCheck size={14} />} onClick={onPermissions}>
          Permissions {isAdmin ? "(all)" : `(${role.permissions.length})`}
        </Button>
        <Button size="sm" icon={<Plus size={14} />} onClick={onAddChild}>
          Add role under {role.name}
        </Button>
        <Button size="sm" variant="primary" icon={<UserPlus size={14} />} onClick={onAssign}>
          Assign people
        </Button>
      </div>

      <h3 className="rh-sub">People in this role ({members.length})</h3>
      {!members.length ? (
        <p className="muted small">Nobody holds this role yet. Use Assign people.</p>
      ) : (
        <div className="table-wrap">
          <table className="table">
            <thead>
              <tr>
                <th>Employee</th>
                <th>Reports to</th>
              </tr>
            </thead>
            <tbody>
              {members.map((e) => (
                <tr key={e.id}>
                  <td>
                    <div className="cell-title">{e.name}</div>
                    <div className="cell-sub">
                      {e.employeeCode}
                      {e.designation ? ` · ${e.designation}` : ""}
                    </div>
                  </td>
                  <td>
                    <ReportsTo emp={e} tree={tree} employees={employees} onChanged={onChanged} />
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
      )}
    </div>
  );
}

/** Who this employee reports to: only people whose role is above theirs, nearest role first. */
function ReportsTo({ emp, tree, employees, onChanged }: { emp: Emp; tree: Tree; employees: Emp[]; onChanged: () => void }) {
  const { busy, run } = useAction();
  const above = tree.chain(emp.roleId);
  const current = employees.find((e) => e.id === emp.managerId);
  const fits = !current || above.some((r) => r.id === current.roleId);
  if (!above.length) return <span className="muted small">Top of the hierarchy</span>;
  return (
    <div className="rh-reports">
      <select
        value={emp.managerId ?? ""}
        disabled={busy}
        aria-label={`${emp.name} reports to`}
        onChange={(ev) => run(() => eco.setReportingLine(emp.id, ev.target.value || null).then(onChanged), "Reporting line updated")}
      >
        <option value="">— Nobody —</option>
        {current && !fits && <option value={current.id}>{current.name} (role not above)</option>}
        {above.map((r) => {
          const people = employees.filter((e) => e.isActive && e.roleId === r.id && e.id !== emp.id);
          return people.length ? (
            <optgroup key={r.id} label={r.name}>
              {people.map((p) => (
                <option key={p.id} value={p.id}>
                  {p.name}
                </option>
              ))}
            </optgroup>
          ) : null;
        })}
      </select>
      {!fits && (
        <span className="rh-warn" title="This manager's role is not above this employee's role. Pick someone from a higher role.">
          <AlertTriangle size={14} />
        </span>
      )}
    </div>
  );
}

/** The org chart: people under the person they report to, with their role and manager editable in place. */
function PeopleView({ tree, employees, onChanged }: { tree: Tree; employees: Emp[]; onChanged: () => void }) {
  const [search, setSearch] = useState("");
  const [showInactive, setShowInactive] = useState(false);
  const people = employees.filter((e) => showInactive || e.isActive);
  const ids = new Set(people.map((e) => e.id));
  const reports = new Map<string, Emp[]>();
  const roots: Emp[] = [];
  for (const e of people) {
    if (e.managerId && ids.has(e.managerId)) reports.set(e.managerId, [...(reports.get(e.managerId) ?? []), e]);
    else roots.push(e);
  }
  const rank = (e: Emp) => tree.chain(e.roleId).length;
  const order = (a: Emp, b: Emp) => rank(a) - rank(b) || a.name.localeCompare(b.name);
  roots.sort(order);
  for (const list of reports.values()) list.sort(order);
  const term = search.trim().toLowerCase();
  const matches = term ? people.filter((e) => [e.name, e.employeeCode, e.mobile, e.designation ?? ""].some((v) => v.toLowerCase().includes(term))) : [];
  const byId = new Map(employees.map((e) => [e.id, e]));
  const path = (e: Emp) => {
    const out: string[] = [];
    let m = e.managerId ? byId.get(e.managerId) : undefined;
    while (m && out.length < 50) {
      out.unshift(m.name);
      m = m.managerId ? byId.get(m.managerId) : undefined;
    }
    return out;
  };

  return (
    <div className="card">
      <div className="toolbar">
        <div className="filters">
          <div className="search">
            <Search size={16} />
            <input placeholder="Find a person…" value={search} onChange={(e) => setSearch(e.target.value)} />
          </div>
          <label className="check">
            <input type="checkbox" checked={showInactive} onChange={(e) => setShowInactive(e.target.checked)} /> Show deactivated
          </label>
        </div>
      </div>
      {!people.length ? (
        <Empty icon={<Network size={28} />} title="No employees yet">
          Add employees on the Employees page, then arrange them here.
        </Empty>
      ) : term ? (
        !matches.length ? (
          <p className="muted">Nobody matches.</p>
        ) : (
          <ul className="rh-people">
            {matches.map((e) => (
              <li key={e.id}>
                <PersonRow emp={e} tree={tree} employees={employees} onChanged={onChanged} extra={path(e).length ? <span className="cell-sub">Reports via {path(e).join(" › ")}</span> : null} />
              </li>
            ))}
          </ul>
        )
      ) : (
        <PeopleBranch nodes={roots} reports={reports} tree={tree} employees={employees} onChanged={onChanged} />
      )}
    </div>
  );
}

function PeopleBranch({ nodes, reports, tree, employees, onChanged }: { nodes: Emp[]; reports: Map<string, Emp[]>; tree: Tree; employees: Emp[]; onChanged: () => void }) {
  return (
    <ul className="rh-people rh-tree">
      {nodes.map((e) => (
        <PersonNode key={e.id} emp={e} reports={reports} tree={tree} employees={employees} onChanged={onChanged} />
      ))}
    </ul>
  );
}

function PersonNode({ emp, reports, tree, employees, onChanged }: { emp: Emp; reports: Map<string, Emp[]>; tree: Tree; employees: Emp[]; onChanged: () => void }) {
  const [open, setOpen] = useState(true);
  const kids = reports.get(emp.id) ?? [];
  return (
    <li>
      <PersonRow
        emp={emp}
        tree={tree}
        employees={employees}
        onChanged={onChanged}
        toggle={
          kids.length ? (
            <button type="button" className="icon-btn rh-toggle" onClick={() => setOpen((v) => !v)} aria-label={open ? "Collapse" : "Expand"}>
              {open ? <ChevronDown size={16} /> : <ChevronRight size={16} />}
            </button>
          ) : (
            <span className="rh-toggle" />
          )
        }
        extra={kids.length ? <span className="cell-sub">{kids.length} reporting</span> : null}
      />
      {open && kids.length > 0 && <PeopleBranch nodes={kids} reports={reports} tree={tree} employees={employees} onChanged={onChanged} />}
    </li>
  );
}

function PersonRow({ emp, tree, employees, onChanged, toggle, extra }: { emp: Emp; tree: Tree; employees: Emp[]; onChanged: () => void; toggle?: ReactNode; extra?: ReactNode }) {
  const { busy, run } = useAction();
  const staffRoles = [...tree.byId.values()].filter((r) => r.staff && r.isActive).sort((a, b) => tree.chain(a.id).length - tree.chain(b.id).length || a.name.localeCompare(b.name));
  return (
    <div className={`rh-person${emp.isActive ? "" : " inactive"}`}>
      {toggle}
      <div className="rh-person-name">
        <div className="cell-title">
          {emp.name} {!emp.isActive && <Badge tone="red">Deactivated</Badge>}
        </div>
        <div className="cell-sub">
          {emp.employeeCode}
          {emp.designation ? ` · ${emp.designation}` : ""}
        </div>
        {extra}
      </div>
      <label className="rh-field">
        <span>Role</span>
        <select
          value={emp.roleId ?? ""}
          disabled={busy || !emp.isActive}
          onChange={(ev) => ev.target.value && run(() => eco.assignRole(ev.target.value, [emp.id]).then(onChanged), `${emp.name}'s role changed. They sign in again to get the new access.`)}
        >
          {!emp.roleId && <option value="">— No role —</option>}
          {staffRoles.map((r) => (
            <option key={r.id} value={r.id}>
              {"  ".repeat(tree.chain(r.id).length)}
              {r.name}
            </option>
          ))}
        </select>
      </label>
      <label className="rh-field">
        <span>Reports to</span>
        <ReportsTo emp={emp} tree={tree} employees={employees} onChanged={onChanged} />
      </label>
    </div>
  );
}

function RoleForm({ role, parentId, tree, onClose, onSaved }: { role: Role | null; parentId: string | null; tree: Tree; onClose: () => void; onSaved: (id?: string) => void }) {
  const [name, setName] = useState(role?.name ?? "");
  const [description, setDescription] = useState(role?.description ?? "");
  const [parent, setParent] = useState(parentId ?? "");
  const [copyFrom, setCopyFrom] = useState("");
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const isAdmin = role?.code === "admin";
  // A role can go under any active staff role except itself and the roles below it.
  const blocked = role ? tree.subtree(role.id) : new Set<string>();
  const staff = [...tree.byId.values()].filter((r) => r.staff && r.isActive);
  const indent = (r: Role) => "  ".repeat(tree.chain(r.id).length);
  const ordered: Role[] = [];
  const walk = (list: Role[]) => list.forEach((r) => (ordered.push(r), walk(tree.children.get(r.id) ?? [])));
  walk(tree.roots);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    setError("");
    if (!name.trim()) return setError("Enter a role name.");
    await run(async () => {
      if (role) {
        await eco.updateRole(role.id, { name: name.trim(), description: description.trim(), ...(isAdmin || !role.staff ? {} : { parentRoleId: parent || null }) });
        onSaved(role.id);
      } else {
        const created = await eco.createRole({ name: name.trim(), ...(description.trim() ? { description: description.trim() } : {}), parentRoleId: parent || null, ...(copyFrom ? { copyFromRoleId: copyFrom } : {}) });
        onSaved(created.id);
      }
    }, role ? "Role updated" : "Role added");
  };

  return (
    <Modal
      title={role ? `Edit ${role.name}` : "Add role"}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="role-form" busy={busy}>
            {role ? "Save" : "Add role"}
          </Button>
        </>
      }
    >
      <form id="role-form" className="form" onSubmit={submit}>
        <Field label="Role name" required hint="e.g. Team Lead, Area Manager, Branch Head">
          {(id) => <input id={id} required maxLength={60} value={name} onChange={(e) => setName(e.target.value)} autoFocus />}
        </Field>
        <Field label="Description">
          {(id) => <textarea id={id} rows={2} maxLength={300} value={description} onChange={(e) => setDescription(e.target.value)} />}
        </Field>
        {isAdmin ? (
          <p className="muted small">Admin is the top of the hierarchy and reports to nobody.</p>
        ) : role && !role.staff ? null : (
          <Field label="Reports to (role above)" hint="Everyone in this role will report to someone in the role you pick.">
            {(id) => (
              <select id={id} value={parent} onChange={(e) => setParent(e.target.value)}>
                <option value="">— Nobody (top level) —</option>
                {ordered
                  .filter((r) => staff.includes(r) && !blocked.has(r.id))
                  .map((r) => (
                    <option key={r.id} value={r.id}>
                      {indent(r)}
                      {r.name}
                    </option>
                  ))}
              </select>
            )}
          </Field>
        )}
        {!role && (
          <Field label="Start with the permissions of" hint="You can change the permissions after adding the role.">
            {(id) => (
              <select id={id} value={copyFrom} onChange={(e) => setCopyFrom(e.target.value)}>
                <option value="">Basic (attendance, leave, expenses)</option>
                {ordered
                  .filter((r) => r.code !== "admin")
                  .map((r) => (
                    <option key={r.id} value={r.id}>
                      {r.name}
                    </option>
                  ))}
              </select>
            )}
          </Field>
        )}
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

function PermissionsForm({ role, catalogue, onClose, onSaved }: { role: Role; catalogue: Record<string, string>; onClose: () => void; onSaved: () => void }) {
  const [picked, setPicked] = useState(new Set(role.permissions));
  const { busy, run } = useAction();
  const readOnly = role.code === "admin";
  const groups = useMemo(() => {
    const out = new Map<string, string[]>();
    for (const code of Object.keys(catalogue)) {
      const g = code.split(".")[0];
      out.set(g, [...(out.get(g) ?? []), code]);
    }
    return [...out.entries()];
  }, [catalogue]);
  const toggle = (code: string, on: boolean) =>
    setPicked((s) => {
      const next = new Set(s);
      if (on) next.add(code);
      else next.delete(code);
      return next;
    });
  return (
    <Modal
      title={`Permissions: ${role.name}`}
      onClose={onClose}
      wide
      footer={
        <>
          <Button onClick={onClose}>{readOnly ? "Close" : "Cancel"}</Button>
          {!readOnly && (
            <Button variant="primary" busy={busy} onClick={() => run(() => eco.setRolePermissions(role.id, [...picked]).then(onSaved), "Permissions saved")}>
              Save ({picked.size})
            </Button>
          )}
        </>
      }
    >
      {readOnly ? (
        <p className="muted">The Admin role always has every permission.</p>
      ) : (
        <div className="rh-perms">
          {groups.map(([group, codes]) => (
            <fieldset key={group}>
              <legend>{group.replace(/_/g, " ")}</legend>
              {codes.map((c) => (
                <label key={c} className="check">
                  <input type="checkbox" checked={picked.has(c)} onChange={(e) => toggle(c, e.target.checked)} />
                  {catalogue[c]}
                </label>
              ))}
            </fieldset>
          ))}
        </div>
      )}
    </Modal>
  );
}

function AssignForm({ role, tree, employees, onClose, onSaved }: { role: Role; tree: Tree; employees: Emp[]; onClose: () => void; onSaved: () => void }) {
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [search, setSearch] = useState("");
  const { busy, run } = useAction();
  const term = search.trim().toLowerCase();
  const candidates = employees.filter((e) => e.isActive && e.roleId !== role.id && (!term || [e.name, e.employeeCode, e.mobile].some((v) => v.toLowerCase().includes(term))));
  return (
    <Modal
      title={`Assign people to ${role.name}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" busy={busy} disabled={!picked.size} onClick={() => run(() => eco.assignRole(role.id, [...picked]).then(onSaved), `${picked.size} ${picked.size === 1 ? "person" : "people"} moved to ${role.name}`)}>
            Assign {picked.size || ""}
          </Button>
        </>
      }
    >
      <div className="form">
        <div className="search">
          <Search size={16} />
          <input placeholder="Name, code, mobile…" value={search} onChange={(e) => setSearch(e.target.value)} autoFocus />
        </div>
        <p className="muted small">Their access changes to this role&apos;s permissions and they sign in again. Set who they report to afterwards.</p>
        {!candidates.length ? (
          <p className="muted">No other active employees{term ? " match" : ""}.</p>
        ) : (
          <ul className="rh-pick">
            {candidates.map((e) => (
              <li key={e.id}>
                <label className="check">
                  <input
                    type="checkbox"
                    checked={picked.has(e.id)}
                    onChange={(ev) =>
                      setPicked((s) => {
                        const next = new Set(s);
                        if (ev.target.checked) next.add(e.id);
                        else next.delete(e.id);
                        return next;
                      })
                    }
                  />
                  <span>
                    <span className="cell-title">{e.name}</span>
                    <span className="cell-sub"> · {e.roleId ? (tree.byId.get(e.roleId)?.name ?? "—") : "No role"}</span>
                  </span>
                </label>
              </li>
            ))}
          </ul>
        )}
      </div>
    </Modal>
  );
}

function DeleteRole({ role, parent, onClose, onDeleted }: { role: Role; parent?: Role; onClose: () => void; onDeleted: () => void }) {
  const { busy, run } = useAction();
  return (
    <Modal
      title={`Delete ${role.name}?`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="danger" busy={busy} onClick={() => run(() => eco.deleteRole(role.id).then(onDeleted), "Role deleted")}>
            Delete
          </Button>
        </>
      }
    >
      <p className="confirm-text">
        {role.memberCount > 0
          ? `${role.memberCount} employee(s) still hold this role. Move them to another role first.`
          : `Roles under ${role.name} move up to ${parent ? parent.name : "the top level"}.`}
      </p>
    </Modal>
  );
}
