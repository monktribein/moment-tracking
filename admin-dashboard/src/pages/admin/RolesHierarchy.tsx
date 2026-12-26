import { useMemo, useState, type FormEvent, type ReactNode } from "react";
import { AlertTriangle, ChevronDown, ChevronRight, GitBranch, Network, Pencil, Plus, SearchX, ShieldCheck, Trash2, UserPlus, Users } from "lucide-react";
import { AccessPicker } from "../../eco/AccessPicker";
import { isCustomRole } from "../../eco/access";
import { BASIC_ACCESS, forCustomRole } from "../../eco/accessGroups";
import { eco } from "../../eco/api";
import { useAction } from "../../eco/ui";
import { Kpi } from "../../eco/widgets";
import { DashboardSkeleton } from "../../components/Skeleton";
import { Badge, Button, Empty, ErrorBox, Field, Modal, PageHeader, SearchBox, Tabs } from "../../components/ui";
import { useAsync } from "../../hooks";
import { CredentialsModal, LoginFields, UserForm, createLogin, emptyLogin, loginProblem, type Credentials } from "./RoleLogin";

export interface Role {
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

export interface Emp {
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
  /** Every staff role, each followed by the roles under it. */
  const ordered: Role[] = [];
  const visit = (list: Role[]) => list.forEach((x) => (ordered.push(x), visit(children.get(x.id) ?? [])));
  visit(roots);
  return { byId, roots, children, chain, subtree, ordered, external: roles.filter((r) => !r.staff) };
}
export type Tree = ReturnType<typeof buildTree>;

/** Shows a person's new role or manager at once, and saves it with `work`. */
type SavePerson = (id: string, change: Partial<Emp>, work: () => Promise<unknown>) => Promise<unknown>;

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
  const [addingUser, setAddingUser] = useState<{ role: Role | null } | null>(null);
  const [credentials, setCredentials] = useState<Credentials | null>(null);

  const roles = (data.data?.roles ?? []) as Role[];
  const employees = (data.data?.employees ?? []) as Emp[];
  const tree = useMemo(() => buildTree(roles), [roles]);
  const selected = (selectedId && tree.byId.get(selectedId)) || tree.roots[0] || null;
  const catalogue = data.data?.catalogue ?? {};
  const reload = () => data.reload(true);
  const savePerson: SavePerson = (id, change, work) => data.optimistic((d) => ({ ...d, employees: d.employees.map((e) => (e.id === id ? { ...e, ...change } : e)) }), work);

  if (data.error) return <ErrorBox error={data.error} onRetry={() => data.reload()} />;
  if (!data.data) return <DashboardSkeleton heading tabs panels={2} panelGrid="rh-layout" panelHeight={568} />;

  const active = employees.filter((e) => e.isActive);
  const noManager = active.filter((e) => !e.managerId && tree.chain(e.roleId).length > 0).length;
  const depth = (r: Role): number => tree.chain(r.id).length + 1;
  const levels = Math.max(0, ...roles.filter((r) => r.staff).map(depth));

