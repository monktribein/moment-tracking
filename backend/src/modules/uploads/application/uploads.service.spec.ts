import { v2 as cloudinary } from "cloudinary";
import { UploadsService } from "./uploads.service";

const settings: Record<string, string> = { cloudinaryCloudName: "test", cloudinaryApiKey: "key", cloudinaryApiSecret: "secret", cloudinaryFolder: "movement-tracking" };
const JPG = Buffer.concat([Buffer.from([0xff, 0xd8, 0xff, 0xe0]), Buffer.alloc(40)]);
const PDF = Buffer.from("%PDF-1.4 test");
const GIF = Buffer.from(`GIF89a${"x".repeat(40)}`);

describe("photos on Cloudinary", () => {
  let sent: jest.SpyInstance;
  /** What the fake Cloudinary answers to the next uploads. */
  let answer: (options: Record<string, any>, done: (error: unknown, value?: unknown) => void) => void;
  const file = (buffer: Buffer, mimetype = "image/jpeg", originalname = "a.jpg") => ({ buffer, mimetype, originalname }) as Express.Multer.File;
  const service = () => new UploadsService({ get: (name: string) => settings[name] } as never);

  beforeEach(() => {
    answer = (options, done) => done(undefined, { secure_url: `https://res.test/x.${options.format ?? "bin"}`, public_id: "x", resource_type: "image", bytes: 10, format: options.format ?? "gif" });
    sent = jest.spyOn(cloudinary.uploader, "upload_stream").mockImplementation(((options: Record<string, any>, done: (error: unknown, value?: unknown) => void) => ({ end: () => answer(options, done) })) as never);
  });
  afterEach(() => sent.mockRestore());

  it("asks for a WebP of a sensible size and tells the caller it is one", async () => {
    const stored = await service().upload(file(JPG), "lead-ashrams");
    expect(stored).toMatchObject({ url: "https://res.test/x.webp", format: "webp", mimeType: "image/webp", kind: "image" });
    expect(sent.mock.calls[0][0]).toMatchObject({ format: "webp", folder: "movement-tracking/lead-ashrams", timeout: 60_000, transformation: [{ width: 2000, height: 2000, crop: "limit", quality: "auto:good" }] });
  });

  it("leaves documents and animations as they are", async () => {
    await service().upload(file(PDF, "application/pdf", "a.pdf"));
    await service().upload(file(GIF, "image/gif", "a.gif"));
    for (const [options] of sent.mock.calls) {
      expect(options.format).toBeUndefined();
      expect(options.transformation).toBeUndefined();
    }
  });

  it("stops asking after five failures in a row and says so", async () => {
    answer = (_options, done) => done({ message: "Request Timeout", http_code: 499 });
    const uploads = service();
    for (let i = 0; i < 5; i++) await expect(uploads.upload(file(JPG))).rejects.toMatchObject({ status: 502 });
    await expect(uploads.upload(file(JPG))).rejects.toMatchObject({ status: 503, message: expect.stringContaining("try again in a minute") });
    expect(sent).toHaveBeenCalledTimes(5);
  });

  it("a photo Cloudinary refuses does not stop the uploads of others", async () => {
    answer = (_options, done) => done({ message: "Invalid image file", http_code: 400 });
    const uploads = service();
    for (let i = 0; i < 7; i++) await expect(uploads.upload(file(JPG))).rejects.toMatchObject({ status: 502, message: "File upload failed: Invalid image file" });
    expect(sent).toHaveBeenCalledTimes(7);
  });
});
