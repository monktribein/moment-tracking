import { Component, Suspense, useLayoutEffect, useRef, type ReactNode } from "react";
import { useLocation, useNavigationType } from "react-router-dom";
import { PageSkeleton } from "./Skeleton";
import { Button, Empty } from "./ui";

const RELOADED_AT = "mt-reloaded-at";

/**
 * After a new version of the dashboard is put online, a tab that was open before asks for page code that is
 * no longer there. Loading the dashboard again gets the new version. At most once in 30 seconds.
 */
const needsNewVersion = (error: unknown): boolean =>
  /dynamically imported module|importing a module script|module script failed|preload CSS/i.test(String((error as Error)?.message ?? error)) &&
  Date.now() - Number(sessionStorage.getItem(RELOADED_AT) ?? 0) > 30_000;

/** Keeps a fault in one page from taking the menu and every other page with it. */
class PageBoundary extends Component<{ children: ReactNode }, { error: unknown }> {
  state: { error: unknown } = { error: null };

  static getDerivedStateFromError(error: unknown) {
    return { error: error ?? new Error("Unknown fault") };
  }
  componentDidCatch(error: unknown) {
    if (!needsNewVersion(error)) return;
    sessionStorage.setItem(RELOADED_AT, String(Date.now()));
    window.location.reload();
  }

  render() {
    if (!this.state.error) return this.props.children;
    if (needsNewVersion(this.state.error)) return <PageSkeleton />;
    return (
      <Empty
        title="This page could not be shown"
        action={
          <Button variant="primary" onClick={() => window.location.reload()}>
            Load it again
          </Button>
        }
      >
        Check your internet connection. If it happens again, tell your administrator which page it was.
      </Empty>
    );
  }
}

/**
 * The area where pages are shown: a skeleton while a page's code loads, a short fade when another page opens,
 * and a fresh start at the top (going back returns to where you were).
 */
export function PageFrame({ className, children }: { className: string; children: ReactNode }) {
  const { pathname } = useLocation();
  const how = useNavigationType();
  const box = useRef<HTMLElement>(null);
  const shown = useRef(pathname);

  useLayoutEffect(() => {
    if (shown.current === pathname) return;
    shown.current = pathname;
    if (how !== "POP") window.scrollTo(0, 0);
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) return;
    box.current?.animate?.([{ opacity: 0, transform: "translateY(6px)" }, { opacity: 1, transform: "none" }], { duration: 180, easing: "ease-out" });
  }, [pathname, how]);

  return (
    <main className={className} ref={box}>
      {/* A new page starts afresh: its skeleton shows at once, and a fault in the page before is forgotten. */}
      <PageBoundary key={pathname}>
        <Suspense fallback={<PageSkeleton />}>{children}</Suspense>
      </PageBoundary>
    </main>
  );
}
