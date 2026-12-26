import { lazy, type ComponentType, type LazyExoticComponent } from "react";

export type LazyPage<P> = LazyExoticComponent<ComponentType<P>> & { preload: () => void };

/**
 * A page whose code loads when it is first opened, so the first visit downloads only what it shows.
 * `preload` fetches it early, e.g. when the pointer reaches its link.
 */
export function lazyPage<T, P = Record<string, never>>(load: () => Promise<T>, name: keyof T): LazyPage<P> {
  const component = lazy(() => load().then((m) => ({ default: m[name] as unknown as ComponentType<P> })));
  return Object.assign(component, { preload: () => void load().catch(() => undefined) });
}
