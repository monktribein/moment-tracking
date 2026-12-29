import { ArrayMaxSize, IsArray, IsEmail, IsIn, IsInt, IsNotEmpty, IsOptional, IsString, Matches, Max, MaxLength, Min, MinLength, ValidateIf } from "class-validator";
import { IsEntityId } from "../../../common/decorators/is-entity-id.decorator";
import { PageQueryDto } from "../../../common/eco/pagination";
import { IsDay, Trim } from "../../../common/eco/params";
import { PASSWORD_RULES } from "../../rbac/presentation/auth.dto";
import { COMPLAINT_CATEGORIES, COMPLAINT_STATUSES } from "../domain/complaint-state";

export class RegisterCustomerDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(120) name!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(20) mobile!: string;
  @IsString() @MinLength(PASSWORD_RULES.min) @MaxLength(PASSWORD_RULES.max) password!: string;
  @Trim() @IsOptional() @IsEmail() @MaxLength(120) email?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(300) address?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) city?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) state?: string;
  @Trim() @IsOptional() @Matches(/^\d{6}$/, { message: "pin must be 6 digits" }) pin?: string;
  /** Which company's customer app this is. Optional when the platform has a single company or CUSTOMER_COMPANY_ID is set. */
  @IsOptional() @IsEntityId() companyId?: string;
}

/** The customer changes their own details. Only what is sent changes; an empty text clears it (not the name). */
export class UpdateMyProfileDto {
  @Trim() @ValidateIf((o) => o.name !== undefined) @IsString() @IsNotEmpty() @MaxLength(120) name?: string;
  @Trim() @ValidateIf((o) => o.email !== undefined && o.email !== "") @IsEmail() @MaxLength(120) email?: string;
  @Trim() @ValidateIf((o) => o.address !== undefined) @IsString() @MaxLength(300) address?: string;
  @Trim() @ValidateIf((o) => o.city !== undefined) @IsString() @MaxLength(80) city?: string;
  @Trim() @ValidateIf((o) => o.state !== undefined) @IsString() @MaxLength(80) state?: string;
  @Trim() @ValidateIf((o) => o.pin !== undefined && o.pin !== "") @Matches(/^\d{6}$/, { message: "pin must be 6 digits" }) pin?: string;
}

export class DeleteMyAccountDto {
  @IsString() @IsNotEmpty() @MaxLength(200) password!: string;
}

export class DeleteAccountDto extends DeleteMyAccountDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(20) mobile!: string;
}

export class VerifyMobileDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(20) mobile!: string;
  @Trim() @Matches(/^\d{4,8}$/, { message: "code must be the digits you received" }) otp!: string;
}

export class CustomerProductDto {
  @IsIn(["inverter", "battery"]) category!: "inverter" | "battery";
  @Trim() @IsString() @IsNotEmpty() @MaxLength(80) model!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(80) serialNo!: string;
  @IsOptional() @IsDay() purchaseDate?: string;
  @IsOptional() @IsEntityId() distributorId?: string;
  /** Key from POST /uploads (scope "warranty"): warranty card or purchase proof. */
  @Trim() @IsOptional() @IsString() @MaxLength(300) proofKey?: string;
}

export class AdminCreateCustomerDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(120) name!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(20) mobile!: string;
  @IsOptional() @IsString() @MinLength(PASSWORD_RULES.min) @MaxLength(PASSWORD_RULES.max) password?: string;
  @Trim() @IsOptional() @IsEmail() @MaxLength(120) email?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(300) address?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) city?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) state?: string;
  @Trim() @IsOptional() @Matches(/^\d{6}$/, { message: "pin must be 6 digits" }) pin?: string;
}

export class WarrantyReviewDto {
  @IsIn(["eligible", "not_eligible"]) status!: "eligible" | "not_eligible";
  /** Left out on approval: worked out from the purchase date and the model's warranty period. */
  @IsOptional() @IsDay() warrantyEndDate?: string;
  /** The date on the bill, when it differs from what the customer entered. */
  @IsOptional() @IsDay() purchaseDate?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(500) note?: string;
}

