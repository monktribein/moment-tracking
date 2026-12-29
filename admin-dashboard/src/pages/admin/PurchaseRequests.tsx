import { useState } from "react";
import { useNavigate, useSearchParams } from "react-router-dom";
import { CheckCircle2, FileCheck2, RefreshCw, ShoppingCart } from "lucide-react";
import { eco, type Row } from "../../eco/api";
import { can } from "../../eco/access";
import { inDate, inDateTime, inr, words } from "../../eco/format";
import { PurchaseForm } from "../../eco/PurchaseForm";
import { DataTable, KV, SignedImageButton, StatusBadge, useAction, usePaged } from "../../eco/ui";
import { useViewer } from "../../eco/viewer";
import { DetailsSkeleton } from "../../components/Skeleton";
import { Button, ErrorBox, Field, Modal, PageHeader, SearchBox, useFeedback } from "../../components/ui";
import { useAsync } from "../../hooks";

export const PR_STATUSES = ["draft", "submitted", "under_review", "correction_required", "approved", "processed", "rejected", "cancelled"];

export default function PurchaseRequests() {
  const viewer = useViewer();
  const navigate = useNavigate();
  const [params, setParams] = useSearchParams();
  const [term, setTerm] = useState("");
  const status = params.get("status") ?? "";
  const source = params.get("source") ?? "";
  const distributorId = params.get("distributor") ?? "";
  const from = params.get("from") ?? "";
  const to = params.get("to") ?? "";
  const setParam = (k: string, v: string) =>
    setParams((p) => {
      const n = new URLSearchParams(p);
      if (v) n.set(k, v);
      else n.delete(k);
      return n;
    }, { replace: true });
  const distributors = useAsync(() => eco.distributors({ limit: 100, sort: "firmName", order: "asc" }), []);
  const list = usePaged((page) => eco.requests({ page, limit: 20, search: term, status, source, distributorId, from, to }), [term, status, source, distributorId, from, to]);
  const [verifying, setVerifying] = useState<Row | null>(null);
  const { confirm } = useFeedback();
  const { busy, run } = useAction();
  const canVerify = can(viewer, "payments.verify");
  const canApprove = can(viewer, "purchases.approve");
  const showActions = canVerify || canApprove;

  const approve = async (r: Row) => {
    if (!(await confirm({ title: `Approve ${r.requestNo}?`, message: "The payment is verified. Approved requests can no longer be edited.", confirmLabel: "Approve" }))) return;
    if (await run(() => eco.requestAction(r.id, "approve"), "Request approved")) list.reload(true);
  };

  return (
    <>
      <PageHeader
        title="Order approvals"
        subtitle="New orders from the portal, the field app and the office. Approve once the payment is verified; approved orders go to logistics for dispatch."
        actions={
          <>
            <Button icon={<RefreshCw size={16} />} onClick={() => list.reload(true)}>Refresh</Button>
          </>
        }
      />
      <div className="card">
        <div className="toolbar">
          <div className="filters">
            <SearchBox placeholder="Request no., firm…" value={term} onSearch={(t) => (setTerm(t), list.setPage(1))} />
            <select value={status} onChange={(e) => (setParam("status", e.target.value), list.setPage(1))} aria-label="Status">
              <option value="">All statuses</option>
              {PR_STATUSES.map((s) => <option key={s} value={s}>{words(s)}</option>)}
            </select>
            <select value={source} onChange={(e) => (setParam("source", e.target.value), list.setPage(1))} aria-label="Source">
              <option value="">All sources</option>
              <option value="portal">Portal</option>
              <option value="android">Android</option>
              <option value="web">Web</option>
            </select>
            <select value={distributorId} onChange={(e) => (setParam("distributor", e.target.value), list.setPage(1))} aria-label="Distributor">
              <option value="">All distributors</option>
              {(distributors.data?.items ?? []).map((d) => <option key={d.id} value={d.id}>{d.firmName}</option>)}
            </select>
            <input type="date" aria-label="From" value={from} onChange={(e) => (setParam("from", e.target.value), list.setPage(1))} />
            <input type="date" aria-label="To" value={to} onChange={(e) => (setParam("to", e.target.value), list.setPage(1))} />
          </div>
        </div>
        <DataTable
          state={list}
          empty="No purchase requests yet"
          emptyHint="Orders from the portal, the field app and the office appear here."
          emptyIcon={<ShoppingCart size={28} />}
          filtered={Boolean(term || status || source || distributorId || from || to)}
          onRow={(r) => navigate(`/purchase-requests/${r.id}`)}
          columns={[
            { key: "requestNo", label: "Request", render: (r) => (<><div className="cell-title mono">{r.requestNo}</div><div className="cell-sub">{inDateTime(r.createdAt)}</div></>) },
            { key: "distributorName", label: "Distributor" },
            { key: "source", label: "Source", render: (r) => words(r.source) },
            { key: "creatorName", label: "Created by" },
            { key: "totalQuantity", label: "Units", className: "num" },
            { key: "totalAmount", label: "Total", className: "num", render: (r) => <span className="nowrap">{inr(r.totalAmount)}</span> },
            { key: "paymentStatus", label: "Payment", render: (r) => <StatusBadge status={r.paymentStatus} /> },
            { key: "status", label: "Status", render: (r) => <StatusBadge status={r.status} /> },
            ...(showActions
              ? [
                  {
                    key: "actions",
                    label: "",
                    render: (r: Row) => {
                      const payable = canVerify && ["submitted", "under_review"].includes(r.status) && r.paymentStatus === "pending";
                      const approvable = canApprove && (r.status === "under_review" || (r.status === "submitted" && r.paymentStatus === "pending"));
                      if (!payable && !approvable) return null;
                      return (
                        <div className="row-actions" onClick={(e) => e.stopPropagation()}>
                          {payable && (
                            <Button size="sm" variant="success" icon={<CheckCircle2 size={14} />} onClick={() => setVerifying(r)}>
                              Verify
                            </Button>
                          )}
                          {approvable && (
                            <Button
                              size="sm"
                              variant="primary"
                              icon={<FileCheck2 size={14} />}
                              busy={busy}
                              disabled={r.status !== "under_review" || r.paymentStatus !== "verified"}
                              title={r.paymentStatus !== "verified" ? "Verify the payment first" : undefined}
                              onClick={() => approve(r)}
                            >
                              Approve
                            </Button>
                          )}
                        </div>
                      );
                    },
                  },
                ]
              : []),
          ]}
        />
      </div>
      {verifying && <VerifyPaymentModal request={verifying} onClose={() => setVerifying(null)} onDone={() => (setVerifying(null), list.reload(true))} />}
    </>
  );
}

