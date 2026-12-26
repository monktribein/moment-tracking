/** Who is calling, whichever of the three sign-ins they use. */
export interface Caller {
  id: string;
  companyId: string | null;
  role: string;
}

interface SignedInRequest {
  user?: { id?: string; companyId?: string | null; role?: string };
  leadUser?: { id?: string; companyId?: string; role?: string };
  ecoUser?: { id?: string; companyId?: string; role?: string };
}

/** The signed-in caller of a request (console, field app or Eco Sor), or null on a public route. */
export function callerOf(request: unknown): Caller | null {
  const r = request as SignedInRequest;
  const who = r.ecoUser ?? r.leadUser ?? r.user;
  return who?.id ? { id: String(who.id), companyId: who.companyId ? String(who.companyId) : null, role: String(who.role ?? "") } : null;
}