export class WarrantyBillDto {
  /** Key from POST /uploads (scope "warranty"): a photo of the purchase bill. */
  @Trim() @IsString() @IsNotEmpty() @MaxLength(300) billKey!: string;
}

/** The customer's rating of the finished service: 1-5 stars and, if they like, a few lines. */
export class ComplaintFeedbackDto {
  @IsInt() @Min(1) @Max(5) rating!: number;
  @Trim() @IsOptional() @IsString() @MaxLength(1000) comment?: string;
}

export class CreateComplaintDto {
  @IsEntityId() customerProductId!: string;
  @IsIn([...COMPLAINT_CATEGORIES]) category!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(2000) description!: string;
  @IsOptional() @IsArray() @ArrayMaxSize(5) @IsString({ each: true }) @MaxLength(300, { each: true }) photos?: string[];
  @Trim() @IsOptional() @IsString() @MaxLength(300) warrantyProofKey?: string;
  /** Defaults to the address on the customer's profile. */
  @Trim() @IsOptional() @IsString() @MaxLength(300) serviceAddress?: string;
  /** Defaults to the customer's mobile. */
  @Trim() @IsOptional() @IsString() @MaxLength(40) contact?: string;
}

/** A distributor or dealer raises a complaint for their customer. */
export class CreateCustomerComplaintDto {
  @Trim() @IsString() @IsNotEmpty() @MaxLength(120) customerName!: string;
  /** The rating request and the closing OTP go to this WhatsApp number. */
  @Trim() @IsString() @IsNotEmpty() @MaxLength(20) customerMobile!: string;
  @IsIn(["inverter", "battery"]) productCategory!: "inverter" | "battery";
  @Trim() @IsString() @IsNotEmpty() @MaxLength(80) model!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(80) serialNo!: string;
  @IsOptional() @IsDay() purchaseDate?: string;
  @IsIn([...COMPLAINT_CATEGORIES]) category!: string;
  @Trim() @IsString() @IsNotEmpty() @MaxLength(2000) description!: string;
  @IsOptional() @IsArray() @ArrayMaxSize(5) @IsString({ each: true }) @MaxLength(300, { each: true }) photos?: string[];
  @Trim() @IsString() @IsNotEmpty() @MaxLength(300) serviceAddress!: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) city?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(80) state?: string;
  @Trim() @IsOptional() @Matches(/^\d{6}$/, { message: "pin must be 6 digits" }) pin?: string;
  @Trim() @IsOptional() @IsString() @MaxLength(40) contact?: string;
}

/** The signed part of the rating link: <complaint id>.<signature>. */
export class RatingTokenParam {
  @Matches(/^[A-Za-z0-9]{8,40}\.[A-Za-z0-9_-]{32}$/, { message: "This rating link is not valid" }) token!: string;
}

export class CustomerQueryDto extends PageQueryDto {}

export class CustomerProductQueryDto extends PageQueryDto {
  @IsOptional() @IsEntityId() customerId?: string;
  @IsOptional() @IsIn(["inverter", "battery"]) category?: string;
  @IsOptional() @IsIn(["pending", "eligible", "not_eligible"]) warrantyStatus?: string;
  @IsOptional() @IsIn(["active", "expired", "pending", "not_covered"]) warrantyState?: string;
  /** Only the bills waiting to be checked. */
  @IsOptional() @IsIn(["bill_review"]) warrantyReason?: string;
}

export class ComplaintQueryDto extends PageQueryDto {
  @IsOptional() @IsIn([...COMPLAINT_STATUSES]) status?: string;
  @IsOptional() @IsIn([...COMPLAINT_CATEGORIES]) category?: string;
  @IsOptional() @IsEntityId() customerId?: string;
  @IsOptional() @IsEntityId() engineerId?: string;
  @IsOptional() @IsDay() from?: string;
  @IsOptional() @IsDay() to?: string;
  /** Engineer app "Today" tab: jobs whose visit is scheduled for this day. */
  @IsOptional() @IsDay() scheduledDate?: string;
}
