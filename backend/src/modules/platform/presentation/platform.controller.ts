import { Body, Controller, Delete, Get, HttpCode, Param, Post, Put, Query } from "@nestjs/common";
import { ApiBearerAuth, ApiTags } from "@nestjs/swagger";
import { CurrentUser, type AuthenticatedUser } from "../../../common/decorators/current-user.decorator";
import { Roles } from "../../../common/decorators/roles.decorator";
import { ok, paged } from "../../../common/eco/http";
import { PLATFORM_OWNER_ROLE } from "../../super-admin/domain/super-admin.constants";
import { PlatformService } from "../application/platform.service";
import {
  CompanyQueryDto,
  CreateCompanyAdminDto,
  CreateCompanyDto,
  LinkCompanyAdminDto,
  ResetCompanyAdminPasswordDto,
  UpdateCompanyAdminDto,
  UpdateCompanyDto,
} from "./dtos/platform.dto";

/**
 * The platform owner (higher authority): creates companies and their Super
 * Admin accounts. Sign in at POST /api/auth/login with the platform owner's
 * email; Super Admin tokens are refused here (403).
 */
@ApiTags("Platform Owner")
@ApiBearerAuth()
@Roles(PLATFORM_OWNER_ROLE)
@Controller("platform")
export class PlatformController {
  constructor(private readonly platform: PlatformService) {}

  @Get("companies")
  async list(@Query() query: CompanyQueryDto) {
    const { items, total, totals } = await this.platform.listCompanies(query);
    return query.page || query.limit ? { ...paged(items, query.page ?? 1, query.limit ?? 20, total), totals } : ok(items);
  }

  /** A company and its first Super Admin. Without `adminPassword` a temporary one is returned once. */
  @Post("companies")
  async create(@CurrentUser() user: AuthenticatedUser, @Body() dto: CreateCompanyDto) {
    return {
      success: true,
      message: "Company and Super Admin account created",
      data: await this.platform.createCompany(dto, { id: user.id, name: user.name }),
    };
  }

  @Get("companies/:id")
  async one(@Param("id") id: string) {
    return { success: true, data: await this.platform.getCompany(id) };
  }

  @Put("companies/:id")
  async update(@Param("id") id: string, @Body() dto: UpdateCompanyDto) {
    return {
      success: true,
      message:
        dto.status === "suspended"
          ? "Company suspended. Its admins and staff were signed out."
          : dto.modules !== undefined
            ? "Modules updated. The company can use only the modules that are on."
            : "Company updated",
      data: await this.platform.updateCompany(id, dto),
    };
  }

  @Post("companies/:id/admins")
  async addAdmin(@Param("id") id: string, @Body() dto: CreateCompanyAdminDto) {
    return {
      success: true,
      message: "Super Admin account created",
      data: await this.platform.addAdmin(id, dto),
    };
  }

  /** Gives an existing Super Admin (of another company) this company too. */
  @Post("companies/:id/admins/link")
  @HttpCode(200)
  async linkAdmin(@Param("id") id: string, @Body() dto: LinkCompanyAdminDto) {
    return {
      success: true,
      message: "Company added. The Super Admin can switch to it from their dashboard.",
      data: await this.platform.linkAdmin(id, dto.adminId),
    };
  }

  /** Takes this company away from a Super Admin who was given it later (not their own company). */
  @Delete("companies/:id/admins/:adminId/link")
  async unlinkAdmin(@Param("id") id: string, @Param("adminId") adminId: string) {
    return {
      success: true,
      message: "Company removed from this Super Admin. Their sessions were signed out.",
      data: await this.platform.unlinkAdmin(id, adminId),
    };
  }

  /** Every Super Admin with their companies (to pick one who runs a new company too). */
  @Get("admins")
  async admins() {
    return { success: true, data: await this.platform.listSuperAdmins() };
  }

  @Put("admins/:adminId")
  async updateAdmin(@Param("adminId") adminId: string, @Body() dto: UpdateCompanyAdminDto) {
    return { success: true, message: "Super Admin updated", data: await this.platform.updateAdmin(adminId, dto) };
  }

  @Post("admins/:adminId/reset-password")
  @HttpCode(200)
  async resetAdminPassword(@Param("adminId") adminId: string, @Body() dto: ResetCompanyAdminPasswordDto) {
    return {
      success: true,
      message: "Password reset. The Super Admin's existing sessions were signed out.",
      data: await this.platform.resetAdminPassword(adminId, dto),
    };
  }
}
