import { Logger } from "@nestjs/common";
import { addressKey, callerIsKnown, clientAddressMiddleware, clientIpHeader } from "./client-address";

const through = (middleware: ReturnType<typeof clientAddressMiddleware>, request: any) => {
  middleware(request, {} as never, () => undefined);
  return request.ip;
};

describe("the caller's address", () => {
  it("comes from the header the host writes: on Render CF-Connecting-IP, elsewhere the one that is named", () => {
    expect(clientIpHeader({ RENDER: "true" })).toBe("cf-connecting-ip");
    expect(clientIpHeader({})).toBe("");
    expect(clientIpHeader({ CLIENT_IP_HEADER: "Fly-Client-IP" })).toBe("fly-client-ip");
    expect(clientIpHeader({ RENDER: "true", CLIENT_IP_HEADER: "" })).toBe("");
  });

  it("replaces the proxy's address, but only with something that is an address", () => {
    const headers = { "cf-connecting-ip": "203.0.113.7", "x-forwarded-for": "1.2.3.4, 10.0.0.9" };
    expect(through(clientAddressMiddleware("cf-connecting-ip"), { ip: "10.0.0.9", headers })).toBe("203.0.113.7");
    expect(through(clientAddressMiddleware("cf-connecting-ip"), { ip: "198.51.100.1", headers: { "cf-connecting-ip": "x' OR 1=1" } })).toBe("198.51.100.1");
    // Nobody else is believed: without the setting the header is ignored.
    expect(through(clientAddressMiddleware(""), { ip: "198.51.100.1", headers })).toBe("198.51.100.1");
  });

  it("says once when all callers look like one proxy", () => {
    const warn = jest.spyOn(Logger.prototype, "warn").mockImplementation(() => undefined);
    const middleware = clientAddressMiddleware("");
    for (let i = 0; i < 3; i++) through(middleware, { ip: "10.0.0.9", headers: { "x-forwarded-for": "203.0.113.7" } });
    expect(warn).toHaveBeenCalledTimes(1);
    warn.mockRestore();
  });

  it("is known on the internet and in an office network, not behind a proxy that hides it", () => {
    const forwarded = { "x-forwarded-for": "203.0.113.7" };
    expect(callerIsKnown({ ip: "203.0.113.7", headers: forwarded })).toBe(true);
    expect(callerIsKnown({ ip: "192.168.1.20", headers: {} })).toBe(true);
    for (const ip of ["10.1.2.3", "::ffff:10.1.2.3", "172.20.0.1", "100.64.0.1", "127.0.0.1", "::1", "fd00::5"]) expect(callerIsKnown({ ip, headers: forwarded })).toBe(false);
  });

  it("counts an IPv6 connection as one network, however its addresses are written", () => {
    expect(addressKey({ ip: "203.0.113.7" })).toBe("203.0.113.7");
    expect(addressKey({ ip: "::ffff:203.0.113.7" })).toBe("203.0.113.7");
    for (const ip of ["2401:4900:1c2a:7b::1", "2401:4900:1C2A:007b:aaaa:bbbb:cccc:dddd", "2401:4900:1c2a:7b:0:0:0:9"]) expect(addressKey({ ip })).toBe("2401:4900:1c2a:7b::/64");
    expect(addressKey({ ip: "2401:4900::5" })).toBe("2401:4900:0:0::/64");
    expect(addressKey({ ip: "::1" })).toBe("0:0:0:0::/64");
    expect(addressKey({})).toBe("unknown");
  });
});
