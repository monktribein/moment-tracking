import {
  accountRateLimitTracker,
  hybridRateLimitTracker,
  ipRateLimitTracker,
} from "./rate-limit-trackers";

const request = (overrides: Record<string, unknown> = {}) =>
  ({
    ip: "203.0.113.10",
    socket: { remoteAddress: "203.0.113.10" },
    body: {},
    params: {},
    ...overrides,
  }) as never;

describe("hybrid rate-limit trackers", () => {
  it("gives 200 platform users behind one public IP independent buckets", () => {
    const trackers = new Set(
      Array.from({ length: 200 }, (_, index) =>
        hybridRateLimitTracker(
          request({ user: { id: `platform-${index + 1}` } }),
        ),
      ),
    );
    expect(trackers.size).toBe(200);
    expect(ipRateLimitTracker(request())).toBe("ip:203.0.113.10");
  });

  it("gives field agents independent buckets on the same IP", () => {
    expect(
      hybridRateLimitTracker(request({ rateLimitLeadUserId: "lead-1" })),
    ).not.toBe(
      hybridRateLimitTracker(request({ rateLimitLeadUserId: "lead-2" })),
    );
  });

  it("keeps unauthenticated traffic IP based", () => {
    expect(hybridRateLimitTracker(request())).toBe("ip:203.0.113.10");
  });

  it("normalizes account identifiers without exposing them in the key", () => {
    const tracker = accountRateLimitTracker("email");
    const first = tracker(request({ body: { email: " User@Example.com " } }));
    const second = tracker(request({ body: { email: "user@example.com" } }));
    expect(first).toBe(second);
    expect(first).not.toContain("user@example.com");
  });

  it("counts every way of typing one mobile number as the same account", () => {
    const tracker = accountRateLimitTracker("identifier");
    const same = ["9876543210", "+91 98765 43210", " 98765-43210 ", "0 9876543210", "x9876543210"].map((identifier) => tracker(request({ body: { identifier } })));
    expect(new Set(same).size).toBe(1);
    expect(tracker(request({ body: { identifier: "9876543211" } }))).not.toBe(same[0]);
  });

  it("gives Eco Sor users behind one office IP their own buckets", () => {
    expect(hybridRateLimitTracker(request({ rateLimitUserId: "u1" }))).toBe("user:u1");
    expect(hybridRateLimitTracker(request({ rateLimitUserId: "u2" }))).toBe("user:u2");
  });

  it("gives authenticated partners independent rate limit buckets on the same IP", () => {
    const partner1Tracker = hybridRateLimitTracker(
      request({ partner: { partnerId: "partner-123" } }),
    );
    const partner2Tracker = hybridRateLimitTracker(
      request({ partner: { partnerId: "partner-456" } }),
    );

    expect(partner1Tracker).toBe("partner:partner-123");
    expect(partner2Tracker).toBe("partner:partner-456");
    expect(partner1Tracker).not.toBe(partner2Tracker);
  });

  it("prevents partner from bypassing rate limits by changing IP addresses", () => {
    const ip1Tracker = hybridRateLimitTracker(
      request({
        ip: "203.0.113.10",
        partner: { partnerId: "partner-123" },
      }),
    );
    const ip2Tracker = hybridRateLimitTracker(
      request({
        ip: "198.51.100.22",
        partner: { partnerId: "partner-123" },
      }),
    );

    expect(ip1Tracker).toBe("partner:partner-123");
    expect(ip2Tracker).toBe("partner:partner-123");
    expect(ip1Tracker).toBe(ip2Tracker);
  });
});

