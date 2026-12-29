import { useState, type FormEvent } from "react";
import { eco, type Row } from "../../eco/api";
import { useAction } from "../../eco/ui";
import { DetailsSkeleton } from "../../components/Skeleton";
import { Button, ErrorBox, Field, PageHeader } from "../../components/ui";
import { useAsync } from "../../hooks";

/** The company details and GST printed on the invoices of distributors' orders. */
export default function InvoiceDetails() {
  const saved = useAsync(() => eco.invoiceSettings(), []);
  return (
    <>
      <PageHeader title="Invoice details" subtitle="Printed on the invoices of distributors' orders. Invoices already made stay as they are." />
      <section className="card">
        {saved.error ? <ErrorBox error={saved.error} onRetry={() => saved.reload()} /> : !saved.data ? <DetailsSkeleton rows={6} /> : <DetailsForm saved={saved.data} />}
      </section>
    </>
  );
}

function DetailsForm({ saved }: { saved: Row }) {
  const [f, setF] = useState<Record<string, string>>(() => Object.fromEntries(["legalName", "address", "gstin", "phone", "gstPercent", "hsnInverter", "hsnBattery", "note"].map((k) => [k, saved[k] == null ? "" : String(saved[k])])));
  const { busy, run } = useAction();
  const set = (k: string) => (e: { target: { value: string } }) => setF((x) => ({ ...x, [k]: e.target.value }));

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    const { gstPercent, ...text } = f;
    await run(() => eco.saveInvoiceSettings({ ...text, gstPercent: gstPercent.trim() === "" ? null : Number(gstPercent) }), "Invoice details saved");
  };

  return (
    <form className="form" onSubmit={submit}>
      <div className="grid-2">
        <Field label="Company name on the invoice" required>{(id) => <input id={id} required maxLength={160} value={f.legalName} onChange={set("legalName")} />}</Field>
        <Field label="Phone">{(id) => <input id={id} maxLength={40} value={f.phone} onChange={set("phone")} />}</Field>
      </div>
      <Field label="Address" required>{(id) => <textarea id={id} required rows={2} maxLength={400} value={f.address} onChange={set("address")} />}</Field>
      <div className="grid-2">
        <Field label="GSTIN" hint="Leave empty if the company has none.">{(id) => <input id={id} className="mono" maxLength={15} placeholder="e.g. 08ABCDE1234F1Z5" value={f.gstin} onChange={set("gstin")} />}</Field>
        <Field label="GST %" hint="Product prices already include it. Leave empty to show no tax.">{(id) => <input id={id} type="number" min={0} max={50} step="0.01" inputMode="decimal" value={f.gstPercent} onChange={set("gstPercent")} />}</Field>
        <Field label="HSN code of inverters">{(id) => <input id={id} inputMode="numeric" pattern="\d{4,8}" title="4 to 8 digits" value={f.hsnInverter} onChange={set("hsnInverter")} />}</Field>
        <Field label="HSN code of batteries">{(id) => <input id={id} inputMode="numeric" pattern="\d{4,8}" title="4 to 8 digits" value={f.hsnBattery} onChange={set("hsnBattery")} />}</Field>
      </div>
      <Field label="Note at the bottom" hint="For example your bank details or terms.">{(id) => <textarea id={id} rows={3} maxLength={500} value={f.note} onChange={set("note")} />}</Field>
      <Button type="submit" variant="primary" busy={busy}>Save</Button>
    </form>
  );
}
