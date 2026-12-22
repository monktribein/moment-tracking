import { useMemo } from "react";
import { accessGroups, toggleAccess } from "./accessGroups";
import { useViewer } from "./viewer";

/** Checkboxes for what a role may open: one per module (all of it), and one for each thing inside. */
export function AccessPicker({
  value,
  onChange,
  catalogue,
  custom,
  held,
}: {
  value: string[];
  onChange: (codes: string[]) => void;
  catalogue: Record<string, string>;
  /** A role the Super Admin added (permissions that only work for built-in roles are left out). */
  custom: boolean;
  /** What the role holds already; kept in view even if its module is off. */
  held: string[];
}) {
  const { modules } = useViewer();
  const groups = useMemo(() => accessGroups(catalogue, modules, held, custom), [catalogue, modules, held, custom]);
  return (
    <div className="rh-perms">
      {groups.map((g) => {
        const on = g.codes.filter((c) => value.includes(c)).length;
        return (
          <fieldset key={g.key} className={on ? "on" : ""}>
            <label className="check rh-module">
              <input
                type="checkbox"
                checked={on === g.codes.length}
                ref={(el) => {
                  if (el) el.indeterminate = on > 0 && on < g.codes.length;
                }}
                onChange={(e) => onChange(toggleAccess(value, g.codes, e.target.checked))}
              />
              <span>
                <b>{g.label}</b>
                <span className="cell-sub">{g.hint}</span>
              </span>
            </label>
            {g.codes.map((c) => (
              <label key={c} className="check">
                <input type="checkbox" checked={value.includes(c)} onChange={(e) => onChange(toggleAccess(value, [c], e.target.checked))} />
                {catalogue[c]}
              </label>
            ))}
          </fieldset>
        );
      })}
    </div>
  );
}
