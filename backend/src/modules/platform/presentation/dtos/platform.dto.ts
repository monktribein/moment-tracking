import { Transform, Type } from "class-transformer";
import { ArrayUnique, IsArray, IsEmail, IsIn, IsInt, IsOptional, IsString, Matches, Max, MaxLength, Min, MinLength, ValidateIf } from "class-validator";
import { ADMIN_STATUSES } from "../../../super-admin/domain/super-admin.constants";
import { COMPANY_MODULES, INDUSTRIES } from "../../domain/company-modules";
import { COMPANY_STATUSES, LOGO_INVALID_MESSAGE, LOGO_MAX_CHARS, LOGO_PATTERN } from "../../domain/platform.constants";

/** The logo as a data: URL (PNG, JPEG or WEBP); "" removes it. */
const Logo = () => (target: object, key: string) => {
  IsOptional()(target, key);
  IsString()(target, key);
  MaxLength(LOGO_MAX_CHARS, { message: LOGO_INVALID_MESSAGE })(target, key);
  ValidateIf((o: { logo?: string }) => o.logo !== "")(target, key);
  Matches(LOGO_PATTERN, { message: LOGO_INVALID_MESSAGE })(target, key);
};

const trim = ({ value }: { value: unknown }) => (typeof value === "string" ? value.trim() : value);

/** A new company together with its first Super Admin account. */
export class CreateCompanyDto {
  @Transform(trim) @IsString() @MinLength(2) @MaxLength(120) name!: string;
  @IsOptional() @Transform(trim) @IsString() @MaxLength(120) contactPerson?: string;
  /** Optional; "" means none. */
  @IsOptional() @Transform(trim) @ValidateIf((o) => o.contactEmail !== "") @IsEmail() @MaxLength(160) contactEmail?: string;
  @IsOptional() @Transform(trim) @IsString() @MaxLength(20) contactPhone?: string;
  @IsOptional() @Transform(trim) @IsString() @MaxLength(1000) notes?: string;

  /**
   * An existing Super Admin (of another company) who runs this company too: they switch between
   * their companies from their dashboard. Leave out to create a new Super Admin from adminName,
   * adminEmail and adminPassword instead.
   */
  @IsOptional() @IsString() @MaxLength(64) existingAdminId?: string;

  /** The company's new Super Admin: signs in to the dashboard with this email. Not with existingAdminId. */
  @ValidateIf((o) => !o.existingAdminId) @Transform(trim) @IsString() @MinLength(2) @MaxLength(120) adminName?: string;
  @ValidateIf((o) => !o.existingAdminId) @Transform(trim) @IsEmail() @MaxLength(160) adminEmail?: string;
  /** Leave out to have a strong temporary password generated (returned once). */
  @IsOptional() @IsString() @MinLength(6) @MaxLength(128) adminPassword?: string;

  /**
   * What the company does: "marketing" (default) or "pharma". It decides which modules,
   * pages and roles the company has, and cannot be changed later.
   */
  @IsOptional() @IsIn(INDUSTRIES as unknown as string[]) industry?: "marketing" | "pharma";

  /** The modules the company may use, from its industry's list. Leave out for all of them. */
  @IsOptional() @IsArray() @ArrayUnique() @IsIn(COMPANY_MODULES as unknown as string[], { each: true }) modules?: string[];

  @Logo() logo?: string;

  /**
   * The web name: the company's own sign-in page is the dashboard address + /<slug>.
   * Lower-case letters, digits and hyphens. Leave out to make one from the name.
   */
  @IsOptional() @Transform(({ value }) => (typeof value === "string" ? value.trim().toLowerCase() : value)) @IsString() @MaxLength(60) slug?: string;

  /** The company's own domain, e.g. indopride.com (a URL is reduced to its domain). Send "" to remove it. */
  @IsOptional() @IsString() @MaxLength(300) customDomain?: string;
}

export class UpdateCompanyDto {
  @IsOptional() @Transform(trim) @IsString() @MinLength(2) @MaxLength(120) name?: string;
  /** "suspended" signs out the company's Super Admins and staff and blocks their sign-in. */
  @IsOptional() @IsIn(COMPANY_STATUSES as unknown as string[]) status?: "active" | "suspended";
  @IsOptional() @Transform(trim) @IsString() @MaxLength(120) contactPerson?: string;
  /** Send "" to clear it. */
  @IsOptional() @Transform(trim) @ValidateIf((o) => o.contactEmail !== "") @IsEmail() @MaxLength(160) contactEmail?: string;
  @IsOptional() @Transform(trim) @IsString() @MaxLength(20) contactPhone?: string;
  @IsOptional() @Transform(trim) @IsString() @MaxLength(1000) notes?: string;
  /**
   * Every module the company may use; one left out is switched off for its Super Admins and
   * staff from their next request. Send [] to switch every module off.
   */
  @IsOptional() @IsArray() @ArrayUnique() @IsIn(COMPANY_MODULES as unknown as string[], { each: true }) modules?: string[];

  @Logo() logo?: string;

  /**
   * The web name: the company's own sign-in page is the dashboard address + /<slug>.
   * Lower-case letters, digits and hyphens. Leave out to make one from the name.
   */
  @IsOptional() @Transform(({ value }) => (typeof value === "string" ? value.trim().toLowerCase() : value)) @IsString() @MaxLength(60) slug?: string;

  /** The company's own domain, e.g. indopride.com (a URL is reduced to its domain). Send "" to remove it. */
  @IsOptional() @IsString() @MaxLength(300) customDomain?: string;
}

export class CompanyQueryDto {
  @IsOptional() @IsString() @MaxLength(120) search?: string;
  @IsOptional() @IsIn(COMPANY_STATUSES as unknown as string[]) status?: string;
  @IsOptional() @IsIn(INDUSTRIES as unknown as string[]) industry?: string;
  /** With `page` or `limit` the answer is one page and has `meta`; without them it is every company. */
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) page?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(100) limit?: number;
}

/** Another Super Admin for an existing company. */
export class CreateCompanyAdminDto {
  @Transform(trim) @IsString() @MinLength(2) @MaxLength(120) name!: string;
  @Transform(trim) @IsEmail() @MaxLength(160) email!: string;
  @IsOptional() @IsString() @MinLength(6) @MaxLength(128) password?: string;
}

/** Gives an existing Super Admin (of another company) this company too. */
export class LinkCompanyAdminDto {
  @IsString() @MinLength(1) @MaxLength(64) adminId!: string;
}

export class UpdateCompanyAdminDto {
  @IsOptional() @Transform(trim) @IsString() @MinLength(2) @MaxLength(120) name?: string;
  @IsOptional() @Transform(trim) @IsEmail() @MaxLength(160) email?: string;
  /** "suspended" signs the Super Admin out at once. */
  @IsOptional() @IsIn(ADMIN_STATUSES as unknown as string[]) status?: "active" | "suspended";
}

export class ResetCompanyAdminPasswordDto {
  /** Leave out to have a strong temporary password generated (returned once). */
  @IsOptional() @IsString() @MinLength(6) @MaxLength(128) password?: string;
}
