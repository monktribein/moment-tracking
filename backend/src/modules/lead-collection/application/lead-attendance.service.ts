import { Injectable, BadRequestException, NotFoundException } from "@nestjs/common";
import { InjectModel } from "../../../database/orm-nest";
import { Model, Types } from "../../../database/orm";
import {
  LEAD_ATTENDANCE_MODEL,
  LEAD_CONNECTION,
  LEAD_USER_MODEL,
} from "../domain/lead-collection.constants";
import type { AuthenticatedLeadUser } from "../domain/lead-collection.types";
import {
  AttendanceQueryDto,
} from "../presentation/dtos/lead-attendance.dto";

/** A shift still open this long after check-in is closed automatically. */
export const LEAD_AUTO_CHECKOUT_HOURS = 9;
export const LEAD_AUTO_CHECKOUT_NOTE = `Checked out automatically ${LEAD_AUTO_CHECKOUT_HOURS} hours after check-in (no check-out was recorded).`;

const buildGoogleMapsUrl =(lat?: number | null, lng?: number | null) => {
  if (lat === null || lat === undefined || lng === null || lng === undefined) return "";
  return `https://www.google.com/maps?q=${lat},${lng}`;
};

const finiteOrNull = (value: unknown): number | null => {
  const n = typeof value === "string" ? Number(value) : (value as number);
  return typeof n === "number" && Number.isFinite(n) ? n : null;
};

/** The device fix sent with a check-in or check-out, or nulls when there was none. */
const readCoords = (dto: any) => {
  const lat = finiteOrNull(dto?.coords?.lat ?? dto?.latitude);
  const lng = finiteOrNull(dto?.coords?.lng ?? dto?.longitude);
  const valid = lat !== null && lng !== null && !(lat === 0 && lng === 0);
  return {
    lat: valid ? lat : null,
    lng: valid ? lng : null,
    accuracy: valid ? finiteOrNull(dto?.coords?.accuracy ?? dto?.accuracy) : null,
  };
};

const getTodayDateString = () => {
  // Keyed in IST so the attendance day rolls over at local midnight,
  // not UTC midnight (which would flip "today" at 5:30am IST).
  return new Date().toLocaleDateString("en-CA", { timeZone: "Asia/Kolkata" }); // YYYY-MM-DD
};

const formatTimeInIST = (date: Date) => {
  return date.toLocaleString("en-IN", {
    timeZone: "Asia/Kolkata",
    dateStyle: "medium",
    timeStyle: "short",
  });
};

@Injectable()
export class LeadAttendanceService {
  constructor(
    @InjectModel(LEAD_ATTENDANCE_MODEL, LEAD_CONNECTION)
    private readonly attendanceModel: Model<any>,
    @InjectModel(LEAD_USER_MODEL, LEAD_CONNECTION)
    private readonly userModel: Model<any>,
  ) {}

