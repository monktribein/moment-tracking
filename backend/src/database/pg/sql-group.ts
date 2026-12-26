import { decodeForKind } from "./codec";
import { PG_TYPES, type ColumnDef, type ScalarKind } from "./registry";
import { qi, scalarParam, type SqlParams } from "./sql-filter";

type Doc = Record<string, any>;

export interface SqlGroup {
  select: string;
  /** null: one group over every row. */
  groupBy: string | null;
  /** Fields the result depends on. None of them may be held in _extra. */
  fields: string[];
  toDoc(row: Doc): Doc;
}

const isScalar = (col: ColumnDef | undefined): col is ColumnDef => Boolean(col && col.kind !== "json" && !col.kind.endsWith("[]"));

/** The column behind "$field", when it is a plain (not nested, not list) one. */
export function groupColumn(ref: unknown, columns: Map<string, ColumnDef>): ColumnDef | null {
  const col = typeof ref === "string" && ref.startsWith("$") ? columns.get(ref.slice(1)) : undefined;
  return isScalar(col) ? col : null;
}

/** `{$eq: ["$field", value]}` or `{$gte: ["$field", value]}` as SQL. Also `$eq` one level inside a jsonb column. */
function condition(expr: unknown, columns: Map<string, ColumnDef>, params: SqlParams, fields: Set<string>): string | null {
  const entries = expr && typeof expr === "object" ? Object.entries(expr) : [];
  if (entries.length !== 1) return null;
  const [op, args] = entries[0] as [string, unknown];
  const sign = op === "$eq" ? "=" : op === "$gte" ? ">=" : null;
  if (!sign || !Array.isArray(args) || args.length !== 2) return null;
  const [ref, value] = args as unknown[];
  if (typeof value === "string" && value.startsWith("$")) return null; // another field, not a value

  const col = groupColumn(ref, columns);
  if (col) {
    const param = scalarParam(col.kind as ScalarKind, value);
    if (param === undefined) return null;
    fields.add(col.field);
    return `${qi(col.column)} ${sign} ${params.add(param, PG_TYPES[col.kind])}`;
  }
  const [, outer, inner] = /^\$(\w+)\.(\w+)$/.exec(String(ref)) ?? [];
  const json = outer ? columns.get(outer) : undefined;
  if (json?.kind !== "json" || sign !== "=" || !["string", "number", "boolean"].includes(typeof value)) return null;
  fields.add(json.field);
  return `(${qi(json.column)} -> ${params.add(inner, "text")}) = ${params.add(JSON.stringify(value), "jsonb")}`;
}

/**
 * A MongoDB `$group` as SQL when it only counts rows, counts rows that meet a condition, adds up a
 * number, or takes the smallest or largest value, per value of one column or over everything.
 * Returns null for anything else, which is then grouped in JavaScript.
 */
export function groupToSql(spec: Doc, columns: Map<string, ColumnDef>, params: SqlParams): SqlGroup | null {
  const fields = new Set<string>();
  const key = spec._id === null ? null : groupColumn(spec._id, columns);
  if (key) fields.add(key.field);
  else if (spec._id !== null) return null;

  const select: string[] = key ? [`${qi(key.column)} AS g`] : [];
  const readers: [name: string, read: (row: Doc) => unknown][] = [];
  for (const [name, accumulator] of Object.entries(spec)) {
    if (name === "_id") continue;
    const entries = Object.entries((accumulator ?? {}) as Doc);
    if (entries.length !== 1) return null;
    const [op, arg] = entries[0];
    const alias = `v${readers.length}`;
    if (op === "$sum" && arg === 1) {
      select.push(`count(*)::double precision AS ${alias}`);
      readers.push([name, (row) => row[alias]]);
      continue;
    }
    if (op === "$sum" && Array.isArray(arg?.$cond) && arg.$cond.length === 3 && arg.$cond[1] === 1 && arg.$cond[2] === 0) {
      const when = condition(arg.$cond[0], columns, params, fields);
      if (!when) return null;
      select.push(`count(*) FILTER (WHERE ${when})::double precision AS ${alias}`);
      readers.push([name, (row) => row[alias]]);
      continue;
    }
    const col = groupColumn(arg, columns);
    if (!col) return null;
    fields.add(col.field);
    if (op === "$sum" && col.kind === "number") {
      select.push(`coalesce(sum(${qi(col.column)}), 0) AS ${alias}`);
      readers.push([name, (row) => row[alias]]);
    } else if ((op === "$min" || op === "$max") && col.kind !== "boolean") {
      select.push(`${op.slice(1)}(${qi(col.column)}) AS ${alias}`);
      readers.push([name, (row) => decodeForKind(col.kind, row[alias])]);
    } else return null;
  }
  if (!readers.length) select.push("count(*) AS n");
  return {
    select: select.join(", "),
    groupBy: key ? qi(key.column) : null,
    fields: [...fields],
    toDoc: (row) => ({ _id: key ? decodeForKind(key.kind, row.g) : null, ...Object.fromEntries(readers.map(([name, read]) => [name, read(row)])) }),
  };
}
