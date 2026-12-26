/** Postgres "undefined_table": the code runs on a database that does not have the migration yet. */
export const isMissingTable = (error: unknown): boolean => (error as { code?: string } | null)?.code === "42P01";

/**
 * Remembers for a minute that a table is missing, so a server that was deployed before its migration
 * uses its fallback without asking the database on every request, and notices the migration by itself.
 */
export class TableSwitch {
  private missingUntil = 0;

  constructor(private readonly now: () => number = Date.now) {}

  get usable(): boolean {
    return this.now() >= this.missingUntil;
  }

  /** Runs `work`; `fallback` while the table is missing. Other errors are thrown. */
  async use<T>(work: () => Promise<T>, fallback: () => T | Promise<T>): Promise<T> {
    if (!this.usable) return fallback();
    try {
      return await work();
    } catch (error) {
      if (!isMissingTable(error)) throw error;
      this.missingUntil = this.now() + 60_000;
      return fallback();
    }
  }
}
