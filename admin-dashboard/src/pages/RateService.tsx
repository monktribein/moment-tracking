import { useState, type FormEvent } from "react";
import { useParams } from "react-router-dom";
import { CheckCircle2 } from "lucide-react";
import { eco, type Row } from "../eco/api";
import { COMPLAINT_CATEGORIES } from "../eco/complaints";
import { StarInput, Stars } from "../eco/Stars";
import { inDateTime } from "../eco/format";
import { TextSkeleton } from "../components/Skeleton";
import { Button, ErrorBox, Field, errorText } from "../components/ui";
import { useAsync } from "../hooks";

/**
 * Public page behind the rating link a customer gets on WhatsApp (/rate/<token>), no sign-in: they
 * rate the service, the OTP then arrives on their WhatsApp, and they tell it to the engineer or dealer.
 */
export default function RateService() {
  const { token = "" } = useParams();
  const page = useAsync(() => eco.ratingPage(token), [token]);
  const [rating, setRating] = useState(0);
  const [comment, setComment] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [otp, setOtp] = useState<Row | null>(null);
  const x = page.data;

  const act = async (work: () => Promise<void>) => {
    setBusy(true);
    setError("");
    try {
      await work();
    } catch (e) {
      setError(errorText(e));
    } finally {
      setBusy(false);
    }
  };
  const submit = (e: FormEvent) => {
    e.preventDefault();
    if (!rating) return setError("Tap the stars to rate the service.");
    void act(async () => {
      const saved = await eco.submitRating(token, rating, comment.trim());
      page.setData(saved);
      setOtp(saved.otp);
    });
  };
  const resend = () =>
    act(async () => {
      const sent = await eco.resendRatingOtp(token);
      setOtp({ sent: true, expiresInMinutes: sent.expiresInMinutes });
    });

  return (
    <div className="login-page">
      <div className="login-card rate-card">
        {page.error ? (
          <ErrorBox error={page.error} onRetry={() => page.reload()} />
        ) : !x ? (
          <TextSkeleton lines={7} />
        ) : (
          <>
            <p className="muted small">{x.companyName}</p>
            <h1>{x.status === "closed" ? "Complaint closed" : x.rated ? "Thank you for your rating" : "How was the service?"}</h1>
            <p className="muted">
              {x.complaintNo} · {COMPLAINT_CATEGORIES[x.category] ?? x.category} · {x.model}
              {x.engineerName ? ` · Engineer: ${x.engineerName}` : ""}
            </p>
            {x.status === "cancelled" ? (
              <p>This complaint was cancelled, so there is nothing to rate.</p>
            ) : x.status === "closed" ? (
              <div className="rate-done"><CheckCircle2 size={44} className="text-green" />{x.rated && <Stars value={Number(x.rating)} size={28} />}</div>
            ) : x.status !== "resolved" ? (
              <p>The work on this complaint is not finished yet. You can rate it after that.</p>
            ) : x.rated ? (
              <div className="rate-done">
                <Stars value={Number(x.rating)} size={28} />
                {otp && !otp.sent ? (
                  <p>Your rating is saved, but the OTP was not sent: {otp.message}</p>
                ) : (
                  <p>
                    <b>An OTP was sent to your WhatsApp.</b> Tell it to the service engineer or your dealer to close the complaint. Share it only if the problem is fixed.
                    {otp?.expiresInMinutes ? ` It is valid for ${otp.expiresInMinutes} minutes.` : ""}
                  </p>
                )}
                {x.autoCloseAt && <p className="muted small">If you do not give the OTP, the complaint closes by itself on {inDateTime(x.autoCloseAt)}.</p>}
                {error && <ErrorBox error={error} />}
                <Button busy={busy} onClick={resend}>Send the OTP again</Button>
              </div>
            ) : (
              <form className="form" onSubmit={submit}>
                <StarInput value={rating} onChange={(v) => (setRating(v), setError(""))} />
                <Field label="Your review (optional)">
                  {(id) => <textarea id={id} rows={4} maxLength={1000} value={comment} onChange={(e) => setComment(e.target.value)} />}
                </Field>
                {error && <ErrorBox error={error} />}
                <Button type="submit" variant="primary" busy={busy} className="btn-block">Submit rating and get OTP</Button>
                <p className="muted small">The OTP comes to your WhatsApp. The complaint is closed only when you tell it to the engineer or dealer.</p>
              </form>
            )}
          </>
        )}
      </div>
    </div>
  );
}
