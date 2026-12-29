import { Body, Get, Headers, HttpCode, Param, Patch, Post, Query } from "@nestjs/common";
import { Throttle } from "@nestjs/throttler";
import { accountRateLimitTracker } from "../../../common/throttling/rate-limit-trackers";
import { ok, paged } from "../../../common/eco/http";
import { SelfIdempotent } from "../../../common/idempotency/idempotency.interceptor";
import { IdParam } from "../../../common/eco/params";
import type { Principal } from "../../rbac/domain/principal";
import { Actor, OpenRoute, Permissions, RequireModule, RequireRoles } from "../../rbac/presentation/decorators";
import { EcoController } from "../../rbac/presentation/eco-controller.decorator";
import { CustomerAccountService } from "../application/customer-account.service";
import { CustomersService } from "../application/customers.service";
import { AdminCreateCustomerDto, ComplaintFeedbackDto, ComplaintQueryDto, CreateComplaintDto, CreateCustomerComplaintDto, CustomerProductDto, CustomerProductQueryDto, CustomerQueryDto, DeleteAccountDto, DeleteMyAccountDto, RegisterCustomerDto, UpdateMyProfileDto, VerifyMobileDto, WarrantyBillDto, WarrantyReviewDto } from "./customers.dto";

const perMobile = (limit: number) => ({ default: { limit, ttl: 900_000, getTracker: accountRateLimitTracker("mobile") } });

@RequireModule("service")
@EcoController("customers", "Eco Sor - Customers")
export class CustomersController {
  constructor(
    private readonly customers: CustomersService,
    private readonly account: CustomerAccountService,
  ) {}

  /** Public. Creates the account and sends a WhatsApp code to the mobile number. */
  @Post("register")
  @OpenRoute()
  @Throttle(perMobile(5))
  async register(@Body() dto: RegisterCustomerDto) {
    return ok(await this.customers.register(dto));
  }

  /** Public. Confirms the WhatsApp code; the customer can sign in afterwards. */
  @Post("register/verify")
  @OpenRoute()
  @HttpCode(200)
  @Throttle(perMobile(10))
  async verify(@Body() dto: VerifyMobileDto) {
    return ok(await this.customers.verifyMobile(dto.mobile, dto.otp));
  }

  @Get("me")
  @RequireRoles("customer")
  @Permissions("customers.self")
  async me(@Actor() actor: Principal) {
    return ok(await this.customers.me(actor));
  }

  /** The customer's own name, email and address. */
  @Patch("me")
  @RequireRoles("customer")
  @Permissions("customers.self")
  async updateMe(@Actor() actor: Principal, @Body() dto: UpdateMyProfileDto) {
    await this.account.update(actor, dto);
    return ok(await this.customers.me(actor));
  }

  /** Deletes the signed-in customer's account for good; needs their password. */
  @Post("me/delete")
  @HttpCode(200)
  @RequireRoles("customer")
  @Permissions("customers.self")
  @Throttle({ default: { limit: 10, ttl: 900_000 } })
  async deleteMe(@Actor() actor: Principal, @Body() dto: DeleteMyAccountDto) {
    return ok(await this.account.deleteOwn(actor, dto.password));
  }

  /** Public, for the web page /delete-account: the same with mobile number and password, without the app. */
  @Post("delete-account")
  @OpenRoute()
  @HttpCode(200)
  @Throttle(perMobile(5))
  async deleteAccount(@Body() dto: DeleteAccountDto) {
    return ok(await this.account.deleteByLogin(dto.mobile, dto.password));
  }

  @Get()
  @Permissions("customers.manage")
  async list(@Actor() actor: Principal, @Query() query: CustomerQueryDto) {
    const r = await this.customers.listCustomers(actor, query);
    return { ...paged(r.items, r.page, r.limit, r.total), summary: r.summary };
  }

  @Post()
  @Permissions("customers.manage")
  async create(@Actor() actor: Principal, @Body() dto: AdminCreateCustomerDto) {
    return ok(await this.customers.adminCreateCustomer(actor, dto));
  }
}

@RequireModule("service")
@EcoController("customer-products", "Eco Sor - Customers")
export class CustomerProductsController {
  constructor(private readonly customers: CustomersService) {}

