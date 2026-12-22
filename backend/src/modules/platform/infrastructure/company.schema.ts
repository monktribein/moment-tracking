import { Schema } from "../../../database/orm";
import { COMPANY_COLLECTION, COMPANY_STATUSES } from "../domain/platform.constants";
import { INDUSTRIES } from "../domain/company-modules";

/**
 * A customer company. Every staff account, lead, region, attendance row and GPS
 * point carries the `companyId` of the company it belongs to, and a Super
 * Admin only ever reads and writes rows of their own company.
 */
export const CompanySchema = new Schema(
  {
    name: { type: String, required: true, trim: true },
    status: { type: String, enum: COMPANY_STATUSES, default: "active" },
    contactPerson: { type: String, trim: true, default: "" },
    contactEmail: { type: String, trim: true, lowercase: true, default: "" },
    contactPhone: { type: String, trim: true, default: "" },
    notes: { type: String, trim: true, default: "" },
    /**
     * Modules the platform owner switched off for this company (see
     * company-modules.ts). Empty or missing means every module is on.
     */
    disabledModules: { type: [String], default: [] },
    /**
     * What the company does (see company-modules.ts): "marketing" or "pharma". Chosen once
     * when the company is created; missing on older rows, which read as "marketing".
     */
    industry: { type: String, enum: INDUSTRIES, default: "marketing", immutable: true },
    /**
     * The company's logo as a data: URL (PNG, JPEG or WEBP, at most LOGO_MAX_CHARS). Shown
     * in the dashboard of the company's Super Admins and staff. "" means none.
     */
    logo: { type: String, default: "" },
    /**
     * The company's web name, e.g. "indopride-pharma": its own sign-in page is the dashboard
     * address + /<slug>, showing only the company's name and logo. Made from the name at
     * creation (see company-slug.ts), unique, and kept when the company is renamed.
     */
    slug: { type: String, trim: true, lowercase: true, default: "" },
    /**
     * The company's own domain, e.g. "indopride.com": the dashboard opened there is entirely the
     * company's (its name and logo, only its accounts may sign in). The company points the domain
     * at the dashboard host; the API allows it as a browser origin. "" means none.
     */
    customDomain: { type: String, trim: true, lowercase: true, default: "" },
    createdByAdminId: { type: String, immutable: true, default: "" },
    createdByAdminName: { type: String, immutable: true, default: "" },
  },
  {
    timestamps: true,
    collection: COMPANY_COLLECTION,
    optimisticConcurrency: true,
  },
);

CompanySchema.index({ name: 1 });
