import "reflect-metadata";
import { plainToInstance } from "class-transformer";
import { validateSync } from "class-validator";
import { ResetLeadUserPasswordDto } from "../../lead-collection/presentation/dtos/lead-user.dto";
import { ChangePasswordDto, EcoLoginDto } from "./auth.dto";

const valid = <T extends object>(dto: new () => T, body: object) => validateSync(plainToInstance(dto, body)).length === 0;

describe("staff password rule", () => {
  it.each([["123", false], ["1111", true], ["12345", true], ["123456", true], ["abcd", true], ["1234567", false]])("new password %s -> %s", (password, ok) => {
    expect(valid(ChangePasswordDto, { currentPassword: "x", newPassword: password })).toBe(ok);
    expect(valid(ResetLeadUserPasswordDto, { password })).toBe(ok);
  });

  it("still accepts an older, longer password at sign-in and as the current password", () => {
    expect(valid(EcoLoginDto, { identifier: "9876500001", password: "Old-Agent-Pass-1" })).toBe(true);
    expect(valid(ChangePasswordDto, { currentPassword: "Old-Agent-Pass-1", newPassword: "1234" })).toBe(true);
  });
});
