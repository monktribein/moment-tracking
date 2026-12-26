export type CircuitState = "closed" | "open" | "half_open";

/** Thrown instead of calling a service that has just failed several times in a row. */
export class CircuitOpenError extends Error {
  constructor(
    readonly service: string,
    readonly retryAfterMs: number,
  ) {
    super(`${service} is not answering. Trying again in ${Math.max(1, Math.ceil(retryAfterMs / 1000))} seconds.`);
    this.name = "CircuitOpenError";
  }
}

export interface CircuitOptions {
  /** Failures in a row that open the circuit. */
  failureThreshold?: number;
  /** How long an open circuit refuses calls before it lets one through to test the service. */
  resetAfterMs?: number;
  now?: () => number;
}

export interface CircuitSnapshot {
  name: string;
  state: CircuitState;
  failures: number;
  /** How often it has opened since this server started. */
  opened: number;
}

/**
 * Stops calling an outside service (WhatsApp, Firebase, file storage) that keeps failing, so requests
 * fail at once instead of each waiting for its timeout. After `resetAfterMs` one call goes through as
 * a test: it closes the circuit when it works and opens it again when it does not.
 */
export class CircuitBreaker {
  private static readonly known = new Map<string, CircuitBreaker>();

  private failures = 0;
  private openedAt: number | null = null;
  private testing = false;
  private opened = 0;
  private readonly failureThreshold: number;
  private readonly resetAfterMs: number;
  private readonly now: () => number;

  constructor(
    readonly name: string,
    options: CircuitOptions = {},
  ) {
    this.failureThreshold = options.failureThreshold ?? 5;
    this.resetAfterMs = options.resetAfterMs ?? 30_000;
    this.now = options.now ?? Date.now;
    CircuitBreaker.known.set(name, this);
  }

  /** Every circuit of this server, for the health page. */
  static snapshots(): CircuitSnapshot[] {
    return [...CircuitBreaker.known.values()].map((c) => ({ name: c.name, state: c.state, failures: c.failures, opened: c.opened }));
  }

  get state(): CircuitState {
    if (this.openedAt === null) return "closed";
    return this.now() - this.openedAt >= this.resetAfterMs ? "half_open" : "open";
  }

  /**
   * Runs `work`. A thrown error counts as a failure, and so does a result for which `failed` is true
   * (for example an HTTP 503). Leave errors that are the caller's own fault out of it, such as a 400.
   */
  async run<T>(work: () => Promise<T>, failed: (result: T) => boolean = () => false): Promise<T> {
    const state = this.state;
    if (state === "open" || (state === "half_open" && this.testing))
      throw new CircuitOpenError(this.name, state === "open" ? this.resetAfterMs - (this.now() - this.openedAt!) : 1_000);
    const test = state === "half_open";
    if (test) this.testing = true;
    try {
      const result = await work();
      if (failed(result)) this.fail();
      else this.succeed();
      return result;
    } catch (error) {
      this.fail();
      throw error;
    } finally {
      if (test) this.testing = false;
    }
  }

  private succeed(): void {
    this.failures = 0;
    this.openedAt = null;
  }

  private fail(): void {
    this.failures += 1;
    if (this.openedAt === null && this.failures < this.failureThreshold) return;
    if (this.state !== "open") this.opened += 1;
    this.openedAt = this.now();
  }
}
