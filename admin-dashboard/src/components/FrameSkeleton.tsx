import { useEffect, useState } from "react";
import { Menu, WifiOff } from "lucide-react";
import { BrandMark, storedBrand } from "../brand";
import { ListSkeleton, Loading, PageSkeleton, Skeleton } from "./Skeleton";
import { Button, Empty } from "./ui";

const PORTAL_KEY = "mt-portal";

/** Distributors have a frame of their own. It is remembered, so the next visit starts with the right one. */
export function rememberFrame(portal: boolean): void {
  if (portal) localStorage.setItem(PORTAL_KEY, "1");
  else localStorage.removeItem(PORTAL_KEY);
}

/** Said only when the answer takes unusually long, for example while the server starts. */
function SlowNote() {
  const [shown, setShown] = useState(false);
  useEffect(() => {
    const id = setTimeout(() => setShown(true), 8_000);
    return () => clearTimeout(id);
  }, []);
  return shown ? <p className="sk-note">The server is taking longer than usual. Please wait…</p> : null;
}

/** The dashboard's frame with grey shapes in it, while the stored sign-in is checked. */
export function FrameSkeleton() {
  if (localStorage.getItem(PORTAL_KEY))
    return (
      <Loading className="portal" label="Signing you in…">
        <div className="portal-top">
          <BrandMark brand={storedBrand()} light />
          <span className="spacer" />
          <span className="icon-btn" />
        </div>
        <div className="portal-nav">
          {[86, 92, 106, 78, 124, 90].map((width) => (
            <Skeleton key={width} width={width} height={36} style={{ borderRadius: 999 }} />
          ))}
        </div>
        <div className="portal-main">
          <Skeleton height={96} style={{ borderRadius: 16, marginBottom: 16 }} />
          <div className="card">
            <ListSkeleton card rows={5} picture={false} />
          </div>
        </div>
        <SlowNote />
      </Loading>
    );
  return (
    <Loading className="shell" label="Signing you in…">
      <div className="sidebar">
        <div className="brand">
          <BrandMark brand={storedBrand()} />
        </div>
        <div className="nav">
          {[86, 64, 104, 78, 92, 58, 110, 72, 88].map((width) => (
            <div key={width} className="nav-item">
              <Skeleton width={18} height={18} />
              <Skeleton width={width} height={13} style={{ margin: "4px 0" }} />
            </div>
          ))}
        </div>
      </div>
      <div className="main">
        <div className="topbar">
          <span className="icon-btn menu-open-btn">
            <Menu size={20} />
          </span>
          <span className="avatar topbar-avatar" />
          <div className="topbar-welcome">
            <Skeleton width={190} height={17} />
          </div>
          <span className="spacer" />
          <Skeleton width={48} height={36} />
        </div>
        <div className="content">
          <PageSkeleton />
        </div>
      </div>
      <SlowNote />
    </Loading>
  );
}

/** The stored sign-in could not be checked. It is kept, and checked again as soon as the connection is back. */
export function Unreachable({ error, onRetry, onSignOut }: { error: Error; onRetry: () => void; onSignOut: () => void }) {
  useEffect(() => {
    window.addEventListener("online", onRetry);
    return () => window.removeEventListener("online", onRetry);
  }, [onRetry]);
  return (
    <main className="fullscreen-center">
      <Empty
        icon={<WifiOff size={28} />}
        title="The dashboard could not be opened"
        action={
          <div className="empty-buttons">
            <Button variant="primary" onClick={onRetry}>
              Try again
            </Button>
            <Button onClick={onSignOut}>Sign out</Button>
          </div>
        }
      >
        <div>{error.message}</div>
        <div>You are still signed in.</div>
      </Empty>
    </main>
  );
}
