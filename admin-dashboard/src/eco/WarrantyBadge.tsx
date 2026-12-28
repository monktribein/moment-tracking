import { Badge } from "../components/ui";
import type { Row } from "./api";
import { inDate } from "./format";

/** "Under warranty · 42 days left", "Out of warranty", "Being checked" for a registered product. */
export function WarrantyBadge({ product: p }: { product: Row }) {
  if (p.warrantyState === "active") {
    const left = p.warrantyDaysLeft as number | null;
    return (
      <>
        <Badge tone={left !== null && left <= 30 ? "amber" : "green"}>{left === null ? "Under warranty" : left === 0 ? "Ends today" : `${left} day${left === 1 ? "" : "s"} left`}</Badge>
        {p.warrantyEndDate && <div className="cell-sub">until {inDate(p.warrantyEndDate)}</div>}
      </>
    );
  }
  if (p.warrantyState === "expired")
    return (
      <>
        <Badge tone="red">Out of warranty</Badge>
        <div className="cell-sub">ended {inDate(p.warrantyEndDate)}</div>
      </>
    );
  if (p.warrantyState === "not_covered") return <Badge tone="red">Out of warranty</Badge>;
  return <Badge tone="amber">{p.warrantyReason === "bill_review" ? "Bill to check" : "Not checked yet"}</Badge>;
}
