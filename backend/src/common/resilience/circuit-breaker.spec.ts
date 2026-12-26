import { CircuitBreaker, CircuitOpenError } from "./circuit-breaker";

describe("CircuitBreaker", () => {
  let time = 0;
  const make = () => new CircuitBreaker("test service", { failureThreshold: 3, resetAfterMs: 1_000, now: () => time });
  const down = () => Promise.reject(new Error("timeout"));
  const up = () => Promise.resolve("ok");
  const failTimes = async (c: CircuitBreaker, n: number) => {
    for (let i = 0; i < n; i++) await expect(c.run(down)).rejects.toThrow("timeout");
  };
  beforeEach(() => (time = 1_000_000));

  it("opens after failures in a row, then refuses without calling the service", async () => {
    const c = make();
    await failTimes(c, 3);
    expect(c.state).toBe("open");
    const work = jest.fn(up);
    await expect(c.run(work)).rejects.toBeInstanceOf(CircuitOpenError);
    expect(work).not.toHaveBeenCalled();
  });

  it("a success in between starts the count again", async () => {
    const c = make();
    await failTimes(c, 2);
    expect(await c.run(up)).toBe("ok");
    await failTimes(c, 2);
    expect(c.state).toBe("closed");
  });

  it("lets one test call through after the wait: success closes it", async () => {
    const c = make();
    await failTimes(c, 3);
    time += 1_000;
    expect(c.state).toBe("half_open");
    let finish!: (v: string) => void;
    const test = c.run(() => new Promise<string>((resolve) => (finish = resolve)));
    await expect(c.run(up)).rejects.toBeInstanceOf(CircuitOpenError); // only one test at a time
    finish("ok");
    expect(await test).toBe("ok");
    expect(c.state).toBe("closed");
    expect(await c.run(up)).toBe("ok");
  });

  it("a failed test opens it for another full wait", async () => {
    const c = make();
    await failTimes(c, 3);
    time += 1_000;
    await failTimes(c, 1);
    expect(c.state).toBe("open");
    time += 999;
    await expect(c.run(up)).rejects.toBeInstanceOf(CircuitOpenError);
    time += 1;
    expect(await c.run(up)).toBe("ok");
  });

  it("counts results the caller marks as failures, and still returns them", async () => {
    const c = make();
    for (let i = 0; i < 3; i++) expect(await c.run(async () => ({ status: 503 }), (r) => r.status >= 500)).toEqual({ status: 503 });
    expect(c.state).toBe("open");
    expect(CircuitBreaker.snapshots().find((s) => s.name === "test service")).toMatchObject({ state: "open", opened: 1 });
  });
});