  async markCheckIn(agent: AuthenticatedLeadUser, dto: any) {
    // Only a real device fix is stored. An invented point would show up on the
    // route map and add a phantom leg to the day's distance. Without one the
    // agent is not checked in: the shift's whole route starts from this point.
    const { lat, lng, accuracy } = readCoords(dto);
    if (lat === null || lng === null)
      throw new BadRequestException(
        "Location is required to check in. Allow location access on your phone and try again.",
      );

    const today = getTodayDateString();
    const now = new Date();
    const formatted = formatTimeInIST(now);
    const mapsUrl = buildGoogleMapsUrl(lat, lng);
    const agentIdObj = this.objectId(agent.id);

    const existing = await this.attendanceModel.findOne({
      $or: [{ agentId: agent.id }, { agentId: agentIdObj }],
      date: today,
    });

    if (existing && existing.checkedIn && !existing.checkedOut) {
      const hasPoint =
        Number.isFinite(existing.checkInCoords?.lat) && Number.isFinite(existing.checkInCoords?.lng);
      if (hasPoint) {
        return {
          message: "Already checked in today",
          record: existing,
        };
      }
      // A shift opened without a location (sign-in used to do that): the
      // phone's fix completes it instead of leaving the route without a start.
      const completed = await this.attendanceModel.findOneAndUpdate(
        { $or: [{ agentId: agent.id }, { agentId: agentIdObj }], date: today },
        {
          $set: {
            checkInCoords: { lat, lng, accuracy },
            checkInMapsUrl: mapsUrl,
            checkInAddress: dto.address || existing.checkInAddress,
          },
        },
        { new: true },
      );
      return {
        message: "Check-in location recorded",
        record: completed ?? existing,
      };
    }

    const update = {
      $set: {
        agentId: agent.id,
        companyId: agent.companyId,
        agentName: agent.name,
        agentPhone: agent.phone,
        role: agent.role,
        state: agent.state,
        district: agent.district,
        date: today,
        checkedIn: true,
        checkedOut: false,
        checkInTime: now,
        checkInFormattedTime: formatted,
        checkInCoords: {
          lat,
          lng,
          accuracy,
        },
        checkInAddress: dto.address || `${agent.district || 'Mathura'}, ${agent.state || 'Uttar Pradesh'}`,
        checkInMapsUrl: mapsUrl,
        checkOutTime: null,
        checkOutFormattedTime: "",
        status: "checked_in",
        notes: dto.notes || "",
      },
    };
    const filter = {
      $or: [{ agentId: agent.id }, { agentId: agentIdObj }],
      date: today,
    };

    let doc;
    try {
      doc = await this.attendanceModel.findOneAndUpdate(filter, update, {
        upsert: true,
        new: true,
      });
    } catch (err: any) {
      if (err?.code === 11000) {
        doc = await this.attendanceModel.findOneAndUpdate(filter, update, { new: true });
      } else {
        throw err;
      }
    }

    return {
      message: "Check-in recorded successfully",
      record: doc,
    };
  }

  async markCheckOut(agent: AuthenticatedLeadUser, dto: any) {
    const { lat, lng, accuracy } = readCoords(dto);

    const today = getTodayDateString();
    const now = new Date();
    const formatted = formatTimeInIST(now);
    const mapsUrl = buildGoogleMapsUrl(lat, lng);
    const agentIdObj = this.objectId(agent.id);

    const record = await this.attendanceModel.findOne({
      $or: [{ agentId: agent.id }, { agentId: agentIdObj }],
      date: today,
    });

    if (!record || !record.checkInTime) {
      throw new BadRequestException("You must check in first before checking out");
    }

    const diffMs = Math.max(0, now.getTime() - new Date(record.checkInTime).getTime());
    const totalMinutes = Math.round(diffMs / 60000);
    const hours = Math.floor(totalMinutes / 60);
    const mins = totalMinutes % 60;
    const formattedHours = hours > 0 ? `${hours} hr ${mins} min` : `${mins} min`;

    const status = totalMinutes >= 240 ? "present" : "half_day";

    const updated = await this.attendanceModel.findOneAndUpdate(
      {
        $or: [{ agentId: agent.id }, { agentId: agentIdObj }],
        date: today,
      },
      {
        $set: {
          checkedOut: true,
          checkOutTime: now,
          checkOutFormattedTime: formatted,
          checkOutCoords: {
            lat,
            lng,
            accuracy,
          },
          checkOutAddress: dto.address || `${agent.district || 'Mathura'}, ${agent.state || 'Uttar Pradesh'}`,
          checkOutMapsUrl: mapsUrl,
          totalWorkingMinutes: totalMinutes,
          formattedWorkingHours: formattedHours,
          status,
          notes: dto.notes ? `${record.notes || ''} | ${dto.notes}`.trim() : record.notes,
        },
      },
      { new: true },
    );

    return {
      message: "Check-out recorded successfully",
      record: updated,
    };
  }

