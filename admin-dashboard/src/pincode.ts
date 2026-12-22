/** Indian PIN code → place, from India Post's directory (api.postalpincode.in: public, no key). */

/** One place a PIN code covers. `area` is "" until one is known (a PIN usually covers several). */
export interface PincodePlace {
  pin: string;
  area: string;
  district: string;
  state: string;
}

interface PostOffice {
  Name?: string;
  District?: string;
  State?: string;
}

const cache = new Map<string, PincodePlace[]>();
const clean = (s?: string) => (s ?? "").replace(/,/g, " ").replace(/\s+/g, " ").trim();

/** The areas of a 6-digit PIN code, by name; [] when India Post does not know it. Throws when the lookup fails. */
export async function lookupPincode(pin: string): Promise<PincodePlace[]> {
  const known = cache.get(pin);
  if (known) return known;
  const response = await fetch(`https://api.postalpincode.in/pincode/${encodeURIComponent(pin)}`, { signal: AbortSignal.timeout(10_000) });
  if (!response.ok) throw new Error(`PIN code lookup failed (${response.status})`);
  const payload = (await response.json()) as { PostOffice?: PostOffice[] | null }[];
  const places = new Map<string, PincodePlace>();
  for (const office of payload[0]?.PostOffice ?? []) {
    const place = { pin, area: clean(office.Name), district: clean(office.District), state: clean(office.State) };
    if (place.district && place.state) places.set(`${place.area}|${place.district}`.toLowerCase(), place);
  }
  const list = [...places.values()].sort((a, b) => a.area.localeCompare(b.area));
  cache.set(pin, list);
  return list;
}

/** "Krishna Nagar, Mathura, Uttar Pradesh - 281004" */
export const fullAddress = (p: PincodePlace) => `${[p.area, p.district, p.state].filter(Boolean).join(", ")} - ${p.pin}`;

/**
 * Puts the looked-up text into an address box without losing what was typed there (house no., street):
 * it replaces the text filled in before, or the old "district, state - PIN" ending, else goes at the end.
 */
export function fillAddress(current: string, previous: string, next: string, max = 300): string {
  const text = current.trim();
  let result: string;
  if (previous && text.includes(previous)) result = text.replace(previous, () => next);
  else {
    const typed = text.replace(/(^|,)[^,]+,[^,]+ - \d{6}$/, "").trim().replace(/,$/, "");
    if (next && typed.toLowerCase().includes(next.toLowerCase())) return current;
    result = [typed, next].filter(Boolean).join(", ");
  }
  result = result.trim().replace(/,$/, "");
  return result.length > max ? current : result;
}

/** The address to save where the PIN has no column of its own: the PIN is added if it is not in the text yet. */
export const withPin = (address: string, pin: string) => {
  const text = address.trim();
  return /^\d{6}$/.test(pin) && !text.includes(pin) && text.length <= 291 ? (text ? `${text} - ${pin}` : pin) : text;
};

/** The PIN at the end of a saved address, or "". */
export const pinOf = (address?: string | null) => /\b(\d{6})\s*$/.exec(address ?? "")?.[1] ?? "";
