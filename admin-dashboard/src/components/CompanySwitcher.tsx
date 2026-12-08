import { useState } from "react";
import { Building2 } from "lucide-react";
import { adminApi } from "../api";
import { useAuth } from "../auth";
import type { AdminProfile } from "../types";
import { errorText, useFeedback } from "./ui";

/**
 * Moves a Super Admin's session to another of their companies: a new session for that company,
 * then a page reload, so every list, map and menu shows only the chosen company.
 * `busy` is the id of the company being switched to.
 */
export function useSwitchCompany(admin: AdminProfile) {
  const { replaceAdminToken } = useAuth();
  const { toast } = useFeedback();
  const [busy, setBusy] = useState<string | null>(null);

  const switchTo = async (companyId: string) => {
    if (companyId === admin.company?.id || busy) return;
    setBusy(companyId);
    try {
      const session = await adminApi.switchCompany(companyId);
      replaceAdminToken(session.token, session.admin);
      // A fresh start: nothing loaded for the previous company stays on screen.
      window.location.assign("/");
    } catch (err) {
      toast(errorText(err), "error");
      setBusy(null);
    }
  };

  return { busy, switchTo };
}

/**
 * For a Super Admin who runs more than one company: picks the company the whole dashboard works
 * in, from the sidebar. Hidden for a Super Admin with one company.
 */
export function CompanySwitcher({ admin }: { admin: AdminProfile }) {
  const { busy, switchTo } = useSwitchCompany(admin);
  const companies = admin.companies ?? [];
  if (companies.length < 2 || !admin.company) return null;

  return (
    <label className="company-switcher">
      <span className="company-switcher-label">
        <Building2 size={14} /> Company
      </span>
      <select value={admin.company.id} onChange={(e) => switchTo(e.target.value)} disabled={busy !== null} aria-label="Switch company">
        {companies.map((c) => (
          <option key={c.id} value={c.id} disabled={c.status !== "active"}>
            {c.name}
            {c.status !== "active" ? " (suspended)" : ""}
          </option>
        ))}
      </select>
    </label>
  );
}
