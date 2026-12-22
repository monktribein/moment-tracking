import { Type } from "class-transformer";
import { IsInt, IsNumber, IsOptional, Matches, Max, Min } from "class-validator";
import { IsEntityId } from "../../../common/decorators/is-entity-id.decorator";
import { MONTH_RE } from "../../../common/eco/http";
import { IsDay } from "../../../common/eco/params";

export class WeeklyPerformanceQueryDto {
  /** The last day of the 7 (default: yesterday in India). */
  @IsOptional() @IsDay() to?: string;
}

/** Monthly numbers; what is left out keeps its saved value. */
export class UpsertPerformanceTargetDto {
  @Matches(MONTH_RE, { message: "month must be YYYY-MM" }) month!: string;
  @IsEntityId() employeeId!: string;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(1000000) targetUnits?: number;
  @IsOptional() @Type(() => Number) @IsNumber({ maxDecimalPlaces: 2 }) @Min(0) @Max(1000000000) targetAmount?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(10000) targetVisits?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(10000) targetLeads?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(10000) targetCalls?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(10000) targetJobs?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(31) targetAttendance?: number;
}