function VerifyPaymentModal({ request, onClose, onDone }: { request: Row; onClose: () => void; onDone: () => void }) {
  const detail = useAsync(() => eco.request(request.id), [request.id]);
  const [note, setNote] = useState("");
  const { busy, run } = useAction();
  const p = detail.data?.payment;

  const submit = async () => {
    if (await run(() => eco.requestAction(request.id, "verify-payment", note.trim() ? { note: note.trim() } : {}), "Payment verified")) onDone();
  };

  return (
    <Modal
      title={`Verify payment · ${request.requestNo}`}
      onClose={onClose}
      footer={
        <>
          <Button onClick={onClose}>Cancel</Button>
          <Button variant="primary" busy={busy} disabled={!p || p.status !== "pending"} onClick={submit}>
            Mark verified
          </Button>
        </>
      }
    >
      {detail.error ? (
        <ErrorBox error={detail.error} onRetry={() => detail.reload()} />
      ) : !detail.data ? (
        <DetailsSkeleton rows={5} />
      ) : !p ? (
        <p className="muted">No payment submitted for this request yet.</p>
      ) : (
        <div className="form">
          <KV
            items={[
              ["Distributor", detail.data.distributorName],
              ["Amount", <b>{inr(p.amount)}</b>],
              ["Order total", inr(detail.data.totalAmount)],
              ["Method", String(p.method).toUpperCase()],
              ["Payment date", inDate(p.paymentDate)],
              ["UTR", <span className="mono">{p.utrNormalized || p.utrRaw}</span>],
            ]}
          />
          {p.proof && <SignedImageButton label="View payment proof" load={() => eco.proofUrl(p.id)} />}
          <Field label="Note (optional)">
            {(id) => <input id={id} maxLength={300} value={note} onChange={(e) => setNote(e.target.value)} />}
          </Field>
        </div>
      )}
    </Modal>
  );
}

/** "Create request for distributor": an employee picks a distributor they are authorized for. */
export function PurchaseCreate() {
  const navigate = useNavigate();
  const [params] = useSearchParams();
  const [distributorId, setDistributorId] = useState(params.get("distributor") ?? "");
  const distributors = useAsync(() => eco.distributors({ limit: 100, active: true, sort: "firmName", order: "asc" }), []);
  return (
    <>
      <PageHeader title="Create request for distributor" subtitle="Only active products. The payment proof is stored privately." />
      <div className="card">
        <Field label="Distributor" required hint="You can only choose distributors you are authorized for.">
          {(id) => (
            <select id={id} value={distributorId} onChange={(e) => setDistributorId(e.target.value)}>
              <option value="">Choose…</option>
              {(distributors.data?.items ?? []).map((d) => <option key={d.id} value={d.id}>{d.firmName} · {d.distributorCode}</option>)}
            </select>
          )}
        </Field>
      </div>
      <PurchaseForm distributorId={distributorId || undefined} source="web" onDone={(r) => navigate(`/purchase-requests/${r.id}`, { replace: true })} />
    </>
  );
}
