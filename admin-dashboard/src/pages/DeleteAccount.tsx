import { useState, type FormEvent } from "react";
import { CheckCircle2 } from "lucide-react";
import { eco } from "../eco/api";
import { Button, ErrorBox, Field, errorText } from "../components/ui";

/**
 * Public page /delete-account, no sign-in: a customer of the Eco Sor customer app deletes their account
 * without having the app. Google Play asks for the address of such a page.
 */
export default function DeleteAccount() {
  const [mobile, setMobile] = useState("");
  const [password, setPassword] = useState("");
  const [sure, setSure] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [done, setDone] = useState(false);

  const submit = async (e: FormEvent) => {
    e.preventDefault();
    if (!/^[6-9]\d{9}$/.test(mobile.replace(/\D/g, "").slice(-10))) return setError("Enter your 10-digit mobile number.");
    if (!sure) return setError("Tick the box to confirm that you want to delete your account.");
    setBusy(true);
    setError("");
    try {
      await eco.deleteCustomerAccount(mobile.trim(), password);
      setDone(true);
    } catch (err) {
      setError(errorText(err));
    } finally {
      setBusy(false);
    }
  };

  return (
    <div className="login-page">
      <div className="login-card rate-card">
        <p className="muted small">Eco Sor Customer app</p>
        {done ? (
          <>
            <h1>Your account was deleted</h1>
            <div className="rate-done"><CheckCircle2 size={44} className="text-green" /></div>
            <p>You can remove the app from your phone. To use it again, create a new account.</p>
          </>
        ) : (
          <>
            <h1>Delete your account</h1>
            <p>Sign in with the mobile number and password you use in the app. In the app itself: Profile, then Delete account.</p>
            <ul className="muted small">
              <li>Deleted at once: your name, mobile number, email, address, notifications, bills, photos and registered products.</li>
              <li>Requests that are still open are cancelled.</li>
              <li>Kept by the company: the record of past service work without your name and address, and its security log.</li>
            </ul>
            <form className="form" onSubmit={submit}>
              <Field label="Mobile number">{(id) => <input id={id} type="tel" autoComplete="username" maxLength={16} required value={mobile} onChange={(e) => setMobile(e.target.value)} />}</Field>
              <Field label="Password">{(id) => <input id={id} type="password" autoComplete="current-password" required value={password} onChange={(e) => setPassword(e.target.value)} />}</Field>
              <label className="check"><input type="checkbox" checked={sure} onChange={(e) => setSure(e.target.checked)} /> I understand that this cannot be undone</label>
              {error && <ErrorBox error={error} />}
              <Button type="submit" variant="danger" busy={busy} className="btn-block">Delete my account</Button>
            </form>
            <p className="muted small">Forgot your password? Use "Forgot password" on the app's sign-in page first.</p>
          </>
        )}
      </div>
    </div>
  );
}
