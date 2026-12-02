export const COMPANY_MODEL = "Company";
export const COMPANY_COLLECTION = "companies";

/** A suspended company's Super Admins and staff cannot sign in. */
export const COMPANY_STATUSES = ["active", "suspended"] as const;
export type CompanyStatus = (typeof COMPANY_STATUSES)[number];

export const COMPANY_SUSPENDED_MESSAGE =
  "This company's account is suspended. Contact the platform owner.";

/** A company logo is a data: URL; the dashboard shrinks the image before sending it. */
export const LOGO_MAX_CHARS = 300_000;
export const LOGO_PATTERN = /^data:image\/(png|jpeg|webp);base64,[A-Za-z0-9+/]+={0,2}$/;
export const LOGO_INVALID_MESSAGE = "The logo must be a PNG, JPEG or WEBP image under about 200 KB";
