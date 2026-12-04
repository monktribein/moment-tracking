import { domainOfOrigin, domainProblem, normalizeDomain } from "./company-domain";

describe("company domains", () => {
  it("stores a domain without scheme, www, port or path", () => {
    expect(normalizeDomain(" https://www.Indopride.com/login?x=1 ")).toBe("indopride.com");
    expect(normalizeDomain("crm.indopride.co.in:443")).toBe("crm.indopride.co.in");
    expect(normalizeDomain("")).toBe("");
  });

  it("accepts real domains and refuses the rest", () => {
    expect(domainProblem("indopride.com")).toBeNull();
    expect(domainProblem("crm.indopride.co.in")).toBeNull();
    expect(domainProblem("indopride")).not.toBeNull();
    expect(domainProblem("indo pride.com")).not.toBeNull();
    expect(domainProblem("-bad.com")).not.toBeNull();
    expect(domainProblem("moment-tracking.vercel.app")).toMatch(/owns/);
  });

  it("reads the domain of a browser origin", () => {
    expect(domainOfOrigin("https://www.indopride.com")).toBe("indopride.com");
    expect(domainOfOrigin("http://indopride.com:8080")).toBe("indopride.com");
    expect(domainOfOrigin("not a url")).toBe("");
  });
});
