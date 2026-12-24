import '../demo/demo_server.dart';

/// Whether updating a lead needs a check-in at the shop and a check-out afterwards.
///
/// The screens are ready, but the server has no per-lead check-in yet (the daily attendance check-in is a
/// different thing and is not used here), so it is off in the live app. Turn it on with
/// `--dart-define=LEAD_VISIT=true` once the server has the calls below. Demo mode has it on.
///
/// What the server needs (Field agent routes, `/lead-collection/agent/leads/:id/...`):
///
/// 1. `POST check-in` with `{ "location": { "lat", "lng", "accuracy" } }` starts a visit to this lead and
///    answers `{ "checkedInAt": "<ISO time>" }`. It refuses a second open visit with a plain message.
/// 2. `POST check-out` with the same body ends it and answers `{ "checkedInAt", "checkedOutAt" }`.
/// 3. The lead itself returns `visit: { checkedInAt, checkedOutAt }` (the last visit), so the app knows on
///    opening the update screen that the agent is already checked in.
const leadVisitCheckInReady = bool.fromEnvironment('LEAD_VISIT') || demoMode;

/// Beyond this many metres from the shop the app warns the agent before they check in (it does not block).
const leadVisitFarMetres = 500;
