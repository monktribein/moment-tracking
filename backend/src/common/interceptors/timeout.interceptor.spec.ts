import { of, NEVER, firstValueFrom, delay, throwError } from "rxjs";
import { Reflector } from "@nestjs/core";
import { AllowSeconds, TimeoutInterceptor } from "./timeout.interceptor";

class Routes {
  normal() {}
  @AllowSeconds(120)
  upload() {}
}

describe("time limit of a request", () => {
  const run = (route: "normal" | "upload", answer: ReturnType<typeof of>) =>
    firstValueFrom(new TimeoutInterceptor(new Reflector()).intercept({ getHandler: () => Routes.prototype[route], getClass: () => Routes } as never, { handle: () => answer }) as ReturnType<typeof of>);

  beforeEach(() => {
    process.env.REQUEST_TIMEOUT_MS = "1000";
    jest.useFakeTimers();
  });
  afterEach(() => {
    delete process.env.REQUEST_TIMEOUT_MS;
    jest.useRealTimers();
  });

  it("answers 504 with a code the apps know when a route hangs", async () => {
    const result = run("normal", NEVER as never).catch((e) => e);
    await jest.advanceTimersByTimeAsync(1_001);
    const error = await result;
    expect(error.getStatus()).toBe(504);
    expect(error.getResponse()).toMatchObject({ code: "REQUEST_TIMEOUT" });
  });

  it("gives an upload the longer time it asked for", async () => {
    const result = run("upload", of("saved").pipe(delay(60_000)) as never);
    await jest.advanceTimersByTimeAsync(60_001);
    expect(await result).toBe("saved");
  });

  it("passes answers and errors through unchanged", async () => {
    expect(await run("normal", of({ ok: 1 }) as never)).toEqual({ ok: 1 });
    await expect(run("normal", throwError(() => new Error("no")) as never)).rejects.toThrow("no");
  });
});
