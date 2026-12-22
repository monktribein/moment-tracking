import { companyDomainOrigins } from "./company-domain-origins";

describe("browser origins on company domains", () => {
  const db = (domains: string[]) => {
    const fake = { calls: 0, all: async () => (fake.calls++, domains.map((d) => ({ d }))) };
    return fake;
  };

  it("allows https on a company's domain (with or without www) and nothing else", async () => {
    const allowed = companyDomainOrigins(db(["indopride.com"]) as never);
    expect(await allowed("https://indopride.com")).toBe(true);
    expect(await allowed("https://www.indopride.com")).toBe(true);
    expect(await allowed("http://indopride.com")).toBe(false);
    expect(await allowed("https://evil.com")).toBe(false);
    expect(await allowed("https://indopride.com.evil.com")).toBe(false);
  });

  it("reads the database at most once per interval", async () => {
    const fake = db(["indopride.com"]);
    const allowed = companyDomainOrigins(fake as never, 60_000);
    await Promise.all([allowed("https://indopride.com"), allowed("https://a.com"), allowed("https://b.com")]);
    await allowed("https://indopride.com");
    expect(fake.calls).toBe(1);
  });

  it("refuses when the database cannot be read", async () => {
    const allowed = companyDomainOrigins({ all: async () => { throw new Error("down"); } } as never);
    expect(await allowed("https://indopride.com")).toBe(false);
  });
});
