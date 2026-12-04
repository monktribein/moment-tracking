import { Transform, Type } from "class-transformer";
import { ArrayMaxSize, IsArray, IsEmail, IsIn, IsInt, IsISO8601, IsNotEmpty, IsNumber, IsOptional, IsString, Matches, Max, MaxLength, Min, ValidateNested } from "class-validator";
import { IsEntityId } from "../../../common/decorators/is-entity-id.decorator";
import { PageQueryDto } from "../../../common/eco/pagination";
import { IsDay, Trim } from "../../../common/eco/params";
import { COMPLAINT_CATEGORIES } from "../../customers-complaints/domain/complaint-state";

export class CreateVisitDto {
  @IsEntityId() distributorId!: string;
  @IsEntityId() employeeId!: string;
  @IsDay() visitDate!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(300) purpose?: string;
  @IsOptional() @IsIn(["low", "normal", "high", "urgent"]) priority?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(1000) instructions?: string;
}

export class CheckInDto {
  @Type(() => Number) @IsNumber() @Min(-90) @Max(90) lat!: number;
  @Type(() => Number) @IsNumber() @Min(-180) @Max(180) lng!: number;
  @IsOptional() @Type(() => Number) @IsNumber() @Min(0) accuracy?: number;
  /** The phone's clock; used only when within 10 minutes of the server's. */
  @IsOptional() @IsISO8601() timestamp?: string;
}

export class ProductRequirementDto {
  @IsOptional() @IsEntityId() productId?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(160) productName?: string;
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(100000) quantity?: number;
  @Trim() @IsOptional() @IsString() @MaxLength(300) note?: string;
}

export class VisitReportDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(4000) notes!: string;
  @IsOptional() @IsIn(["en", "hi", "hi-en"]) transcriptLang?: "en" | "hi" | "hi-en";
  /** Keys returned by POST /uploads (scope "photo"). */
  @IsOptional() @IsArray() @ArrayMaxSize(10) @IsString({ each: true }) @MaxLength(300, { each: true }) photos?: string[];
  @IsOptional() @IsArray() @ArrayMaxSize(50) @ValidateNested({ each: true }) @Type(() => ProductRequirementDto) productRequirements?: ProductRequirementDto[];
  @IsOptional() @IsDay() nextFollowupDate?: string;
}

export class ReasonDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(300) reason!: string;
}

export class RescheduleDto extends ReasonDto {
  @IsDay() visitDate!: string;
  @IsOptional() @IsEntityId() employeeId?: string;
}

export class VisitQueryDto extends PageQueryDto {
  @IsOptional() @IsIn(["scheduled", "checked_in", "report_submitted", "completed", "cancelled", "rescheduled"]) status?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
  @IsOptional() @IsEntityId() distributorId?: string;
  @IsOptional() @IsDay() from?: string;
  @IsOptional() @IsDay() to?: string;
}

export class CreateFollowupDto {
  @IsEntityId() distributorId!: string;
  @IsIn(["visit", "call", "lead"]) source!: "visit" | "call" | "lead";
  @IsOptional() @IsEntityId() visitId?: string;
  @IsOptional() @IsEntityId() callLogId?: string;
  @IsOptional() @IsEntityId() leadId?: string;
  @IsDay() dueDate!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(1000) notes?: string;
  /** Managers may create follow-ups for another employee. */
  @IsOptional() @IsEntityId() employeeId?: string;
}

export class FollowupQueryDto extends PageQueryDto {
  @IsOptional() @IsIn(["pending", "done", "cancelled"]) status?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
  @IsOptional() @IsEntityId() distributorId?: string;
  @IsOptional() @IsDay() from?: string;
  @IsOptional() @IsDay() to?: string;
  /** true: only pending follow-ups whose due date has passed. */
  @IsOptional() @Transform(({ value }) => value === true || value === "true") overdue?: boolean;
}

export class CreateCallLogDto {
  @IsEntityId() distributorId!: string;
  @IsIn(["in", "out"]) direction!: "in" | "out";
  @Trim() @IsOptional() @IsString() @MaxLength(120) outcome?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(2000) notes?: string;
  @IsOptional() @IsDay() nextFollowupDate?: string;
  @IsOptional() @IsISO8601() calledAt?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
}

export class CallLogQueryDto extends PageQueryDto {
  @IsOptional() @IsEntityId() employeeId?: string;
  @IsOptional() @IsEntityId() distributorId?: string;
  @IsOptional() @IsIn(["in", "out"]) direction?: string;
  @IsOptional() @IsDay() from?: string;
  @IsOptional() @IsDay() to?: string;
}

export class CreateSalesLeadDto {
  @IsOptional() @IsEntityId() distributorId?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(160) name?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(120) contactPerson?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(20) mobile?: string;
  @Trim() @IsOptional() @IsEmail() @MaxLength(120) email?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(300) address?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) city?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) state?: string;
  @IsOptional() @IsIn(["Interested", "Not Interested", "Follow-up Required"]) interest?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(2000) notes?: string;
  @IsOptional() @IsEntityId() assignedAgentId?: string;
}

export class SalesLeadQueryDto extends PageQueryDto {
  @IsOptional() @IsIn(["pending", "approved", "rejected", "converted"]) status?: string;
  @IsOptional() @IsIn(["Interested", "Not Interested", "Follow-up Required"]) interest?: string;
  @IsOptional() @IsEntityId() assignedAgentId?: string;
  @IsOptional() @IsEntityId() distributorId?: string;
}

export class AssignSalesLeadDto {
  @IsEntityId() employeeId!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(500) notes?: string;
}

export class UpdateSalesLeadStatusDto {
  @IsIn(["pending", "approved", "rejected", "converted"]) status!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(500) notes?: string;
}

export class LeadServiceRequestDto {
  @IsIn(["inverter", "battery"]) productCategory!: "inverter" | "battery";
  @Trim() @IsString() @IsNotEmpty() @MaxLength(80) model!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) serialNo?: string;
  @IsIn([...COMPLAINT_CATEGORIES]) category!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(2000) description!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(120) customerName?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(20) mobile?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(300) serviceAddress?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) city?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) state?: string;
}

const TARGET_MONTH = /^\d{4}-(0[1-9]|1[0-2])$/;

export class TargetQueryDto {
  @IsOptional() @Matches(TARGET_MONTH, { message: "month must be YYYY-MM" }) month?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
}

export class UpsertTargetDto {
  @Matches(TARGET_MONTH, { message: "month must be YYYY-MM" }) month!: string;
  @IsEntityId() employeeId!: string;
  @Type(() => Number) @IsInt() @Min(0) @Max(1000000) targetUnits!: number;
  @Type(() => Number) @IsNumber({ maxDecimalPlaces: 2 }) @Min(0) @Max(1000000000) targetAmount!: number;
  @Type(() => Number) @IsInt() @Min(0) @Max(10000) targetVisits!: number;
  @Type(() => Number) @IsInt() @Min(0) @Max(10000) targetLeads!: number;
  @Trim() @IsOptional() @IsString() @MaxLength(300) notes?: string;
}

