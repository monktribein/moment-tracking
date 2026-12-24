import 'package:eco_core/eco_core.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Whether the Customer app shows "Visit reviews": a shop owner rates a field agent's visit and confirms the
/// review with an OTP.
///
/// The server decides: it lists `visit_reviews` in the signed-in customer's `features` when the company uses
/// field tracking and its WhatsApp messages (the OTP) are delivered. An older server sends no list, so the
/// screens stay hidden. The demo server lists it (the demo OTP is 123456).
///
/// The calls (a visit belongs to the customer whose phone number is on the agent's lead):
///
/// 1. `GET /v1/visit-reviews` lists the visits to review, newest first. Each row:
///    `{ id, shopName, agentName, visitedAt, minutes, status: "waiting" | "done", phoneMasked,
///       rating, comment, reviewedAt, otpVerified }`.
/// 2. `GET /v1/visit-reviews/:id` gives one row.
/// 3. `POST /v1/visit-reviews/:id/send-otp` sends a 6-digit OTP to that phone on WhatsApp and answers
///    `{ sent, resendAfterSeconds, phoneMasked }`.
/// 4. `POST /v1/visit-reviews/:id/submit` with `{ otp, rating (1-5), comment? }` checks the OTP, saves the
///    review and answers the row. A wrong or old OTP answers 400 with a plain message.
///
/// It is the same review as the one behind the WhatsApp link: once given in either place, it is done.
final visitReviewEnabledProvider = Provider<bool>((ref) {
  final auth = ref.watch(authControllerProvider);
  return auth is SignedIn && auth.user.hasFeature('visit_reviews');
});

/// Length of the OTP.
const visitReviewOtpLength = 6;