  /** A customer sees their own products; support staff can filter by customer. */
  @Get()
  @Permissions("customers.self", "customers.manage")
  async list(@Actor() actor: Principal, @Query() query: CustomerProductQueryDto) {
    const r = await this.customers.listProducts(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  /** A dealer or distributor: the warranty of the products they sold. */
  @Get("sold")
  @RequireRoles("distributor")
  @Permissions("complaints.view")
  async sold(@Actor() actor: Principal, @Query() query: CustomerProductQueryDto) {
    const r = await this.customers.listProducts(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  /** The customer sends their bill to be checked. */
  @Post(":id/bill")
  @HttpCode(200)
  @RequireRoles("customer")
  @Permissions("customers.self")
  async bill(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: WarrantyBillDto) {
    return ok(await this.customers.submitBill(actor, id, dto));
  }

  /** Sellers to pick from when registering a product (active distributors, name and city only). */
  @Get("distributors")
  @Permissions("customers.self", "customers.manage")
  async distributors(@Actor() actor: Principal, @Query() query: CustomerQueryDto) {
    return ok(await this.customers.distributorChoices(actor, query.search));
  }

  @Post()
  @RequireRoles("customer")
  @Permissions("customers.self")
  async add(@Actor() actor: Principal, @Body() dto: CustomerProductDto) {
    return ok(await this.customers.addProduct(actor, dto));
  }

  @Post(":id/warranty")
  @HttpCode(200)
  @Permissions("customers.manage")
  async warranty(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: WarrantyReviewDto) {
    return ok(await this.customers.reviewWarranty(actor, id, dto));
  }
}

@RequireModule("service")
@EcoController("complaints", "Eco Sor - Complaints")
export class ComplaintsController {
  constructor(private readonly customers: CustomersService) {}

  /** Customers see their own complaints, distributors and dealers those they raised or sold the product for, engineers the ones assigned to them, support staff all. */
  @Get()
  @Permissions("complaints.view")
  async list(@Actor() actor: Principal, @Query() query: ComplaintQueryDto) {
    const r = await this.customers.listComplaints(actor, query);
    return paged(r.items, r.page, r.limit, r.total);
  }

  /** Customers only, for their own registered product (distributors and dealers: POST /complaints/for-customer). */
  @Post()
  @RequireRoles("customer")
  @Permissions("complaints.create")
  @SelfIdempotent()
  async create(@Actor() actor: Principal, @Body() dto: CreateComplaintDto, @Headers("idempotency-key") key?: string) {
    return ok(await this.customers.createComplaint(actor, dto, key));
  }

  /** A distributor or dealer raises a complaint for their customer. */
  @Post("for-customer")
  @RequireRoles("distributor")
  @Permissions("complaints.create")
  @Throttle({ default: { limit: 60, ttl: 3_600_000 } })
  @SelfIdempotent()
  async createForCustomer(@Actor() actor: Principal, @Body() dto: CreateCustomerComplaintDto, @Headers("idempotency-key") key?: string) {
    return ok(await this.customers.createForCustomer(actor, dto, key));
  }

  /** The customer rates the finished service (1-5 stars and a few lines). It is required before closing and sends the OTP to their WhatsApp. */
  @Post(":id/feedback")
  @HttpCode(200)
  @RequireRoles("customer")
  @Permissions("complaints.view")
  async feedback(@Actor() actor: Principal, @Param() { id }: IdParam, @Body() dto: ComplaintFeedbackDto) {
    return ok(await this.customers.saveFeedback(actor, id, dto));
  }

  /** Who a complaint can be assigned to (support staff, and distributors and dealers for their own customers). Before ":id", or it is taken for one. */
  @Get("engineers")
  @Permissions("complaints.assign")
  async engineers(@Actor() actor: Principal) {
    return ok(await this.customers.engineers(actor));
  }

  /** The complaint with its full timeline. */
  @Get(":id")
  @Permissions("complaints.view")
  async get(@Actor() actor: Principal, @Param() { id }: IdParam) {
    return ok(await this.customers.getComplaint(actor, id));
  }
}
