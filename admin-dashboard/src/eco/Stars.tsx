import { useState } from "react";
import { Star } from "lucide-react";

/** A 1-5 star rating, filled up to `value`. */
export function Stars({ value, size = 20 }: { value: number; size?: number }) {
  return (
    <span className="stars" role="img" aria-label={`${value} out of 5 stars`}>
      {[1, 2, 3, 4, 5].map((n) => (
        <Star key={n} size={size} className={n <= value ? "star-on" : "star-off"} fill={n <= value ? "currentColor" : "none"} />
      ))}
    </span>
  );
}

/** Tap (or arrow keys) to choose 1-5 stars; 0 = nothing chosen yet. */
export function StarInput({ value, onChange, size = 40 }: { value: number; onChange: (v: number) => void; size?: number }) {
  const [hover, setHover] = useState(0);
  const shown = hover || value;
  return (
    <span className="stars star-input" role="radiogroup" aria-label="Rating" onMouseLeave={() => setHover(0)}>
      {[1, 2, 3, 4, 5].map((n) => (
        <label key={n} onMouseEnter={() => setHover(n)}>
          <input type="radio" name="rating" value={n} checked={value === n} onChange={() => onChange(n)} aria-label={`${n} star${n > 1 ? "s" : ""}`} />
          <Star size={size} className={n <= shown ? "star-on" : "star-off"} fill={n <= shown ? "currentColor" : "none"} />
        </label>
      ))}
    </span>
  );
}
