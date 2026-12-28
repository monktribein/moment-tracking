import { Transform } from "class-transformer";
import { IsBoolean, IsIn, IsInt, IsNotEmpty, IsNumber, IsOptional, IsString, Max, MaxLength, Min, ValidateIf } from "class-validator";
import { PageQueryDto } from "../../../common/eco/pagination";
import { Trim } from "../../../common/eco/params";

export class CreateProductDto {
  @Trim() @IsOptional() @IsString() @IsNotEmpty() @MaxLength(40) productCode?: string;
  @IsIn(["inverter", "battery"]) category!: "inverter" | "battery";
  @Trim() @IsString() @IsNotEmpty() @MaxLength(160) name!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(80) model!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(80) sku!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(1000) description?: string;
  /** Price in rupees (up to 2 decimals). Leave out for none. */
  @IsOptional() @IsNumber({ maxDecimalPlaces: 2, allowNaN: false, allowInfinity: false }) @Min(0) @Max(100_000_000) price?: number;
  /** Warranty period. With it, a claim made within 30 days of buying starts the warranty at once. */
  @IsOptional() @IsInt() @Min(1) @Max(240) warrantyMonths?: number;
}

export class UpdateProductDto {
  @IsOptional() @IsIn(["inverter", "battery"]) category?: "inverter" | "battery";
  @Trim() @IsOptional() @IsString() @IsNotEmpty() @MaxLength(160) name?: string;
  @Trim() @IsOptional() @IsString() @IsNotEmpty() @MaxLength(80) model?: string;
  @Trim() @IsOptional() @IsString() @IsNotEmpty() @MaxLength(80) sku?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(1000) description?: string;
  /** Price in rupees (up to 2 decimals); null removes it; left out keeps it. */
  @ValidateIf((o) => o.price !== null && o.price !== undefined) @IsNumber({ maxDecimalPlaces: 2, allowNaN: false, allowInfinity: false }) @Min(0) @Max(100_000_000) price?: number | null;
  /** null removes it; left out keeps it. */
  @ValidateIf((o) => o.warrantyMonths !== null && o.warrantyMonths !== undefined) @IsInt() @Min(1) @Max(240) warrantyMonths?: number | null;
}

export class SetActiveDto {
  @IsBoolean() isActive!: boolean;
}

export class ProductQueryDto extends PageQueryDto {
  @IsOptional() @IsIn(["inverter", "battery"]) category?: "inverter" | "battery";
  @IsOptional() @Transform(({ value }) => (value === undefined ? undefined : value === true || value === "true")) @IsBoolean() active?: boolean;
}
