import { useState, type FormEvent } from "react";
import { useParams } from "react-router-dom";
import { CheckCircle2 } from "lucide-react";
import { leadReviewApi } from "../api";
import { StarInput, Stars } from "../eco/Stars";
import { inDateTime } from "../eco/format";
import { TextSkeleton } from "../components/Skeleton";
import { Button, ErrorBox, Field, errorText } from "../components/ui";
import { useAsync } from "../hooks";

/**
 * Public page behind the review link a shop owner gets on WhatsApp after a field agent's visit
 * (/lead-review/<token>), no sign-in: they rate the visit once, and the agent sees it in the app.
 */
export default function ReviewVisit() {
  const { token = "" } = useParams();
  const page = useAsync(() => leadReviewApi.page(token), [token]);
  const [rating, setRating] = useState(0);
  const [comment, setComment] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const x = page.data;

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!x || busy) return;
    if (!rating) return setError("Tap the stars to rate the visit.");
    setBusy(true);
    setError("");
    try {
      const saved = await leadReviewApi.submit(token, rating, comment.trim());
      page.setData({ ...x, ...saved });
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="login-page">
      <div className="login-card rate-card">
        {page.error ? (
          <ErrorBox error={page.error} onRetry={() => page.reload()} />
        ) : !x ? (
          <TextSkeleton lines={7} />
        ) : (
          <>
            <p className="muted small">{x.shopName}</p>
            <h1>{x.done ? "Thank you for your review" : "How was the visit?"}</h1>
            <p className="muted">
              {x.agentName ? `${x.agentName} visited you` : "Our field agent visited you"} on {inDateTime(x.visitedAt)}
            </p>
            {x.done ? (
              <div className="rate-done">
                <CheckCircle2 size={44} className="text-green" />
                <Stars value={Number(x.rating)} size={28} />
                {x.comment && <p className="pre">{x.comment}</p>}
              </div>
            ) : (
              <form className="form" onSubmit={submit}>
                <StarInput value={rating} onChange={(v) => (setRating(v), setError(""))} />
                <Field label="Your review (optional)">
                  {(id) => <textarea id={id} rows={4} maxLength={1000} value={comment} onChange={(e) => setComment(e.target.value)} />}
                </Field>
                {error && <ErrorBox error={error} />}
                <Button type="submit" variant="primary" busy={busy} className="btn-block">Send my review</Button>
                <p className="muted small">You can review this visit once.</p>
              </form>
            )}
          </>
        )}
      </div>
    </div>
  );
}
