import { IsEmail, IsString, MaxLength, MinLength } from "class-validator";

export class AdminLoginDto {
  @IsEmail() @MaxLength(160) email!: string;
  @IsString() @MinLength(1) @MaxLength(128) password!: string;
}

/** A Super Admin with more than one company moves their session to another of them. */
export class SwitchAdminCompanyDto {
  @IsString() @MinLength(1) @MaxLength(64) companyId!: string;
}

export class ChangeAdminPasswordDto {
  @IsString() @MinLength(1) @MaxLength(128) currentPassword!: string;
  @IsString() @MinLength(10) @MaxLength(128) newPassword!: string;
}
