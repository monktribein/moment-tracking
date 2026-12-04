import { PartialType } from "@nestjs/swagger";
import { Transform, Type } from "class-transformer";
import {
  ArrayMaxSize,
  ArrayUnique,
  IsArray,
  IsBoolean,
  IsEmail,
  IsIn,
  IsInt,
  IsISO8601,
  IsNotEmpty,
  IsNumber,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
  ValidateIf,
  ValidateNested,
} from "class-validator";
import { IsEntityId } from "../../../backend/src/common/decorators/is-entity-id.decorator";
import { MONTH_RE } from "../../../backend/src/common/eco/http";
import { PageQueryDto } from "../../../backend/src/common/eco/pagination";
import { IsDay, Trim } from "../../../backend/src/common/eco/params";
import { DOSAGE_FORMS, PARTY_TYPES, STOCKIST_KINDS, WORK_TYPES } from "../domain/pharma-rules";

const bool = ({ value }: { value: unknown }) => (value === "true" ? true : value === "false" ? false : value);
const IsMonth = () => Matches(MONTH_RE, { message: ({ property }) => `${property} must be a month as YYYY-MM` });
/** "" becomes null, so a field can be cleared. */
const blankToNull = ({ value }: { value: unknown }) => (typeof value === "string" ? (value.trim() === "" ? null : value.trim()) : value);
const Text = (max: number) => (target: object, key: string) => {
  Transform(blankToNull)(target, key);
  IsOptional()(target, key);
  IsString()(target, key);
  MaxLength(max)(target, key);
};
const Pin = () => (target: object, key: string) => {
  Transform(blankToNull)(target, key);
  IsOptional()(target, key);
  Matches(/^[0-9]{6}$/, { message: "PIN code must be 6 digits" })(target, key);
};
const Gstin = () => (target: object, key: string) => {
  Transform(({ value }) => (typeof value === "string" ? (value.trim() === "" ? null : value.trim().toUpperCase()) : value))(target, key);
  IsOptional()(target, key);
  Matches(/^[0-9A-Z]{15}$/, { message: "GSTIN must be 15 letters and digits" })(target, key);
};
const Email = () => (target: object, key: string) => {
  Transform(blankToNull)(target, key);
  IsOptional()(target, key);
  ValidateIf((o: Record<string, unknown>) => o[key] !== null)(target, key);
  IsEmail()(target, key);
  MaxLength(160)(target, key);
};
const Coordinate = (limit: number) => (target: object, key: string) => {
  IsOptional()(target, key);
  ValidateIf((o: Record<string, unknown>) => o[key] !== null)(target, key);
  Type(() => Number)(target, key);
  IsNumber()(target, key);
  Min(-limit)(target, key);
  Max(limit)(target, key);
};
const OptionalId = () => (target: object, key: string) => {
  Transform(blankToNull)(target, key);
  IsOptional()(target, key);
  ValidateIf((o: Record<string, unknown>) => o[key] !== null)(target, key);
  IsEntityId()(target, key);
};

// ------------------------------------------------------------------ masters
class AddressFields {
  @Text(500) address?: string | null;
  @Text(80) city?: string | null;
  @Text(80) state?: string | null;
  @Pin() pin?: string | null;
  /** Saved location of the clinic or shop (both or neither). */
  @Coordinate(90) lat?: number | null;
  @Coordinate(180) lng?: number | null;
  @OptionalId() assignedEmployeeId?: string | null;
  @Text(1000) notes?: string | null;
  @IsOptional() @IsBoolean() isActive?: boolean;
}

export class DoctorDto extends AddressFields {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(120) name!: string;
  @Text(120) qualification?: string | null;
  @Text(120) specialization?: string | null;
  @Text(160) clinicName?: string | null;
  @Text(60) registrationNo?: string | null;
  @Text(20) mobile?: string | null;
  @Email() email?: string | null;
  /** Company-defined class, e.g. A, B or C. */
  @Text(30) category?: string | null;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(31) visitsPerMonth?: number;
  @Text(80) preferredTime?: string | null;
}

export class UpdateDoctorDto extends PartialType(DoctorDto) {}

export class ChemistDto extends AddressFields {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(160) firmName!: string;
  @Text(120) contactPerson?: string | null;
  @Text(20) mobile?: string | null;
  @Email() email?: string | null;
  @Text(60) drugLicenceNo?: string | null;
  @Gstin() gstin?: string | null;
  @Text(30) category?: string | null;
  /** The stockist that supplies this chemist. */
  @OptionalId() stockistId?: string | null;
}

export class UpdateChemistDto extends PartialType(ChemistDto) {}

export class StockistDto extends AddressFields {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(160) firmName!: string;
  @IsOptional() @IsIn(STOCKIST_KINDS as unknown as string[]) kind?: string;
  @Text(120) contactPerson?: string | null;
  @Text(20) mobile?: string | null;
  @Email() email?: string | null;
  @Gstin() gstin?: string | null;
  @Text(60) drugLicenceNo?: string | null;
  @Text(120) territory?: string | null;
}

export class UpdateStockistDto extends PartialType(StockistDto) {}

