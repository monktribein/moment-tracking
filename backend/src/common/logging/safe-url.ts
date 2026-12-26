export const HIDDEN = "[hidden]";
/** Query values that open something or name a person. */
export const PRIVATE_QUERY = ["sig", "token", "key", "otp", "code", "phone", "mobile", "email", "search", "q", "identifier"];

const privateNames = new Set(PRIVATE_QUERY);

const decoded = (text: string): string => {
  try {
    return decodeURIComponent(text);
  } catch {
    return text;
  }
};

/** The path as it may be written to a log: links with a token keep their route, not the token. */
export const safePath = (path: string): string => path.replace(/(\/(?:complaint-ratings|public\/reviews)\/)[^/?]+/i, `$1${HIDDEN}`);

/** The address as it may be written to a log. */
export function safeUrl(url: string): string {
  const at = url.indexOf("?");
  if (at === -1) return safePath(url);
  const query = url
    .slice(at + 1)
    .split("&")
    .map((pair) => {
      const name = pair.split("=", 1)[0];
      return privateNames.has(decoded(name).toLowerCase()) ? `${name}=${HIDDEN}` : pair;
    })
    .join("&");
  return `${safePath(url.slice(0, at))}?${query}`;
}

/** The pattern of the route that answers, e.g. /api/v1/products/:id. Nothing until one is found, nor for unknown addresses. */
export const routeOf = (request: object): string | undefined => {
  const path = (request as { route?: { path?: unknown } }).route?.path;
  // Middleware for every address has a pattern too: /api/{*path}.
  return typeof path === "string" && !path.includes("{*") ? path : undefined;
};
