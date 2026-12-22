import { useRef, useState, type FormEvent } from "react";
import { CheckCircle2, Send } from "lucide-react";
import { Button, Field } from "../components/ui";
import { eco, type Row } from "./api";
import { inDateTime } from "./format";
import { Stars } from "./Stars";
import { useAction } from "./ui";

/**
 * How a finished complaint is closed, for support staff and for the distributor or dealer: the customer
 * rates the service, gets an OTP on WhatsApp, tells it to whoever is here, and it is entered below.
 * Shown while the complaint is resolved; the server refuses any other order.
 */
export function ClosurePanel({ complaint: x, onChange }: { complaint: Row; onChange: (complaint: Row) => void }) {
  const [otp, setOtp] = useState("");
  const verified = useRef(false);
  const { busy, run } = useAction();
  if (x.status !== "resolved") return null;
  const rated = !x.awaitingRating;
  const refresh = async () => onChange(await eco.complaint(x.id));

  const close = async (e: FormEvent) => {
    e.preventDefault();
    await run(async () => {
      // The code is single use: if only the closing step failed, trying again goes straight to it.
      if (!verified.current) await eco.verifyComplaintOtp(x.id, otp);
      verified.current = true;
      onChange(await eco.closeComplaint(x.id));
    }, "Complaint closed");
  };

  return (
    <div className="card closure">
      <div className="card-head"><h2>Close this complaint</h2></div>
      <ol className="closure-steps">
        <li className="done"><CheckCircle2 size={18} /><div><b>Work done</b><div className="cell-sub">{inDateTime(x.resolvedAt)}</div></div></li>
        <li className={rated ? "done" : "now"}>
          {rated ? <CheckCircle2 size={18} /> : <span className="closure-no">2</span>}
          <div className="grow">
            <b>Customer&rsquo;s rating</b>
            {rated ? (
              <div className="inline-gap"><Stars value={Number(x.feedbackRating)} size={16} /> <span className="cell-sub">{inDateTime(x.feedbackAt)}</span></div>
            ) : (
              <>
                <p className="muted small">
                  {x.customerName} must rate the service first, in the customer app or with the link sent to their WhatsApp ({x.customerMobile}). The complaint cannot be closed without it.
                </p>
                <div className="button-row">
                  <Button size="sm" icon={<Send size={14} />} busy={busy} onClick={() => run(() => eco.requestRating(x.id), "Rating request sent on WhatsApp")}>Send the rating request again</Button>
                  <Button size="sm" disabled={busy} onClick={() => run(refresh)}>Check for the rating</Button>
                </div>
              </>
            )}
          </div>
        </li>
        <li className={rated ? "now" : ""}>
          <span className="closure-no">3</span>
          <div className="grow">
            <b>OTP from the customer</b>
            {rated ? (
              <form className="closure-otp" onSubmit={close}>
                <p className="muted small">
                  {x.otpExpiresAt ? `The customer has an OTP on WhatsApp, valid until ${inDateTime(x.otpExpiresAt)}. Ask them for it.` : "The last OTP has expired or did not reach the customer. Send a new one."}
                </p>
                {x.autoCloseAt && <p className="muted small">Without the OTP this complaint closes by itself on {inDateTime(x.autoCloseAt)}.</p>}
                <Field label="OTP" required>
                  {(id) => <input id={id} inputMode="numeric" autoComplete="one-time-code" maxLength={8} value={otp} onChange={(e) => setOtp(e.target.value.replace(/\D/g, ""))} />}
                </Field>
                <div className="button-row">
                  <Button variant="primary" type="submit" busy={busy} disabled={otp.length < 4}>Close complaint</Button>
                  <Button
                    disabled={busy}
                    onClick={() =>
                      run(async () => {
                        await eco.sendComplaintOtp(x.id);
                        verified.current = false;
                        await refresh();
                      }, "OTP sent to the customer on WhatsApp")
                    }
                  >
                    Send OTP again
                  </Button>
                </div>
              </form>
            ) : (
              <p className="muted small">Sent to the customer&rsquo;s WhatsApp as soon as they rate.</p>
            )}
          </div>
        </li>
      </ol>
    </div>
  );
}
