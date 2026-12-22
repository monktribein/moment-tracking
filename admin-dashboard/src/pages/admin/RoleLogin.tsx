import { useState, type FormEvent } from "react";
import { AlertTriangle, RefreshCw } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { AccessPicker } from "../../eco/AccessPicker";
import { isCustomRole } from "../../eco/access";
import { useAction } from "../../eco/ui";
import { Button, ErrorBox, Field, Modal, errorText, useFeedback } from "../../components/ui";
import { STAFF_PASSWORD_HINT, generateStaffPassword, staffPasswordOk } from "../../format";
import type { Emp, Role, Tree } from "./RolesHierarchy";

export interface LoginValues {
  name: string;
  mobile: string;
  email: string;
  password: string;
  managerId: string;
  designation: string;
  department: string;
  joiningDate: string;
}

/** What to hand to the new person; the password is not shown again. */
export interface Credentials {
  name: string;
  role: string;
  mobile: string;
  email: string;
  password: string;
}

export const emptyLogin = (): LoginValues => ({ name: "", mobile: "", email: "", password: generateStaffPassword(), managerId: "", designation: "", department: "", joiningDate: "" });

const tenDigits = (mobile: string) => mobile.replace(/\D/g, "").slice(-10);

export function loginProblem(f: LoginValues): string {
  if (!f.name.trim()) return "Enter the person's name.";
  if (!/^[6-9]\d{9}$/.test(tenDigits(f.mobile))) return "Enter a valid 10-digit mobile number.";
  if (f.email.trim() && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(f.email.trim())) return "Enter a valid email.";
  if (!staffPasswordOk(f.password)) return `Password: ${STAFF_PASSWORD_HINT}`;
  return "";
}

/** Creates the account with this role and returns what to hand over. */
export async function createLogin(f: LoginValues, role: { code: string; name: string }): Promise<Credentials> {
  const optional = Object.fromEntries((["email", "managerId", "designation", "department", "joiningDate"] as const).map((k) => [k, f[k].trim()]).filter(([, v]) => v));
  const mobile = tenDigits(f.mobile);
  await eco.createEmployee({ name: f.name.trim(), mobile, password: f.password, roleCode: role.code, ...optional } as Row);
  return { name: f.name.trim(), role: role.name, mobile, email: f.email.trim(), password: f.password };
}

/** The person's details and sign-in. `above` = the roles over theirs, nearest first: who they can report to. */
export function LoginFields({ value: f, onChange, above, employees }: { value: LoginValues; onChange: (f: LoginValues) => void; above: Role[]; employees: Emp[] }) {
  const set = (k: keyof LoginValues, v: string) => onChange({ ...f, [k]: v });
  const managers = above.map((r) => ({ role: r, people: employees.filter((e) => e.isActive && e.roleId === r.id) })).filter((g) => g.people.length);
  return (
    <div className="grid-2">
      <Field label="Full name" required>
        {(id) => <input id={id} maxLength={120} value={f.name} onChange={(e) => set("name", e.target.value)} />}
      </Field>
      <Field label="Mobile number (login ID)" required hint="They sign in with this number.">
        {(id) => <input id={id} inputMode="numeric" autoComplete="off" maxLength={15} value={f.mobile} onChange={(e) => set("mobile", e.target.value)} />}
      </Field>
      <Field label="Email" hint="Optional. Also works as the login ID.">
        {(id) => <input id={id} type="email" autoComplete="off" maxLength={120} value={f.email} onChange={(e) => set("email", e.target.value)} />}
      </Field>
      <Field label="Password" required hint={STAFF_PASSWORD_HINT}>
        {(id) => (
          <div className="rh-password">
            <input id={id} autoComplete="off" maxLength={6} value={f.password} onChange={(e) => set("password", e.target.value)} />
            <Button size="sm" icon={<RefreshCw size={14} />} onClick={() => set("password", generateStaffPassword())}>
              New
            </Button>
          </div>
        )}
      </Field>
      <Field label="Reports to" hint={managers.length ? "People in the roles above." : "Nobody holds a role above this one yet."}>
        {(id) => (
          <select id={id} value={f.managerId} onChange={(e) => set("managerId", e.target.value)}>
            <option value="">— Nobody —</option>
            {managers.map((g) => (
              <optgroup key={g.role.id} label={g.role.name}>
                {g.people.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name}
                  </option>
                ))}
              </optgroup>
            ))}
          </select>
        )}
      </Field>
      <Field label="Designation">
        {(id) => <input id={id} maxLength={80} value={f.designation} onChange={(e) => set("designation", e.target.value)} />}
      </Field>
      <Field label="Department">
        {(id) => <input id={id} maxLength={80} value={f.department} onChange={(e) => set("department", e.target.value)} />}
      </Field>
      <Field label="Joining date">
        {(id) => <input id={id} type="date" value={f.joiningDate} onChange={(e) => set("joiningDate", e.target.value)} />}
      </Field>
    </div>
  );
}

