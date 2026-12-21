import { score, targetForDays, type Metric } from "./weekly-performance";

const none: Record<Metric, number> = { units: 0, amount: 0, visits: 0, leads: 0, calls: 0, jobs: 0, attendance: 0 };

describe("weekly performance", () => {
  it("takes each day's share of its own month's target", () => {
    const entries: Record<string, object> = { "2026-04": { targetVisits: 30 }, "2026-05": { targetVisits: 62 } };
    const of = (month: string) => entries[month];
    expect(targetForDays(["2026-04-01", "2026-04-02"], of, "visits")).toBeCloseTo(2);
    expect(targetForDays(["2026-04-30", "2026-05-01"], of, "visits")).toBeCloseTo(3); // 1 + 2
    expect(targetForDays(["2026-06-01"], of, "visits")).toBe(0);
  });

  it("reports below 50% only, never exactly 50%", () => {
    expect(score({ visits: 10 }, { ...none, visits: 5 }, ["visits"])).toMatchObject({ pct: 50, low: false });
    expect(score({ visits: 1000 }, { ...none, visits: 499 }, ["visits"])).toMatchObject({ pct: 49, low: true });
  });

  it("averages the metrics that have a target and caps each at 100%", () => {
    // 300% of leads does not hide 0 visits: (100 + 0 + 0) / 3.
    const r = score({ leads: 10, visits: 10, calls: 10, units: 0 }, { ...none, leads: 30 }, ["units", "leads", "visits", "calls"]);
    expect(r).toMatchObject({ pct: 33, low: true });
    expect(r.results.map((x) => x.metric)).toEqual(["leads", "visits", "calls"]);
  });

  it("does not judge someone without a target", () => {
    expect(score({}, none, ["visits"])).toMatchObject({ pct: null, low: false });
  });
});