  return (
    <>
      <PageHeader
        title="Roles & hierarchy"
        subtitle="Build your chain of command: add a role under another, tick the modules it can open, and create its login."
        actions={
          <>
            <Button icon={<UserPlus size={16} />} onClick={() => setAddingUser({ role: null })}>
              Add user
            </Button>
            <Button variant="primary" icon={<Plus size={16} />} onClick={() => setEditing({ role: null, parentId: tree.roots.find((r) => r.code === "admin")?.id ?? null })}>
              Add role
            </Button>
          </>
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
              onAddUser={() => setAddingUser({ role: selected })}
              onDelete={() => setDeleting(selected)}
              onSave={savePerson}
            />
          )}
        </div>
      ) : (
        <PeopleView tree={tree} employees={employees} onSave={savePerson} />
      )}

      {editing && (
        <RoleForm
          role={editing.role}
          parentId={editing.parentId}
          tree={tree}
          employees={employees}
          catalogue={catalogue}
          onClose={() => setEditing(null)}
          onSaved={(id, made) => {
            setEditing(null);
            if (id) setSelectedId(id);
            if (made) setCredentials(made);
            reload();
          }}
        />
      )}
      {permsOf && <PermissionsForm role={permsOf} catalogue={catalogue} onClose={() => setPermsOf(null)} onSaved={() => (setPermsOf(null), reload())} />}
      {addingUser && (
        <UserForm
          role={addingUser.role}
          tree={tree}
          employees={employees}
          catalogue={catalogue}
          onClose={() => setAddingUser(null)}
          onSaved={(made, roleId) => {
            setAddingUser(null);
            setSelectedId(roleId);
            setCredentials(made);
            reload();
          }}
        />
      )}
      {credentials && <CredentialsModal value={credentials} onClose={() => setCredentials(null)} />}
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
  onAddUser,
  onDelete,
  onSave,
}: {
  role: Role;
  tree: Tree;
  employees: Emp[];
  onEdit: () => void;
  onAddChild: () => void;
  onPermissions: () => void;
  onAssign: () => void;
  onAddUser: () => void;
  onDelete: () => void;
  onSave: SavePerson;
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
          Module access {isAdmin ? "(all)" : `(${role.permissions.length})`}
        </Button>
        <Button size="sm" icon={<Plus size={14} />} onClick={onAddChild}>
          Add role under {role.name}
        </Button>
        <Button size="sm" icon={<Users size={14} />} onClick={onAssign}>
          Assign people
        </Button>
        <Button size="sm" variant="primary" icon={<UserPlus size={14} />} onClick={onAddUser}>
          Add user
        </Button>
      </div>

      <h3 className="rh-sub">People in this role ({members.length})</h3>
      {!members.length ? (
        <p className="muted small">Nobody holds this role yet. Use Add user for a new login, or Assign people for someone already here.</p>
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
                    <ReportsTo emp={e} tree={tree} employees={employees} onSave={onSave} />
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
function ReportsTo({ emp, tree, employees, onSave }: { emp: Emp; tree: Tree; employees: Emp[]; onSave: SavePerson }) {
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
        onChange={(ev) => {
          const managerId = ev.target.value || null;
          run(() => onSave(emp.id, { managerId }, () => eco.setReportingLine(emp.id, managerId)), "Reporting line updated");
        }}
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
function PeopleView({ tree, employees, onSave }: { tree: Tree; employees: Emp[]; onSave: SavePerson }) {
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
  const term = search.toLowerCase();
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
          <SearchBox placeholder="Find a person…" value={search} onSearch={setSearch} />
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
          <Empty icon={<SearchX size={28} />} title="Nobody matches">Try another name, code or mobile number.</Empty>
        ) : (
          <ul className="rh-people">
            {matches.map((e) => (
              <li key={e.id}>
                <PersonRow emp={e} tree={tree} employees={employees} onSave={onSave} extra={path(e).length ? <span className="cell-sub">Reports via {path(e).join(" › ")}</span> : null} />
              </li>
            ))}
          </ul>
        )
      ) : (
        <PeopleBranch nodes={roots} reports={reports} tree={tree} employees={employees} onSave={onSave} />
      )}
    </div>
  );
}

function PeopleBranch({ nodes, reports, tree, employees, onSave }: { nodes: Emp[]; reports: Map<string, Emp[]>; tree: Tree; employees: Emp[]; onSave: SavePerson }) {
  return (
    <ul className="rh-people rh-tree">
      {nodes.map((e) => (
        <PersonNode key={e.id} emp={e} reports={reports} tree={tree} employees={employees} onSave={onSave} />
      ))}
    </ul>
  );
}

function PersonNode({ emp, reports, tree, employees, onSave }: { emp: Emp; reports: Map<string, Emp[]>; tree: Tree; employees: Emp[]; onSave: SavePerson }) {
  const [open, setOpen] = useState(true);
  const kids = reports.get(emp.id) ?? [];
  return (
    <li>
      <PersonRow
        emp={emp}
        tree={tree}
        employees={employees}
        onSave={onSave}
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
      {open && kids.length > 0 && <PeopleBranch nodes={kids} reports={reports} tree={tree} employees={employees} onSave={onSave} />}
    </li>
  );
}