  /**
   * Closes every shift that has been open for 9 hours or more: the agent
   * checked in and never checked out. The check-out is stamped exactly 9 hours
   * after the check-in (not at the moment the sweep ran) so a late sweep never
   * inflates the hours, and it carries no location because none was sent.
   * Each row is claimed with its own conditional update, so an agent checking
   * out at the same moment, or two instances sweeping at once, can never be
   * overwritten. Returns the shifts it closed.
   */
  async autoCheckOutStale(now = new Date()): Promise<Array<{ agentId: string; attendanceId: string }>> {
    const limitMs = LEAD_AUTO_CHECKOUT_HOURS * 3_600_000;
    const open = (await this.attendanceModel
      .find({ checkedIn: true, checkedOut: false, checkInTime: { $lte: new Date(now.getTime() - limitMs) } })
      .select("_id agentId checkInTime notes")
      .lean()) as any[];

    const closed: Array<{ agentId: string; attendanceId: string }> = [];
    for (const row of open) {
      if (!row.checkInTime) continue;
      const checkOutTime = new Date(new Date(row.checkInTime).getTime() + limitMs);
      const totalMinutes = LEAD_AUTO_CHECKOUT_HOURS * 60;
      const claimed = await this.attendanceModel.findOneAndUpdate(
        { _id: row._id, checkedOut: false },
        {
          $set: {
            checkedOut: true,
            checkOutTime,
            checkOutFormattedTime: formatTimeInIST(checkOutTime),
            totalWorkingMinutes: totalMinutes,
            formattedWorkingHours: `${LEAD_AUTO_CHECKOUT_HOURS} hr 0 min`,
            status: "present",
            notes: row.notes ? `${row.notes} | ${LEAD_AUTO_CHECKOUT_NOTE}` : LEAD_AUTO_CHECKOUT_NOTE,
          },
        },
        { new: true },
      );
      if (claimed) closed.push({ agentId: String(row.agentId), attendanceId: String(row._id) });
    }
    return closed;
  }

  async getTodayStatus(agentId: string) {
    const today = getTodayDateString();
    const agentIdObj = this.objectId(agentId);
    const record = await this.attendanceModel.findOne({
      $or: [{ agentId }, { agentId: agentIdObj }],
      date: today,
    }).lean();
    return record || null;
  }

