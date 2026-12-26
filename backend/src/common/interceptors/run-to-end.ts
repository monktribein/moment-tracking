import type { CallHandler } from "@nestjs/common";
import { lastValueFrom } from "rxjs";

/**
 * Runs the route and gives its answer. Unlike a piped observable, what follows the promise also
 * happens when nobody waits any more (the request timed out while the route was still working).
 */
export const runToEnd = (next: CallHandler): Promise<unknown> => lastValueFrom(next.handle() as never, { defaultValue: undefined });
