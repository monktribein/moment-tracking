import { createHash } from "node:crypto";
import { mkdtempSync, rmSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import sharp from "sharp";
import { PrivateStorageService, toWebp } from "./private-storage.service";

/** A noisy photo, so that it does not compress to nothing. */
const photo = (width: number, height: number) => sharp({ create: { width, height, channels: 3, background: "#808080", noise: { type: "gaussian", mean: 128, sigma: 40 } } });

describe("private pictures", () => {
  let dir = "";
  let storage: PrivateStorageService;

  beforeAll(() => {
    dir = mkdtempSync(join(tmpdir(), "mt-webp-"));
    Object.assign(process.env, { STORAGE_DRIVER: "local", STORAGE_LOCAL_DIR: dir, STORAGE_SIGNING_SECRET: "a-secret-for-this-test" });
    storage = new PrivateStorageService();
  });
  afterAll(() => {
    for (const name of ["STORAGE_DRIVER", "STORAGE_LOCAL_DIR", "STORAGE_SIGNING_SECRET"]) delete process.env[name];
    rmSync(dir, { recursive: true, force: true });
  });

  const read = async (key: string) => {
    const link = new URL(storage.signedUrl(key).url);
    return storage.readSigned(key, Number(link.searchParams.get("exp")), link.searchParams.get("sig")!);
  };

  it("gives links on the address people reach the server at, not localhost, when Render tells it", () => {
    process.env.RENDER_EXTERNAL_URL = "https://api.example.com";
    try {
      expect(new PrivateStorageService().signedUrl("company/photo/person/a.webp").url).toMatch(/^https:\/\/api\.example\.com\/api\//);
    } finally {
      delete process.env.RENDER_EXTERNAL_URL;
    }
  });

  it("keeps a phone photo as a smaller, upright WebP without where it was taken", async () => {
    // Orientation 6: the phone was held upright, the pixels lie on their side.
    const sent = await photo(3000, 1500).withExif({ IFD3: { GPSLatitude: "27/1 30/1 0/1" } }).withMetadata({ orientation: 6 }).jpeg({ quality: 95 }).toBuffer();
    expect((await sharp(sent).metadata()).exif).toBeDefined();

    const stored = await storage.storeImage("company", "photo", "person", { buffer: sent });
    expect(stored).toMatchObject({ mime: "image/webp", sha256: createHash("sha256").update(sent).digest("hex") });
    expect(stored.key).toMatch(/^company\/photo\/person\/\d{6}\/[0-9a-f-]{36}\.webp$/);

    const { body, mime } = await read(stored.key);
    expect(mime).toBe("image/webp");
    expect(body.length).toBe(stored.sizeBytes);
    expect(body.length).toBeLessThan(sent.length / 2);
    const meta = await sharp(body).metadata();
    expect([meta.format, meta.width, meta.height]).toEqual(["webp", 1200, 2400]);
    expect(meta.exif).toBeUndefined();
    expect(meta.orientation).toBeUndefined();
  });

  it("does not enlarge a small picture", async () => {
    const meta = await sharp((await toWebp(await photo(300, 200).png().toBuffer()))!).metadata();
    expect([meta.format, meta.width, meta.height]).toEqual(["webp", 300, 200]);
  });

  it("keeps a file it cannot read, and the sent format when WebP is not wanted", async () => {
    const broken = Buffer.concat([Buffer.from("89504e470d0a1a0a", "hex"), Buffer.alloc(64, 1)]);
    const kept = await storage.storeImage("company", "proof", "person", { buffer: broken });
    expect(kept).toMatchObject({ mime: "image/png", sizeBytes: broken.length });
    expect((await read(kept.key)).body.equals(broken)).toBe(true);

    const jpeg = await photo(50, 50).jpeg().toBuffer();
    const asSent = await storage.storeImage("company", "proof", "person", { buffer: jpeg }, { webp: false });
    expect(asSent).toMatchObject({ mime: "image/jpeg", sizeBytes: jpeg.length });
    expect(asSent.key).toMatch(/\.jpg$/);
  });

  it("still refuses anything that is not a JPG or PNG", async () => {
    await expect(storage.storeImage("company", "photo", "person", { buffer: await photo(20, 20).webp().toBuffer() })).rejects.toThrow(/Only JPG and PNG/);
    await expect(storage.storeImage("company", "photo", "person", { buffer: Buffer.from("<svg></svg>") })).rejects.toThrow(/Only JPG and PNG/);
  });
});

describe("file storage that does not answer", () => {
  const S3 = { STORAGE_DRIVER: "s3", STORAGE_S3_ENDPOINT: "https://storage.test", STORAGE_S3_BUCKET: "b", STORAGE_S3_ACCESS_KEY: "a", STORAGE_S3_SECRET_KEY: "s" };
  const realFetch = global.fetch;
  beforeEach(() => void Object.assign(process.env, S3));
  afterEach(() => {
    for (const name of Object.keys(S3)) delete process.env[name];
    global.fetch = realFetch;
  });

  it("is asked five times, then left alone for a while; the person is told to try again each time", async () => {
    const answer = jest.fn().mockResolvedValue({ ok: false, status: 503 });
    global.fetch = answer as never;
    const storage = new PrivateStorageService();
    jest.spyOn((storage as unknown as { logger: { error: () => void } }).logger, "error").mockImplementation(() => undefined);
    const buffer = await photo(20, 20).jpeg().toBuffer();
    for (let i = 0; i < 8; i++) await expect(storage.storeImage("c", "photo", "p", { buffer })).rejects.toThrow("The file could not be stored. Please try again.");
    expect(answer).toHaveBeenCalledTimes(5);
  });

  it("a refusal (a wrong key, say) is not a failure of the service", async () => {
    const answer = jest.fn().mockResolvedValue({ ok: false, status: 403 });
    global.fetch = answer as never;
    const storage = new PrivateStorageService();
    jest.spyOn((storage as unknown as { logger: { error: () => void } }).logger, "error").mockImplementation(() => undefined);
    const buffer = await photo(20, 20).jpeg().toBuffer();
    for (let i = 0; i < 8; i++) await expect(storage.storeImage("c", "photo", "p", { buffer })).rejects.toThrow(/could not be stored/);
    expect(answer).toHaveBeenCalledTimes(8);
  });
});
