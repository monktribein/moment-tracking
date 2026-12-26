import { hash as bcryptHash } from "bcryptjs";
import { argon2Settings, hashPassword, needsRehash, upgradePasswordHash, verifyNobody, verifyPassword } from "./password";

describe("passwords", () => {
  it("hashes with Argon2id at OWASP's settings, with a new salt every time", async () => {
    const [a, b] = await Promise.all([hashPassword("Secret@123"), hashPassword("Secret@123")]);
    expect(a).toMatch(/^\$argon2id\$v=19\$m=19456,t=2,p=1\$/);
    expect(a).not.toBe(b);
    expect(await verifyPassword("Secret@123", a)).toBe(true);
    expect(await verifyPassword("secret@123", a)).toBe(false);
    expect(needsRehash(a)).toBe(false);
  });

  it("still accepts a bcrypt hash from before, and asks for it to be replaced", async () => {
    const old = await bcryptHash("Old@Pass1", 4);
    expect(await verifyPassword("Old@Pass1", old)).toBe(true);
    expect(await verifyPassword("wrong", old)).toBe(false);
    expect(needsRehash(old)).toBe(true);
  });

  it("asks for a hash with weaker settings to be replaced", () => {
    expect(needsRehash("$argon2id$v=19$m=8192,t=1,p=1$c2FsdHNhbHQ$aGFzaA")).toBe(true);
    expect(needsRehash("$argon2i$v=19$m=65536,t=3,p=1$c2FsdHNhbHQ$aGFzaA")).toBe(true);
  });

  it("never matches an empty, disabled or damaged hash", async () => {
    for (const stored of ["", null, undefined, "!", "plain", "$argon2id$broken", "$2b$10$short"]) expect(await verifyPassword("x", stored)).toBe(false);
    expect(needsRehash("!")).toBe(false);
    expect(await verifyNobody("x")).toBe(false);
  });

  it("upgrades after a sign-in, only when needed, and never fails the sign-in", async () => {
    const save = jest.fn().mockResolvedValue(1);
    const old = await bcryptHash("Old@Pass1", 4);
    await upgradePasswordHash("Old@Pass1", old, save);
    expect(save).toHaveBeenCalledWith(expect.stringMatching(/^\$argon2id\$/), old);
    save.mockClear();
    await upgradePasswordHash("x", await hashPassword("x"), save);
    expect(save).not.toHaveBeenCalled();
    const warn = jest.spyOn(console, "warn").mockImplementation(() => undefined);
    await expect(upgradePasswordHash("Old@Pass1", old, () => Promise.reject(new Error("database is down")))).resolves.toBeUndefined();
    expect(warn).toHaveBeenCalled();
    warn.mockRestore();
  });

  it("reads its settings, ignoring unsafe ones", () => {
    expect(argon2Settings({ ARGON2_MEMORY_KIB: "65536", ARGON2_TIME_COST: "3", ARGON2_PARALLELISM: "2" })).toEqual({ memoryCost: 65536, timeCost: 3, parallelism: 2 });
    expect(argon2Settings({ ARGON2_MEMORY_KIB: "10", ARGON2_TIME_COST: "0", ARGON2_PARALLELISM: "x" })).toEqual({ memoryCost: 19456, timeCost: 2, parallelism: 1 });
  });
});
