import { useEffect, useRef, useState } from "react";
import { lookupPincode, type PincodePlace } from "../pincode";
import { Field } from "./ui";

/**
 * PIN code box that looks the place up as soon as 6 digits are typed and hands it to the form.
 * When the PIN covers several areas, a list appears under it: the district and state are filled in
 * at once, the area when it is chosen. `onPlace` also gets the place it reported before (null the
 * first time), so the form can replace that text. Opening a saved record looks nothing up.
 */
export function PincodeField({
  value,
  onChange,
  onPlace,
  label = "PIN code",
  className,
  note,
}: {
  value: string;
  onChange: (pin: string) => void;
  onPlace: (place: PincodePlace, previous: PincodePlace | null) => void;
  label?: string;
  className?: string;
  /** Shown under the box after a successful lookup, e.g. a warning of the form. */
  note?: string;
}) {
  const [places, setPlaces] = useState<PincodePlace[]>([]);
  const [chosen, setChosen] = useState("");
  const [status, setStatus] = useState<"idle" | "loading" | "found" | "unknown" | "failed">("idle");
  const ticket = useRef(0);
  const previous = useRef<PincodePlace | null>(null);
  const report = useRef(onPlace);
  report.current = onPlace;
  useEffect(() => () => void ticket.current++, []); // a closed form ignores a late answer

  const fill = (place: PincodePlace) => {
    report.current(place, previous.current);
    previous.current = place;
  };

  const change = async (raw: string) => {
    const pin = raw.replace(/\D/g, "").slice(0, 6);
    onChange(pin);
    if (pin === value) return;
    const mine = ++ticket.current;
    setPlaces([]);
    setChosen("");
    if (pin.length < 6) return setStatus("idle");
    setStatus("loading");
    try {
      const found = await lookupPincode(pin);
      if (mine !== ticket.current) return;
      setPlaces(found);
      setStatus(found.length ? "found" : "unknown");
      if (found.length) fill(found.length === 1 ? found[0] : { ...found[0], area: "" });
    } catch {
      if (mine === ticket.current) setStatus("failed");
    }
  };

  const hint = {
    idle: "Type 6 digits to fill in the address.",
    loading: "Finding the address…",
    found: note ?? (places.length > 1 && !chosen ? "Now choose the area." : "Address filled in. Add the house no. and street."),
    unknown: undefined,
    failed: "Could not look up this PIN. Type the address yourself.",
  }[status];

  return (
    <Field label={label} className={className} hint={hint} error={status === "unknown" ? "No place found for this PIN code. Check it." : undefined}>
      {(id) => (
        <>
          <input id={id} inputMode="numeric" autoComplete="postal-code" placeholder="e.g. 281001" value={value} onChange={(e) => void change(e.target.value)} />
          {places.length > 1 && (
            <select
              aria-label="Area"
              value={chosen}
              onChange={(e) => {
                setChosen(e.target.value);
                fill(e.target.value === "" ? { ...places[0], area: "" } : places[Number(e.target.value)]);
              }}
            >
              <option value="">Choose the area ({places.length})…</option>
              {places.map((p, i) => (
                <option key={i} value={i}>
                  {p.area}
                  {p.district !== places[0].district ? ` (${p.district})` : ""}
                </option>
              ))}
            </select>
          )}
        </>
      )}
    </Field>
  );
}
