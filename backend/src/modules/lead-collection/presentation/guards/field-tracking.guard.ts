import { type CanActivate, type ExecutionContext, Injectable } from "@nestjs/common";
import { InjectModel } from "../../../../database/orm-nest";
import type { Model } from "../../../../database/orm";
import type { AuthenticatedUser } from "../../../../common/decorators/current-user.decorator";
import { COMPANY_MODEL } from "../../../platform/domain/platform.constants";
import { enabledModules, moduleDisabled } from "../../../platform/domain/company-modules";
import { LEAD_CONNECTION } from "../../domain/lead-collection.constants";

/**
 * The Super Admin's Field tracking pages (leads, field staff, attendance, live
 * tracking, regions) are one paid module: when the platform owner switches it
 * off for the company, every /lead-collection/admin route answers 403. It runs
 * after the global JWT guard, which has put the admin on the request. Field
 * agents' own sign-in is checked in LeadAuthService.
 */
@Injectable()
export class FieldTrackingGuard implements CanActivate {
  constructor(
    @InjectModel(COMPANY_MODEL, LEAD_CONNECTION)
    private readonly companies: Model<any>,
  ) {}

  async canActivate(context: ExecutionContext): Promise<boolean> {
    const user = context.switchToHttp().getRequest<{ user?: AuthenticatedUser }>().user;
    const companyId = String(user?.companyId ?? "").trim();
    // No company: the controller refuses the account itself.
    if (!companyId) return true;
    const company = await this.companies.findById(companyId).select("disabledModules industry").lean<any>();
    if (!enabledModules(company?.disabledModules, company?.industry).includes("field_tracking")) throw moduleDisabled("field_tracking");
    return true;
  }
}
