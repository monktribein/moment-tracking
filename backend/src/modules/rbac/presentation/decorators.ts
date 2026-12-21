import { createParamDecorator, SetMetadata } from "@nestjs/common";
import type { ExecutionContext } from "@nestjs/common";
import type { Principal } from "../domain/principal";
import type { CompanyModule } from "../../platform/domain/company-modules";

export const PERMISSIONS_KEY = "eco:permissions";
export const ECO_ROLES_KEY = "eco:roles";
export const ECO_OPEN_KEY = "eco:open";
export const ECO_MODULES_KEY = "eco:modules";

/** The caller needs ANY ONE of these permissions (the company admin always passes). */
export const Permissions = (...permissions: string[]) => SetMetadata(PERMISSIONS_KEY, permissions);

/** The caller's role must be one of these (the company admin always passes). */
export const RequireRoles = (...roles: string[]) => SetMetadata(ECO_ROLES_KEY, roles);

/** In @RequireRoles: also let custom roles in, whose access is then decided by @Permissions. Not a possible role code. */
export const CUSTOM_ROLES = "*custom";

/**
 * The route belongs to a paid module: the caller's company must have ANY ONE of these on
 * (see company-modules.ts). It applies to the company admin too. A route-level list
 * replaces the controller's.
 */
export const RequireModule = (...modules: CompanyModule[]) => SetMetadata(ECO_MODULES_KEY, modules);

/** No sign-in needed (login, registration, password reset). */
export const OpenRoute = () => SetMetadata(ECO_OPEN_KEY, true);

/** The signed-in Eco Sor user (see Principal). */
export const Actor = createParamDecorator((_data: unknown, context: ExecutionContext): Principal => {
  return context.switchToHttp().getRequest<{ ecoUser: Principal }>().ecoUser;
});
