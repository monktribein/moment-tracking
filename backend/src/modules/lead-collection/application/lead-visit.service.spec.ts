import { BadRequestException, ConflictException, ForbiddenException } from "@nestjs/common";
import { distanceMetres, endVisit, startVisit, visitIsOpen, visitMinutes } from "../domain/lead-visit";
import { leadFeatures } from "./lead-features";
import { LeadsService } from "./leads.service";

const ID = "64b7f0f0f0f0f0f0f0f0f0f1";
const AGENT = { id: "agent-1", name: "Ravi Kumar", role: "field_agent", companyId: "co-1" } as never;
const SCOPE = { role: "field_agent", capturedBy: "agent-1" } as never;
const here = { location: { lat: 27.4924, lng: 77.6737, accuracy: 8 } };

/** A fake lead collection that holds one lead and understands the filters the visit calls use. */
const fakeLeads = (row: Record<string, any>) => {
  const matches = (f: any) =>
    (f.completion === undefined || (f.completion === null && !row.completion)) &&
    (f["visit.checkedInAt"] === undefined || (row.visit?.checkedInAt ?? null) === f["visit.checkedInAt"]) &&
    (f["visit.checkedOutAt"] === undefined || (row.visit?.checkedOutAt ?? null) === f["visit.checkedOutAt"]);
  return {
    findOne: () => ({ lean: async () => ({ ...row }) }),
    findOneAndUpdate: (filter: any, update: any) => ({
      lean: async () => {
        if (!matches(filter)) return null;
        Object.assign(row, update.$set);
        return { ...row };
      },
    }),
  } as never;
};

const lead = (extra: Record<string, unknown> = {}): Record<string, any> => ({
  _id: ID,
  companyId: "co-1",
  name: "Radhe Guest House",
  status: "pending",
  capturedBy: "agent-1",
  assignedAgentId: "agent-1",
  location: { coordinates: { lat: 27.4924, lng: 77.6737 } },
  visit: null,
  completion: null,
  ...extra,
});

describe("Visit helpers", () => {
  it("measures the distance between two points", () => {
    expect(distanceMetres({ lat: 26.9124, lng: 75.7873 }, { lat: 26.9124, lng: 75.7873 })).toBe(0);
    expect(distanceMetres({ lat: 26.9124, lng: 75.7873 }, { lat: 26.9524, lng: 75.7873 })).toBeGreaterThan(4400);
  });

  it("starts, is open, and ends", () => {
    const v = startVisit({ id: "a", name: "A" }, { lat: 1, lng: 2, accuracy: 5 }, { lat: 1, lng: 2 }, new Date("2026-12-23T10:00:00Z"));
    expect(visitIsOpen(v)).toBe(true);
    expect(v.distanceFromShopM).toBe(0);
    const done = endVisit(v, { lat: 1, lng: 2 }, new Date("2026-12-23T10:30:00Z"));
    expect(visitIsOpen(done)).toBe(false);
    expect(done.checkedOutAt).toBe("2026-12-23T10:30:00.000Z");
    expect(visitMinutes(done)).toBe(30);
    expect(visitMinutes(v)).toBeNull(); // still there
    expect(visitMinutes(null)).toBeNull();
  });

  it("has no distance when the lead has no saved position", () => {
    expect(startVisit({ id: "a", name: "A" }, { lat: 1, lng: 2 }, { lat: null, lng: null }, new Date()).distanceFromShopM).toBeNull();
  });
});

describe("Steps the field app is told about", () => {
  const KEYS = ["LEAD_VISIT_CHECK_IN", "LEAD_OTP_REQUIRED", "LEAD_REVIEW_REQUIRED", "DASHBOARD_URL", "CORS_ORIGINS"];
  const saved = KEYS.map((k) => process.env[k]);
  beforeEach(() => KEYS.forEach((k) => delete process.env[k]));
  afterAll(() => KEYS.forEach((k, i) => (saved[i] === undefined ? delete process.env[k] : (process.env[k] = saved[i]))));

  it("offers the OTP and the review only when they can reach the customer", () => {
    expect(leadFeatures(false)).toEqual({ visitCheckIn: true, customerOtp: "off", customerReview: "off" });
    expect(leadFeatures(true)).toEqual({ visitCheckIn: true, customerOtp: "optional", customerReview: "off" }); // no page for the review link yet
    process.env.DASHBOARD_URL = "https://dash.example.test";
    expect(leadFeatures(true).customerReview).toBe("optional");
  });

  it("makes a step compulsory only when the company asked for it", () => {
    process.env.LEAD_OTP_REQUIRED = "true";
    process.env.LEAD_REVIEW_REQUIRED = "true";
    process.env.LEAD_VISIT_CHECK_IN = "false";
    expect(leadFeatures(true)).toEqual({ visitCheckIn: false, customerOtp: "required", customerReview: "required" });
  });
});