/** A new login for a role that exists: pick the role, fill in the person, check what the role may open. */
export function UserForm({
  role: initial,
  tree,
  employees,
  catalogue,
  onClose,
  onSaved,
}: {
  role: Role | null;
  tree: Tree;
  employees: Emp[];
  catalogue: Record<string, string>;
  onClose: () => void;
  onSaved: (made: Credentials, roleId: string) => void;
}) {
  const [roleId, setRoleId] = useState(initial?.id ?? "");
  const [f, setF] = useState(emptyLogin);
  const [access, setAccess] = useState<string[]>(initial?.permissions ?? []);
  const [error, setError] = useState("");
  const { busy, run } = useAction();
  const { toast } = useFeedback();
  const role = tree.byId.get(roleId);
  const isAdmin = role?.code === "admin";
  const changed = !!role && !isAdmin && (access.length !== role.permissions.length || access.some((c) => !role.permissions.includes(c)));

  const pick = (id: string) => {
    setRoleId(id);
    setAccess(tree.byId.get(id)?.permissions ?? []);
    setF((x) => ({ ...x, managerId: "" })); // who they can report to depends on the role
  };

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const problem = role ? loginProblem(f) : "Choose a role.";
    setError(problem);
    if (problem || !role) return;
    await run(async () => {
      const made = await createLogin(f, role);
      // The account exists from here on: a failure below must not look like a failed account.
      if (changed) await eco.setRolePermissions(role.id, access).catch((err: unknown) => toast(`The access of ${role.name} was not changed: ${errorText(err)}`, "error"));
      onSaved(made, role.id);
    }, "Login created");
  };

  return (
    <Modal
      title="Add user"
      onClose={onClose}
      wide
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" type="submit" form="user-form" busy={busy}>
            Create login
          </Button>
        </>
      }
    >
      <form id="user-form" className="form" onSubmit={submit} noValidate>
        <Field label="Role" required>
          {(id) => (
            <select id={id} value={roleId} onChange={(e) => pick(e.target.value)}>
              <option value="">Choose a role…</option>
              {tree.ordered
                .filter((r) => r.isActive)
                .map((r) => (
                  <option key={r.id} value={r.id}>
                    {"\u00a0\u00a0".repeat(tree.chain(r.id).length)}
                    {r.name}
                  </option>
                ))}
            </select>
          )}
        </Field>
        <h3 className="form-section">Login and details</h3>
        <LoginFields value={f} onChange={setF} above={role ? tree.chain(role.id) : []} employees={employees} />
        <h3 className="form-section">Module access</h3>
        {!role ? (
          <p className="muted small">Choose a role to see what it can open.</p>
        ) : isAdmin ? (
          <p className="muted small">Admin opens everything.</p>
        ) : (
          <>
            {changed && role.memberCount > 0 && (
              <p className="rh-note">
                <AlertTriangle size={15} />
                <span>
                  Access belongs to the role, so this also changes it for the {role.memberCount} {role.memberCount === 1 ? "person" : "people"} already in {role.name}. To give only this person different access, add a new role.
                </span>
              </p>
            )}
            <AccessPicker value={access} onChange={setAccess} catalogue={catalogue} custom={isCustomRole(role.code)} held={role.permissions} />
          </>
        )}
        {error && <ErrorBox error={error} />}
      </form>
    </Modal>
  );
}

export function CredentialsModal({ value: c, onClose }: { value: Credentials; onClose: () => void }) {
  const { toast } = useFeedback();
  const link = window.location.origin;
  const rows: [string, string][] = [["Role", c.role], ["Sign in at", link], ["Login ID", c.mobile], ...(c.email ? [["Or email", c.email] as [string, string]] : []), ["Password", c.password]];
  const text = [c.name, ...rows.map(([k, v]) => `${k}: ${v}`)].join("\n");
  return (
    <Modal
      title="Login created"
      onClose={onClose}
      footer={
        <>
          <Button onClick={() => navigator.clipboard?.writeText(text).then(() => toast("Copied"))}>Copy all</Button>
          <Button variant="primary" onClick={onClose}>
            Done
          </Button>
        </>
      }
    >
      <p>
        Give these to <b>{c.name}</b>. The password is not shown again; they can change it after signing in.
      </p>
      <div className="credentials">
        {rows.map(([k, v]) => (
          <div key={k}>
            <span className="muted">{k}</span>
            <strong>{v}</strong>
          </div>
        ))}
      </div>
    </Modal>
  );
}