export class PharmaProductDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(40) productCode!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(160) name!: string;
  @Text(500) composition?: string | null;
  @Text(80) strength?: string | null;
  @IsOptional() @IsIn(DOSAGE_FORMS as unknown as string[]) dosageForm?: string;
  @Text(120) therapeuticCategory?: string | null;
  @Text(80) packSize?: string | null;
  @IsOptional() @ValidateIf((o) => o.mrp !== null) @Type(() => Number) @IsNumber() @Min(0) @Max(10_000_000) mrp?: number | null;
  /** Price to retailer. */
  @IsOptional() @ValidateIf((o) => o.ptr !== null) @Type(() => Number) @IsNumber() @Min(0) @Max(10_000_000) ptr?: number | null;
  @Text(2000) description?: string | null;
  @IsOptional() @IsBoolean() isActive?: boolean;
}

export class UpdatePharmaProductDto extends PartialType(PharmaProductDto) {}

export class MasterQueryDto extends PageQueryDto {
  @IsOptional() @Transform(bool) @IsBoolean() active?: boolean;
  @IsOptional() @IsEntityId() assignedEmployeeId?: string;
  @IsOptional() @IsString() @MaxLength(80) city?: string;
  @IsOptional() @IsString() @MaxLength(30) category?: string;
  @IsOptional() @IsString() @MaxLength(120) specialization?: string;
  @IsOptional() @IsEntityId() stockistId?: string;
}

// ------------------------------------------------------------------ visits
export class SampleDto {
  @IsEntityId() productId!: string;
  @Type(() => Number) @IsInt() @Min(1) @Max(10_000) quantity!: number;
}

export class RecordVisitDto {
  @IsIn(PARTY_TYPES as unknown as string[]) partyType!: "doctor" | "chemist" | "stockist";
  /** The doctor, chemist or stockist visited. */
  @IsEntityId() partyId!: string;
  @Type(() => Number) @IsNumber() @Min(-90) @Max(90) lat!: number;
  @Type(() => Number) @IsNumber() @Min(-180) @Max(180) lng!: number;
  @IsOptional() @Type(() => Number) @IsNumber() @Min(0) accuracy?: number;
  /** The phone's clock; used only when within 10 minutes of the server's. */
  @IsOptional() @IsISO8601() timestamp?: string;
  /** Products discussed (detailed) on this call. */
  @IsOptional() @IsArray() @ArrayUnique() @ArrayMaxSize(30) @IsEntityId({ each: true }) productIds?: string[];
  @IsOptional() @IsArray() @ArrayMaxSize(30) @ValidateNested({ each: true }) @Type(() => SampleDto) samples?: SampleDto[];
  /** A manager who was on the call (joint field working). */
  @OptionalId() jointEmployeeId?: string | null;
  @Text(2000) feedback?: string | null;
  @IsOptional() @IsDay() nextFollowupDate?: string;
  /** A random id from the app; sending the same one again returns the visit already recorded. */
  @IsOptional() @IsString() @Matches(/^[A-Za-z0-9_-]{8,64}$/) clientRef?: string;
}

export class VisitQueryDto extends PageQueryDto {
  @IsOptional() @IsDay() from?: string;
  @IsOptional() @IsDay() to?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
  @IsOptional() @IsIn(PARTY_TYPES as unknown as string[]) partyType?: string;
  @IsOptional() @IsEntityId() doctorId?: string;
  @IsOptional() @IsEntityId() chemistId?: string;
  @IsOptional() @IsEntityId() stockistId?: string;
}

// ------------------------------------------------------------------ DCR
export class DcrDayQueryDto {
  @IsOptional() @IsDay() date?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
}

export class SubmitDcrDto {
  @IsDay() date!: string;
  @IsOptional() @IsIn(WORK_TYPES as unknown as string[]) workType?: string;
  @Text(200) area?: string | null;
  @Text(2000) remarks?: string | null;
}

export class DcrQueryDto extends PageQueryDto {
  @IsOptional() @IsDay() from?: string;
  @IsOptional() @IsDay() to?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
  @IsOptional() @IsIn(["submitted", "approved", "rejected"]) status?: string;
  /** Only reports the caller can approve (their team's, not their own). */
  @IsOptional() @Transform(bool) @IsBoolean() toReview?: boolean;
}

export class ReviewDto {
  @Trim() @IsOptional() @IsString() @MaxLength(500) note?: string;
}

export class RejectDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(500) note!: string;
}

// ------------------------------------------------------------------ tour plans
export class PlanDayDto {
  @IsDay() date!: string;
  @IsOptional() @IsIn(WORK_TYPES as unknown as string[]) workType?: string;
  @Text(200) area?: string | null;
  @IsOptional() @IsArray() @ArrayUnique() @ArrayMaxSize(40) @IsEntityId({ each: true }) doctorIds?: string[];
  @IsOptional() @IsArray() @ArrayUnique() @ArrayMaxSize(40) @IsEntityId({ each: true }) chemistIds?: string[];
  @IsOptional() @IsArray() @ArrayUnique() @ArrayMaxSize(20) @IsEntityId({ each: true }) stockistIds?: string[];
  @OptionalId() jointEmployeeId?: string | null;
  @Text(500) notes?: string | null;
}

export class SaveTourPlanDto {
  @IsMonth() month!: string;
  @IsArray() @ArrayMaxSize(31) @ValidateNested({ each: true }) @Type(() => PlanDayDto) days!: PlanDayDto[];
}

export class MonthQueryDto {
  @IsOptional() @IsMonth() month?: string;
}

export class TourPlanQueryDto extends PageQueryDto {
  @IsOptional() @IsMonth() month?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
  @IsOptional() @IsIn(["draft", "submitted", "approved", "rejected"]) status?: string;
  @IsOptional() @Transform(bool) @IsBoolean() toReview?: boolean;
}

export class DashboardQueryDto {
  @IsOptional() @IsDay() date?: string;
}
