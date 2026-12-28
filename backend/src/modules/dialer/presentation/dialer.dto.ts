import { Type } from "class-transformer";
import {
  ArrayMaxSize,
  IsArray,
  IsBoolean,
  IsIn,
  IsInt,
  IsISO8601,
  IsNotEmpty,
  IsObject,
  IsOptional,
  IsString,
  Matches,
  Max,
  MaxLength,
  Min,
  ValidateNested,
} from "class-validator";
import { IsEntityId } from "../../../common/decorators/is-entity-id.decorator";
import { PageQueryDto } from "../../../common/eco/pagination";
import { Trim } from "../../../common/eco/params";

const HHMM = /^([01]\d|2[0-3]):[0-5]\d$/;

export const DIALER_PURPOSES = ["sales", "followup", "service", "survey"] as const;
export const DIALER_CAMPAIGN_STATUSES = ["active", "paused", "closed"] as const;
export const DIALER_DISPOSITIONS = [
  "interested",
  "not_interested",
  "follow_up",
  "wrong_number",
  "no_response",
  "dnc_request",
  "converted_reported",
  "other",
] as const;

export const DIALER_TECH_RESULTS = [
  "connected_evidence",
  "no_connect_evidence",
  "busy",
  "missed",
  "failed",
  "unknown",
] as const;

export class CreateCampaignDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(120) name!: string;
  @IsOptional() @IsIn(DIALER_PURPOSES) purpose?: (typeof DIALER_PURPOSES)[number];
  @IsOptional() @IsIn(["manual", "round_robin"]) assignmentMode?: "manual" | "round_robin";
  @IsOptional() @Matches(HHMM, { message: "callWindowStart must be HH:MM" }) callWindowStart?: string;
  @IsOptional() @Matches(HHMM, { message: "callWindowEnd must be HH:MM" }) callWindowEnd?: string;
  @IsOptional() @IsBoolean() allowManualDial?: boolean;
  @IsOptional() @IsBoolean() maskNumbers?: boolean;
  @IsOptional() @IsBoolean() enableSequentialDial?: boolean;
  @IsOptional() @Type(() => Number) @IsInt() @Min(3) @Max(5) sequentialCountdownSec?: number;
  @IsOptional() @IsBoolean() enableRecording?: boolean;
}

export class UpdateCampaignDto {
  @Trim() @IsOptional() @IsString() @IsNotEmpty() @MaxLength(120) name?: string;
  @IsOptional() @IsIn(DIALER_CAMPAIGN_STATUSES) status?: (typeof DIALER_CAMPAIGN_STATUSES)[number];
  @IsOptional() @IsIn(["manual", "round_robin"]) assignmentMode?: "manual" | "round_robin";
  @IsOptional() @Matches(HHMM, { message: "callWindowStart must be HH:MM" }) callWindowStart?: string;
  @IsOptional() @Matches(HHMM, { message: "callWindowEnd must be HH:MM" }) callWindowEnd?: string;
  @IsOptional() @IsBoolean() allowManualDial?: boolean;
  @IsOptional() @IsBoolean() maskNumbers?: boolean;
  @IsOptional() @IsBoolean() enableSequentialDial?: boolean;
  @IsOptional() @Type(() => Number) @IsInt() @Min(3) @Max(5) sequentialCountdownSec?: number;
  @IsOptional() @IsBoolean() enableRecording?: boolean;
}

export class DialerLeadItemDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(120) name!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(20) phone!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) city?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) category?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(60) source?: string;
  @IsOptional() @IsEntityId() distributorId?: string;
  @IsOptional() @IsEntityId() assignedEmployeeId?: string;
}

export class ImportDialerLeadsDto {
  @IsEntityId() campaignId!: string;
  @IsArray() @ArrayMaxSize(500) @ValidateNested({ each: true }) @Type(() => DialerLeadItemDto) leads!: DialerLeadItemDto[];
}