function PersonRow({ emp, tree, employees, onSave, toggle, extra }: { emp: Emp; tree: Tree; employees: Emp[]; onSave: SavePerson; toggle?: ReactNode; extra?: ReactNode }) {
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
          onChange={(ev) => {
            const roleId = ev.target.value;
            if (roleId) run(() => onSave(emp.id, { roleId }, () => eco.assignRole(roleId, [emp.id])), `${emp.name}'s role changed. They sign in again to get the new access.`);
          }}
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
        <ReportsTo emp={emp} tree={tree} employees={employees} onSave={onSave} />
      </label>
    </div>
  );
}

/**
 * Edits a role, or adds one in a single step: the role and its place, the modules it can open, and
 * (unless unticked) the first login with it.
 */
function RoleForm({
  role,
  parentId,
  tree,
  employees,
  catalogue,
  onClose,
  onSaved,
}: {
  role: Role | null;
  parentId: string | null;
  tree: Tree;
  employees: Emp[];
  catalogue: Record<string, string>;
  onClose: () => void;
  onSaved: (id?: string, made?: Credentials) => void;
}) {
  const [name, setName] = useState(role?.name ?? "");
  const [description, setDescription] = useState(role?.description ?? "");
  const [parent, setParent] = useState(parentId ?? "");
  const [copyFrom, setCopyFrom] = useState("");
  const [startAccess, setStartAccess] = useState<string[]>(BASIC_ACCESS);
  const [access, setAccess] = useState<string[]>(BASIC_ACCESS);
  const [withLogin, setWithLogin] = useState(true);
  const [login, setLogin] = useState(emptyLogin);
  /** The role is saved but its login was refused (e.g. the mobile number is taken): only the login is tried again. */
  const [added, setAdded] = useState<{ id: string; code: string; name: string } | null>(null);
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const isAdmin = role?.code === "admin";
  // A role can go under any active staff role except itself and the roles below it.
  const blocked = role ? tree.subtree(role.id) : new Set<string>();
  const indent = (r: Role) => "\u00a0\u00a0".repeat(tree.chain(r.id).length);
  const parentRole = tree.byId.get(parent);
  const above = parentRole ? [parentRole, ...tree.chain(parentRole.id)] : [];

  const startFrom = (id: string) => {
    const source = tree.byId.get(id);
    const codes = source ? forCustomRole(source.permissions) : BASIC_ACCESS;
    setCopyFrom(id);
    setStartAccess(codes);
    setAccess(codes);
  };

  const moveUnder = (id: string) => {
    setParent(id);
    setLogin((x) => ({ ...x, managerId: "" })); // who they can report to depends on the roles above
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const problem = !name.trim() ? "Enter a role name." : !role && withLogin ? loginProblem(login) : "";
    setError(problem);
    if (problem) return;
    await run(async () => {
      if (role) {
        await eco.updateRole(role.id, { name: name.trim(), description: description.trim(), ...(isAdmin || !role.staff ? {} : { parentRoleId: parent || null }) });
        onSaved(role.id);
        return;
      }
      let target = added;
      if (!target) {
        const r = await eco.createRole({ name: name.trim(), ...(description.trim() ? { description: description.trim() } : {}), parentRoleId: parent || null, permissions: access });
        target = { id: r.id, code: r.code, name: r.name };
        if (withLogin) setAdded(target);
      }
      onSaved(target.id, withLogin ? await createLogin(login, target) : undefined);
    }, role ? "Role updated" : withLogin ? "Role and login created" : "Role added");
  };

  const close = () => (added ? onSaved(added.id) : onClose());

  return (
    <Modal
      title={role ? `Edit ${role.name}` : parentRole ? `Add role under ${parentRole.name}` : "Add role"}
      onClose={close}
      wide={!role}
      footer={
        <>
          <Button onClick={close}>{added ? "Close without a login" : "Cancel"}</Button>
          <Button variant="primary" type="submit" form="role-form" busy={busy}>
            {role ? "Save" : added ? "Create login" : withLogin ? "Add role and login" : "Add role"}
          </Button>
        </>
      }
    >
      <form id="role-form" className="form" onSubmit={submit} noValidate>
        {added ? (
          <p className="rh-note">
            <AlertTriangle size={15} />
            <span>The role {added.name} is saved, but its login is not. Correct the details below and try again.</span>
          </p>
        ) : (
          <>
            {!role && <h3 className="form-section">1. Role</h3>}
            <Field label="Role name" required hint="e.g. Team Lead, Area Manager, HR Assistant">
              {(id) => <input id={id} maxLength={60} value={name} onChange={(e) => setName(e.target.value)} autoFocus />}
            </Field>
            {isAdmin ? (
              <p className="muted small">Admin is the top of the hierarchy and reports to nobody.</p>
            ) : role && !role.staff ? null : (
              <Field label="Under (role above)" hint="Everyone in this role will report to someone in the role you pick.">
                {(id) => (
                  <select id={id} value={parent} onChange={(e) => moveUnder(e.target.value)}>
                    <option value="">— Nobody (top level) —</option>
                    {tree.ordered
                      .filter((r) => r.isActive && !blocked.has(r.id))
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
            <Field label="Description">
              {(id) => <textarea id={id} rows={2} maxLength={300} value={description} onChange={(e) => setDescription(e.target.value)} />}
            </Field>
          </>
        )}
        {!role && !added && (
          <>
            <h3 className="form-section">2. Module access</h3>
            <Field label="Start from" hint="Ticks the boxes below; change them as you like.">
              {(id) => (
                <select id={id} value={copyFrom} onChange={(e) => startFrom(e.target.value)}>
                  <option value="">Basic only (attendance, leave, expenses)</option>
                  {tree.ordered
                    .filter((r) => r.code !== "admin")
                    .map((r) => (
                      <option key={r.id} value={r.id}>
                        Same as {r.name}
                      </option>
                    ))}
                </select>
              )}
            </Field>
            <AccessPicker value={access} onChange={setAccess} catalogue={catalogue} custom held={startAccess} />
          </>
        )}
        {!role && (
          <>
            <h3 className="form-section">{added ? "Login" : "3. Login"}</h3>
            {!added && (
              <label className="check">
                <input type="checkbox" checked={withLogin} onChange={(e) => setWithLogin(e.target.checked)} /> Create a login for this role now
              </label>
            )}
            {withLogin && <LoginFields value={login} onChange={setLogin} above={above} employees={employees} />}
          </>
        )}
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

function PermissionsForm({ role, catalogue, onClose, onSaved }: { role: Role; catalogue: Record<string, string>; onClose: () => void; onSaved: () => void }) {
  const [picked, setPicked] = useState(role.permissions);
  const { busy, run } = useAction();
  const readOnly = role.code === "admin";
  return (
    <Modal
      title={`Module access: ${role.name}`}
      onClose={onClose}
      wide
      footer={
        <>
          <Button onClick={onClose}>{readOnly ? "Close" : "Cancel"}</Button>
          {!readOnly && (
            <Button variant="primary" busy={busy} onClick={() => run(() => eco.setRolePermissions(role.id, picked).then(onSaved), "Access saved")}>
              Save
            </Button>
          )}
        </>
      }
    >
      {readOnly ? (
        <p className="muted">The Admin role always opens everything.</p>
      ) : (
        <>
          <p className="muted small">Applies to everyone in this role ({role.memberCount}), from their next page load.</p>
          <AccessPicker value={picked} onChange={setPicked} catalogue={catalogue} custom={isCustomRole(role.code)} held={role.permissions} />
        </>
      )}
    </Modal>
  );
}

function AssignForm({ role, tree, employees, onClose, onSaved }: { role: Role; tree: Tree; employees: Emp[]; onClose: () => void; onSaved: () => void }) {
  const [picked, setPicked] = useState<Set<string>>(new Set());
  const [search, setSearch] = useState("");
  const { busy, run } = useAction();
  const term = search.toLowerCase();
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
        <SearchBox placeholder="Name, code, mobile…" value={search} onSearch={setSearch} autoFocus />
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
