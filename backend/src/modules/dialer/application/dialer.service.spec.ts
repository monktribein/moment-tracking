import { BadRequestException } from "@nestjs/common";
import { csvEscape, maskPhone, normalizePhone } from "./dialer.service";

describe("Dialer phone helpers", () => {
  it("normalizes 10-digit and +91 numbers", () => {
    expect(normalizePhone("9876543210")).toBe("9876543210");
    expect(normalizePhone("+91 98765-43210")).toBe("9876543210");
    expect(normalizePhone("919876543210")).toBe("9876543210");
  });

  it("rejects short or invalid numbers", () => {
    expect(() => normalizePhone("12345")).toThrow(BadRequestException);
    expect(() => normalizePhone("1234567890123456")).toThrow(BadRequestException);
  });

  it("masks phone numbers leaving only last 4 digits", () => {
    expect(maskPhone("9876543210")).toBe("******3210");
    expect(maskPhone("1234")).toBe("****");
  });

  it("escapes CSV formula prefixes safely", () => {
    expect(csvEscape("=CMD()")).toBe(`"'=CMD()"`);
    expect(csvEscape("+919876543210")).toBe(`"'+919876543210"`);
    expect(csvEscape('Hello "World"')).toBe(`"Hello ""World"""`);
  });
});
