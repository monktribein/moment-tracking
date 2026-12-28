import { useState, type FormEvent } from "react";
import { Search } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { inDate, todayIn, words } from "../../eco/format";
import { DataTable, useAction, usePaged } from "../../eco/ui";
import { WarrantyBadge } from "../../eco/WarrantyBadge";
import { Button, Field, Modal, PageHeader, Tabs } from "../../components/ui";
import { useDebounced } from "../../hooks";

type Tab = "bills" | "pending" | "active" | "expired" | "not_covered" | "";

/** Every registered product and its warranty; support checks the bills customers send. */
export default function WarrantyClaims() {
  const [tab, setTab] = useState<Tab>("bills");
  const [search, setSearch] = useState("");
  const term = useDebounced(search.trim());
  const [review, setReview] = useState<Row | null>(null);
  const list = usePaged(
    (page) => eco.customerProducts({ page, limit: 20, search: term, ...(tab === "bills" ? { warrantyReason: "bill_review" } : { warrantyState: tab }) }),
    [term, tab],
  );
  const openBill = (key: string) => eco.fileUrl(key).then((u) => window.open(u.url, "_blank", "noopener"));

  return (
    <>
      <PageHeader title="Warranty" subtitle="Registered products, days left, and the bills waiting to be checked." />
      <Tabs
        value={tab}
        onChange={(t) => (setTab(t), list.setPage(1))}
        items={[
          { value: "bills", label: "Bills to check" },
          { value: "pending", label: "Not checked" },
          { value: "active", label: "Under warranty" },
          { value: "expired", label: "Expired" },
          { value: "not_covered", label: "Not covered" },
          { value: "", label: "All" },
        ]}
      />
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <div className="search">
              <Search size={16} />
              <input placeholder="Customer, model or serial" value={search} onChange={(e) => (setSearch(e.target.value), list.setPage(1))} />
            </div>
          </div>
        </div>
        <DataTable
          state={list}
          empty={tab === "bills" ? "No bills to check" : "No products"}
          columns={[
            { key: "customerName", label: "Customer", render: (r) => (<><div className="cell-title">{r.customerName}</div><div className="cell-sub">{r.customerMobile}</div></>) },
            { key: "model", label: "Product", render: (r) => (<><div className="cell-title">{r.model}</div><div className="cell-sub">{words(r.category)} · {r.serialNo}</div></>) },
            { key: "purchaseDate", label: "Bought", render: (r) => (r.purchaseDate ? inDate(r.purchaseDate) : "—") },
            { key: "warrantyState", label: "Warranty", render: (r) => <WarrantyBadge product={r} /> },
            {
              key: "actions",
              label: "",
              render: (r) => (
                <div className="row-actions">
                  {r.proofKey && <Button size="sm" onClick={() => openBill(r.proofKey)}>Bill</Button>}
                  <Button size="sm" variant={r.warrantyState === "pending" ? "primary" : "secondary"} onClick={() => setReview(r)}>Review</Button>
                </div>
              ),
            },
          ]}
        />
      </div>
      {review && <ReviewModal product={review} onClose={() => setReview(null)} onSaved={() => (setReview(null), list.reload(true))} />}
    </>
  );
}

function ReviewModal({ product, onClose, onSaved }: { product: Row; onClose: () => void; onSaved: () => void }) {
  const [purchaseDate, setPurchaseDate] = useState<string>(product.purchaseDate ?? "");
  const [endDate, setEndDate] = useState("");
  const [note, setNote] = useState("");
  const { busy, run } = useAction();

  const save = (status: "eligible" | "not_eligible") =>
    run(async () => {
      await eco.reviewWarranty(product.id, {
        status,
        ...(purchaseDate ? { purchaseDate } : {}),
        ...(status === "eligible" && endDate ? { warrantyEndDate: endDate } : {}),
        ...(note.trim() ? { note: note.trim() } : {}),
      });
      onSaved();
    }, "Saved. The customer has been told.");

  return (
    <Modal
      title={`${product.model} · ${product.serialNo}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button busy={busy} onClick={() => save("not_eligible")}>Out of warranty</Button>
          <Button variant="primary" busy={busy} onClick={() => save("eligible")}>Approve</Button>
        </>
      }
    >
      <form className="form" onSubmit={(e: FormEvent) => e.preventDefault()}>
        <Field label="Purchase date on the bill">{(id) => <input id={id} type="date" max={todayIn()} value={purchaseDate} onChange={(e) => setPurchaseDate(e.target.value)} />}</Field>
        <Field label="Warranty ends" hint="Leave empty to use the model's warranty period from the purchase date.">{(id) => <input id={id} type="date" value={endDate} onChange={(e) => setEndDate(e.target.value)} />}</Field>
        <Field label="Note to the customer">{(id) => <textarea id={id} rows={2} maxLength={500} value={note} onChange={(e) => setNote(e.target.value)} />}</Field>
      </form>
    </Modal>
  );
}
