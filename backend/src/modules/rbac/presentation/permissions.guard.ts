import { type CanActivate, type ExecutionContext, ForbiddenException, Injectable } from "@nestjs/common";
import { Reflector } from "@nestjs/core";
import { can } from "../domain/principal";
import { isCustomRole } from "../domain/rbac.constants";
import { moduleDisabled, type CompanyModule } from "../../platform/domain/company-modules";
import { CUSTOM_ROLES, ECO_MODULES_KEY, ECO_OPEN_KEY, ECO_ROLES_KEY, PERMISSIONS_KEY } from "./decorators";
import type { EcoRequest } from "./eco-auth.guard";

/** Server-side authorization: @RequireModule(...), @RequireRoles(...) and @Permissions(...) on the route. */
@Injectable()
export class PermissionsGuard implements CanActivate {
  constructor(private readonly reflector: Reflector) {}

  canActivate(context: ExecutionContext): boolean {
    const targets = [context.getHandler(), context.getClass()];
    if (this.reflector.getAllAndOverride<boolean>(ECO_OPEN_KEY, targets)) return true;
    const principal = context.switchToHttp().getRequest<EcoRequest>().ecoUser;
    if (!principal) throw new ForbiddenException("Not allowed");
    // A module the platform owner switched off is closed to everyone in the company, admin included.
    const modules = this.reflector.getAllAndOverride<CompanyModule[]>(ECO_MODULES_KEY, targets);
    if (modules?.length && !modules.some((m) => principal.modules.includes(m))) throw moduleDisabled(...modules);
    const roles = this.reflector.getAllAndOverride<string[]>(ECO_ROLES_KEY, targets);
    const roleFits = (allowed: string[]) => principal.role === "admin" || allowed.includes(principal.role) || (allowed.includes(CUSTOM_ROLES) && isCustomRole(principal.role));
    if (roles?.length && !roleFits(roles)) throw new ForbiddenException("Your role cannot do this");
    const permissions = this.reflector.getAllAndOverride<string[]>(PERMISSIONS_KEY, targets);
    if (permissions?.length && !permissions.some((p) => can(principal, p))) throw new ForbiddenException("You do not have permission to do this");
    return true;
  }
}