describe("Lead visit check-in and check-out", () => {
  const service = (row: Record<string, any>) => new LeadsService(fakeLeads(row), {} as never);

  it("checks in, then out, and keeps both times and positions", async () => {
    const row = lead();
    const s = service(row);
    const inn = await s.visitCheckIn("co-1", ID, here as never, SCOPE, AGENT);
    expect(inn.checkedInAt).toBeTruthy();
    expect(inn.distanceFromShopM).toBe(0);
    expect(row.visit.checkedOutAt).toBeNull();
    const out = await s.visitCheckOut("co-1", ID, here as never, SCOPE, AGENT);
    expect(out.checkedInAt).toBe(inn.checkedInAt);
    expect(out.checkedOutAt).toBeTruthy();
    expect(row.visit.checkOutLocation.lat).toBe(27.4924);
  });

  it("refuses a second check-in while a visit is open", async () => {
    const s = service(lead());
    await s.visitCheckIn("co-1", ID, here as never, SCOPE, AGENT);
    await expect(s.visitCheckIn("co-1", ID, here as never, SCOPE, AGENT)).rejects.toBeInstanceOf(ConflictException);
  });

  it("allows a new visit after the last one was ended", async () => {
    const s = service(lead());
    await s.visitCheckIn("co-1", ID, here as never, SCOPE, AGENT);
    await s.visitCheckOut("co-1", ID, here as never, SCOPE, AGENT);
    await expect(s.visitCheckIn("co-1", ID, here as never, SCOPE, AGENT)).resolves.toBeTruthy();
  });

  it("is not blocked by a colleague's open visit, or by one the agent never checked out of", async () => {
    const minutesAgo = (n: number) => new Date(Date.now() - n * 60_000).toISOString();
    const colleague = lead({ visit: { checkedInAt: minutesAgo(20), checkedOutAt: null, agentId: "agent-2" } });
    await service(colleague).visitCheckIn("co-1", ID, here as never, SCOPE, AGENT);
    expect(colleague.visit).toMatchObject({ agentId: "agent-1", checkedOutAt: null });

    const forgotten = lead({ visit: { checkedInAt: minutesAgo(13 * 60), checkedOutAt: null, agentId: "agent-1" } });
    await expect(service(forgotten).visitCheckIn("co-1", ID, here as never, SCOPE, AGENT)).resolves.toBeTruthy();
    const recent = lead({ visit: { checkedInAt: minutesAgo(11 * 60), checkedOutAt: null, agentId: "agent-1" } });
    await expect(service(recent).visitCheckIn("co-1", ID, here as never, SCOPE, AGENT)).rejects.toBeInstanceOf(ConflictException);
  });

  it("refuses check-out when there is no open visit", async () => {
    await expect(service(lead()).visitCheckOut("co-1", ID, here as never, SCOPE, AGENT)).rejects.toBeInstanceOf(BadRequestException);
  });

  it("refuses a lead that is not the agent's, completed, or already reviewed", async () => {
    await expect(service(lead({ capturedBy: "other", assignedAgentId: "other" })).visitCheckIn("co-1", ID, here as never, SCOPE, AGENT)).rejects.toBeInstanceOf(ForbiddenException);
    await expect(service(lead({ completion: { completedAt: "x" } })).visitCheckIn("co-1", ID, here as never, SCOPE, AGENT)).rejects.toBeInstanceOf(BadRequestException);
    await expect(service(lead({ status: "approved" })).visitCheckIn("co-1", ID, here as never, SCOPE, AGENT)).rejects.toBeInstanceOf(ForbiddenException);
  });

  it("only field agents can check in", async () => {
    await expect(service(lead()).visitCheckIn("co-1", ID, here as never, SCOPE, { ...(AGENT as object), role: "supervisor" } as never)).rejects.toBeInstanceOf(ForbiddenException);
  });
});
