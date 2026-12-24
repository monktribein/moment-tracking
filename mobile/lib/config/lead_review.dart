import '../demo/demo_server.dart';

/// Whether completing a lead waits for the customer's own review.
///
/// The customer gives the review from their own phone: the app asks the server to send them a link and an
/// OTP (like the complaint rating page), the customer rates and enters the OTP there, and the agent's app
/// only shows "waiting" and then the verified review. The agent never types the review or the OTP.
///
/// The screens are ready, but the server cannot do this yet, so it is off in the live app. Turn it on
/// with `--dart-define=LEAD_OTP=true` once the server has the calls below. Demo mode has it on.
///
/// What the server needs (Field agent routes, `/lead-collection/agent/leads/:id/...`):
///
/// 1. `POST review-request` sends the lead's own phone (`contact.phone`) a link and a one-time code, where
///    the customer rates 1 to 5, writes a comment and enters the code. Answers
///    `{ "sent": true, "resendAfterSeconds": 30 }`.
/// 2. `GET review-status` answers `{ "status": "waiting" | "done", "rating": 1..5, "comment": "...",
///    "otpVerified": true }` (rating, comment and otpVerified only when done).
/// 3. `POST complete` (it exists) is refused with a 400 and a plain message until the review is done, and
///    then keeps the verified review with the completion: `review: { rating, comment }`, `otpVerified: true`.
const leadOtpReviewReady = bool.fromEnvironment('LEAD_OTP') || demoMode;

/// How often the agent's screen asks whether the customer has finished.
const leadReviewPollSeconds = 5;