  /** One agent's attendance. `companyId` is the caller's company: another company's agent is "not found". */
  async getAgentAttendanceHistory(companyId: string, agentId: string, query?: AttendanceQueryDto) {
    if (!companyId || !Types.ObjectId.isValid(agentId))
      throw new NotFoundException("Field executive not found");
    const user = await this.userModel
      .findOne({ _id: new Types.ObjectId(agentId), companyId })
      .lean();
    if (!user) throw new NotFoundException("Field executive not found");

    const agentIdObj = this.objectId(agentId);
    const filter: Record<string, any> = {
      $or: [{ agentId: agentId }, { agentId: agentIdObj }],
    };
    if (query?.date) filter.date = query.date;
    if (query?.startDate || query?.endDate) {
      filter.date = {};
      if (query.startDate) filter.date.$gte = query.startDate;
      if (query.endDate) filter.date.$lte = query.endDate;
    }

    const limit = Math.min(100, Math.max(1, Number(query?.limit) || 31));
    const page = Math.max(1, Number(query?.page) || 1);

    const [rawItems, total] = await Promise.all([
      this.attendanceModel
        .find(filter)
        .sort({ date: -1, createdAt: -1 })
        .skip((page - 1) * limit)
        .limit(limit)
        .lean(),
      this.attendanceModel.countDocuments(filter),
    ]);

    // Totals over every matching day, not just this page.
    const [totals] = await this.attendanceModel.aggregate([
      { $match: filter },
      {
        $group: {
          _id: null,
          daysPresent: { $sum: { $cond: [{ $eq: ["$checkedIn", true] }, 1, 0] } },
          minutes: { $sum: "$totalWorkingMinutes" },
        },
      },
    ]);
    const totalDaysPresent: number = totals?.daysPresent ?? 0;
    const totalMinutesWorked: number = totals?.minutes ?? 0;
    const totalHoursNum = Number((totalMinutesWorked / 60).toFixed(1));

    const defaultAddress = `${user.district || "Mathura"}, ${user.state || "Uttar Pradesh"}, India`;

    // A missing fix stays missing: the dashboards say "No GPS coords" rather
    // than plot an invented point.
    const location = (coords: any, legacy: any, address: string, mapsUrl: string) => {
      const latitude = coords?.lat ?? legacy?.latitude ?? null;
      const longitude = coords?.lng ?? legacy?.longitude ?? null;
      if (latitude === null || longitude === null) return null;
      return {
        latitude,
        longitude,
        accuracy: coords?.accuracy ?? legacy?.accuracy ?? null,
        address: address || legacy?.address || defaultAddress,
        mapsUrl: mapsUrl || legacy?.mapsUrl || buildGoogleMapsUrl(latitude, longitude),
      };
    };

    const records = rawItems.map((r: any) => {
      const checkInLocation = location(r.checkInCoords, r.checkInLocation, r.checkInAddress, r.checkInMapsUrl);
      const checkOutLocation = r.checkedOut
        ? location(r.checkOutCoords, r.checkOutLocation, r.checkOutAddress, r.checkOutMapsUrl)
        : null;
      const toCoords = (loc: any) => (loc ? { lat: loc.latitude, lng: loc.longitude, accuracy: loc.accuracy } : null);

      return {
        _id: r._id,
        date: r.date,
        checkedIn: Boolean(r.checkedIn),
        checkInTime: r.checkInTime,
        checkInFormattedTime: r.checkInFormattedTime,
        checkInCoords: toCoords(checkInLocation),
        checkInLocation,
        checkedOut: Boolean(r.checkedOut),
        checkOutTime: r.checkOutTime,
        checkOutFormattedTime: r.checkOutFormattedTime,
        checkOutCoords: toCoords(checkOutLocation),
        checkOutLocation,
        totalWorkingMinutes: r.totalWorkingMinutes || 0,
        formattedWorkingHours: r.formattedWorkingHours || "",
        totalHours: r.totalWorkingMinutes ? Number((r.totalWorkingMinutes / 60).toFixed(1)) : 0,
        status: r.status || (r.checkedOut ? "present" : "checked_in"),
        notes: r.notes || "",
      };
    });

    const summary = {
      totalDaysPresent,
      totalWorkingHours: totalHoursNum,
      totalHoursWorked: `${totalHoursNum} hrs`,
      totalMinutesWorked,
      totalRecords: total,
    };

    return {
      agent: {
        id: user._id,
        name: user.name,
        phone: user.phone,
        role: user.role,
        state: user.state,
        district: user.district,
        employeeCode: user.employeeCode,
      },
      summary,
      stats: summary,
      records,
      items: records,
      total,
      page,
      pages: Math.ceil(total / limit) || 1,
    };
  }

  private objectId(id: string): any {
    try {
      return Types.ObjectId.isValid(id) ? new Types.ObjectId(id) : id;
    } catch {
      return id;
    }
  }

  /** Attendance totals and today's rows for every agent of one company. */
  async getAllAgentsAttendanceSummary(companyId: string) {
    if (!companyId) return { summaryMap: {}, todayMap: {} };
    const today = getTodayDateString();
    const todayLogs = await this.attendanceModel.find({ companyId, date: today }).lean();

    // Aggregation for the company's agents: total days present
    const totals = await this.attendanceModel.aggregate([
      { $match: { companyId, checkedIn: true } },
      {
        $group: {
          _id: "$agentId",
          daysPresent: { $sum: 1 },
          totalMinutes: { $sum: "$totalWorkingMinutes" },
          lastAttendanceDate: { $max: "$date" },
        },
      },
    ]);

    const summaryMap: Record<string, any> = {};
    for (const t of totals) {
      if (t._id) {
        summaryMap[String(t._id)] = {
          daysPresent: t.daysPresent,
          totalHours: (t.totalMinutes / 60).toFixed(1),
          lastAttendanceDate: t.lastAttendanceDate,
        };
      }
    }

    const todayMap: Record<string, any> = {};
    for (const log of todayLogs) {
      const aId = log.agentId;
      if (aId) {
        todayMap[String(aId)] = log;
      }
    }

    return {
      summaryMap,
      todayMap,
    };
  }
}