export class AssignDialerLeadsDto {
  @IsArray() @ArrayMaxSize(500) @IsEntityId({ each: true }) leadIds!: string[];
  @IsIn(["manual", "round_robin"]) mode!: "manual" | "round_robin";
  @IsArray() @ArrayMaxSize(100) @IsEntityId({ each: true }) employeeIds!: string[];
}

export class DialerLeadQueryDto extends PageQueryDto {
  @IsOptional() @IsEntityId() campaignId?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
  @IsOptional() @IsString() @MaxLength(30) status?: string;
}

export class CreateDncDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(20) phone!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(240) reason?: string;
}

export class AuthorizeCallDto {
  @IsOptional() @IsEntityId() leadId?: string;
  @IsOptional() @IsEntityId() campaignId?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(20) phone?: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(64) attemptId!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) deviceId?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(120) simAccountId?: string;
  @IsIn(["assigned", "manual"]) origin!: "assigned" | "manual";
}

export class ConsumePermitDto {
  @Trim() @IsOptional() @IsString() @MaxLength(80) deviceId?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(120) simAccountId?: string;
}

export class SyncCallEventDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(64) eventId!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(64) attemptId!: string;
  @Type(() => Number) @IsInt() @Min(0) localSeq!: number;
  @IsIn(["CALL_LAUNCHED", "CALL_OBSERVED", "CALL_ENDED", "CALL_FAILED", "CALL_CANCELLED"]) eventType!: string;
  @IsISO8601() capturedAt!: string;
  @IsOptional() @IsObject() payload?: Record<string, unknown>;
}

export class SyncEventsBatchDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(80) deviceId!: string;
  @IsArray() @ArrayMaxSize(100) @ValidateNested({ each: true }) @Type(() => SyncCallEventDto) events!: SyncCallEventDto[];
}

export class SaveDispositionDto {
  @IsIn(DIALER_DISPOSITIONS) dispositionCode!: (typeof DIALER_DISPOSITIONS)[number];
  @IsOptional() @IsIn(DIALER_TECH_RESULTS) technicalResult?: (typeof DIALER_TECH_RESULTS)[number];
  @Trim() @IsOptional() @IsString() @MaxLength(2000) notes?: string;
  @IsOptional() @Type(() => Number) @IsInt() @Min(0) @Max(86400) durationSec?: number;
  @IsOptional() @IsISO8601() nextFollowupAt?: string;
}

export class DialerCallQueryDto extends PageQueryDto {
  @IsOptional() @IsEntityId() campaignId?: string;
  @IsOptional() @IsEntityId() employeeId?: string;
  @IsOptional() @IsIn(DIALER_DISPOSITIONS) dispositionCode?: string;
  @IsOptional() @IsISO8601() from?: string;
  @IsOptional() @IsISO8601() to?: string;
}

export class PresenceHeartbeatDto {
  @IsIn(["online", "idle", "on_call", "break", "offline"]) status!: "online" | "idle" | "on_call" | "break" | "offline";
  @Trim() @IsOptional() @IsString() @MaxLength(64) activeAttemptId?: string;
}

export class CreatePipelineDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(100) name!: string;
}

export class CreateOpportunityDto {
  @IsEntityId() pipelineId!: string;
  @IsOptional() @IsEntityId() leadId?: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(160) title!: string;
  @Type(() => Number) @Min(0) amount!: number;
  @Trim() @IsOptional() @IsString() @MaxLength(3) currency?: string;
}

export class UpdateOpportunityStageDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(40) stageCode!: string;
  @IsOptional() @IsIn(["open", "won", "lost"]) status?: "open" | "won" | "lost";
  @Trim() @IsOptional() @IsString() @MaxLength(100) wonRef?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(300) lostReason?: string;
}

export class SaveRecordingDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(300) objectKey!: string;
  @Type(() => Number) @IsInt() @Min(0) @Max(86400) durationSec!: number;
  @IsBoolean() consentConfirmed!: boolean;
}
