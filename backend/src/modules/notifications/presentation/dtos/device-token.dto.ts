import { ApiProperty, ApiPropertyOptional } from "@nestjs/swagger";
import { Transform, Type } from "class-transformer";
import { ArrayMaxSize, IsArray, IsBoolean, IsIn, IsInt, IsOptional, IsString, Matches, Max, MaxLength, Min, MinLength } from "class-validator";

const trim = ({ value }: { value: unknown }) => (typeof value === "string" ? value.trim() : value);
/** FCM tokens: URL-safe base64 plus ':' separators. */
const FCM_TOKEN_RE = /^[A-Za-z0-9_:\-.]+$/;
const PLATFORMS = ["android", "ios"];

/** Movement Tracking field app: this phone's FCM token. */
export class RegisterDeviceTokenDto {
  @ApiProperty() @Transform(trim) @IsString() @MinLength(20) @MaxLength(4096) @Matches(FCM_TOKEN_RE, { message: "fcmToken is not a valid FCM token" }) fcmToken!: string;
  @ApiPropertyOptional({ enum: PLATFORMS }) @IsOptional() @IsIn(PLATFORMS) platform?: "android" | "ios";
}

export class RefreshDeviceTokenDto extends RegisterDeviceTokenDto {
  @ApiPropertyOptional({ description: "The token being replaced" })
  @IsOptional() @Transform(trim) @IsString() @MinLength(20) @MaxLength(4096) @Matches(FCM_TOKEN_RE, { message: "oldToken is not a valid FCM token" }) oldToken?: string;
}

export class RemoveDeviceTokenDto {
  @ApiProperty() @Transform(trim) @IsString() @MinLength(20) @MaxLength(4096) @Matches(FCM_TOKEN_RE, { message: "fcmToken is not a valid FCM token" }) fcmToken!: string;
}

export class CreateAnnouncementDto {
  @ApiProperty() @Transform(trim) @IsString() @MinLength(1) @MaxLength(200) title!: string;
  @ApiPropertyOptional() @IsOptional() @Transform(trim) @IsString() @MaxLength(2000) body?: string;
  @ApiPropertyOptional({ type: [String], description: "Only these roles (empty = everyone)" })
  @IsOptional() @IsArray() @ArrayMaxSize(20) @IsString({ each: true }) @MaxLength(40, { each: true }) roles?: string[];
}

export class SimplePageDto {
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) page?: number;
  @IsOptional() @Type(() => Number) @IsInt() @Min(1) @Max(100) limit?: number;
  @IsOptional() @Transform(({ value }) => value === true || value === "true") @IsBoolean() unread?: boolean;
}
