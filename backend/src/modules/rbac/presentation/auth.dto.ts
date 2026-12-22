import { Transform } from "class-transformer";
import { IsNotEmpty, IsString, Matches, MaxLength, MinLength } from "class-validator";

const trim = ({ value }: { value: unknown }) => (typeof value === "string" ? value.trim() : value);

/**
 * The only rule for a new staff, distributor or customer password: 4 to 6 characters, of any kind.
 * Super Admins and the platform owner have their own rule: at least 6 characters, with no short maximum.
 */
export const PASSWORD_RULES = { min: 4, max: 6 };
/** Limit when checking an existing password: ones set under the older, longer rule keep working (bcrypt reads at most 72 bytes). */
const EXISTING_PASSWORD_MAX = 72;

export class EcoLoginDto {
  /** Email address or 10-digit mobile number. */
  @Transform(trim) @IsString() @IsNotEmpty() @MaxLength(120) identifier!: string;
  @IsString() @IsNotEmpty() @MaxLength(EXISTING_PASSWORD_MAX) password!: string;
}

export class ForgotPasswordDto {
  @Transform(trim) @IsString() @IsNotEmpty() @MaxLength(120) identifier!: string;
}

export class ResetPasswordDto {
  @Transform(trim) @IsString() @IsNotEmpty() @MaxLength(120) identifier!: string;
  @Transform(trim) @Matches(/^\d{4,8}$/, { message: "code must be the digits you received" }) otp!: string;
  @IsString() @MinLength(PASSWORD_RULES.min) @MaxLength(PASSWORD_RULES.max) newPassword!: string;
}

export class ChangePasswordDto {
  @IsString() @IsNotEmpty() @MaxLength(EXISTING_PASSWORD_MAX) currentPassword!: string;
  @IsString() @MinLength(PASSWORD_RULES.min) @MaxLength(PASSWORD_RULES.max) newPassword!: string;
}
