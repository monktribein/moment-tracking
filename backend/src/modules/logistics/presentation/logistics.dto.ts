import { Transform } from "class-transformer";
import { IsBoolean, IsIn, IsNotEmpty, IsOptional, IsString, Matches, MaxLength } from "class-validator";
import { IsEntityId } from "../../../common/decorators/is-entity-id.decorator";
import { PageQueryDto } from "../../../common/eco/pagination";
import { DAY, Trim } from "../../../common/eco/params";
import { SHIPMENT_STATUSES } from "../domain/shipment-state";

const bool = ({ value }: { value: unknown }) => value === true || value === "true";

export class ShipmentQueryDto extends PageQueryDto {
  @IsOptional() @IsIn([...SHIPMENT_STATUSES]) status?: string;
  @IsOptional() @IsEntityId() assignedTo?: string;
  @IsOptional() @IsEntityId() distributorId?: string;
  /** Only shipments assigned to me. */
  @IsOptional() @Transform(bool) @IsBoolean() mine?: boolean;
  /** Only shipments nobody has taken yet. */
  @IsOptional() @Transform(bool) @IsBoolean() unassigned?: boolean;
  @IsOptional() @Matches(DAY, { message: "from must be YYYY-MM-DD" }) from?: string;
  @IsOptional() @Matches(DAY, { message: "to must be YYYY-MM-DD" }) to?: string;
}

export class DispatchDto {
  @IsOptional() @Trim() @IsString() @MaxLength(120) transporter?: string;
  @IsOptional() @Trim() @IsString() @MaxLength(20) vehicleNo?: string;
  @IsOptional() @Trim() @IsString() @MaxLength(80) driverName?: string;
  @IsOptional() @Trim() @Matches(/^[6-9]\d{9}$/, { message: "driverPhone must be a 10-digit mobile number" }) driverPhone?: string;
  /** LR / AWB / docket number. */
  @IsOptional() @Trim() @IsString() @MaxLength(60) trackingNo?: string;
  @IsOptional() @Matches(DAY, { message: "expectedDate must be YYYY-MM-DD" }) expectedDate?: string;
  @IsOptional() @Trim() @IsString() @MaxLength(500) note?: string;
}

export class DeliverDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(120) receivedBy!: string;
  @IsOptional() @Trim() @IsString() @MaxLength(500) note?: string;
}

export class ReasonDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(500) reason!: string;
}

export class NoteDto {
  @IsOptional() @Trim() @IsString() @MaxLength(500) note?: string;
}

export class TransferDto {
  @IsEntityId() employeeId!: string;
  @IsOptional() @Trim() @IsString() @MaxLength(500) note?: string;
}

export class CreateShipmentDto {
  @IsEntityId() requestId!: string;
  @IsOptional() @Trim() @IsString() @MaxLength(500) note?: string;
}
