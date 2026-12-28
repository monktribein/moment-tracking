import { useState } from "react";
import { Search, ShieldCheck } from "lucide-react";
import { eco } from "../../eco/api";
import { inDate } from "../../eco/format";
import { usePaged } from "../../eco/ui";
import { WarrantyBadge } from "../../eco/WarrantyBadge";
import { Empty, ErrorBox, PageHeader, Pagination, Spinner, Tabs } from "../../components/ui";
import { useDebounced } from "../../hooks";

/** The warranty of the products this dealer or distributor sold. */
export function PortalWarranty() {
  const [state, setState] = useState<"" | "active" | "expired">("");
  const [search, setSearch] = useState("");
  const term = useDebounced(search.trim());
  const list = usePaged((page) => eco.soldProducts({ page, limit: 15, warrantyState: state, search: term, sort: "warrantyEndDate", order: "asc" }), [state, term]);
  return (
    <>
      <PageHeader title="Warranty" subtitle="Products you sold and how long they stay covered." />
      <Tabs value={state} onChange={(s) => (setState(s), list.setPage(1))} items={[{ value: "", label: "All" }, { value: "active", label: "Under warranty" }, { value: "expired", label: "Out of warranty" }]} />
      <div className="search" style={{ margin: "10px 0" }}>
        <Search size={16} />
        <input placeholder="Customer, model or serial" value={search} onChange={(e) => (setSearch(e.target.value), list.setPage(1))} />
      </div>
      {list.error ? <ErrorBox error={list.error} onRetry={() => list.reload()} /> : !list.data ? <Spinner /> : !list.data.items.length ? <Empty title="No products" icon={<ShieldCheck size={28} />} /> : (
        <>
          <div className="portal-card-list">
            {list.data.items.map((p) => (
              <div key={p.id} className="portal-request">
                <div>
                  <div className="cell-title">{p.customerName} · {p.model}</div>
                  <div className="cell-sub">{p.serialNo}{p.purchaseDate ? ` · bought ${inDate(p.purchaseDate)}` : ""}</div>
                </div>
                <div>
                  <WarrantyBadge product={p} />
                </div>
              </div>
            ))}
          </div>
          <Pagination page={list.data.meta.page} limit={list.data.meta.limit} total={list.data.meta.total} onPage={list.setPage} />
        </>
      )}
    </>
  );
}
