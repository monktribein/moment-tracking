import 'package:eco_core/eco_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the Customer app shows "Visit reviews": a shop owner confirms a field agent's visit with an OTP
/// and rates it.
///
/// The screens are ready, but the server has no such calls yet, so it is off in the live app. Turn it on with
/// `--dart-define=VISIT_REVIEW=true` once the server has them. Demo mode has it on (the demo OTP is 123456).
///
/// What the server needs (customer routes, signed in as the customer whose phone the agent entered on the lead):
///
/// 1. `GET /v1/visit-reviews` lists the visits to review, newest first. Each row:
///    `{ id, shopName, agentName, visitedAt, minutes, status: "waiting" | "done", phoneMasked,
///       rating, comment, reviewedAt }` (the last three only when done).
/// 2. `GET /v1/visit-reviews/:id` gives one row.
/// 3. `POST /v1/visit-reviews/:id/send-otp` sends a 6-digit OTP to the phone on the lead (SMS or WhatsApp)
///    and answers `{ sent, resendAfterSeconds, phoneMasked }`.
/// 4. `POST /v1/visit-reviews/:id/submit` with `{ otp, rating (1-5), comment? }` checks the OTP and saves the
///    review. A wrong or old OTP answers 400 with a plain message ("That OTP is not correct."). On success
///    it answers the row with `status: "done"`.
///
/// The same OTP check is what lets the field agent complete the lead (see the Field app's config/lead_review.dart).
const visitReviewReady = bool.fromEnvironment('VISIT_REVIEW') || ecoDemo;

/// Length of the OTP.
const visitReviewOtpLength = 6;

/// [visitReviewReady] as a provider, so a test can switch it on.
final visitReviewEnabledProvider = Provider<bool>((_) => visitReviewReady);
