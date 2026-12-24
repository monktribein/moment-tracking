import '../demo/demo_server.dart';

/// Whether a step of the visit is hidden, offered, or needed before going on.
enum StepNeed {
  off,
  optional,
  required;

  static StepNeed from(Object? name) => values.firstWhere((v) => v.name == name, orElse: () => off);
}

/// The steps of a lead visit that the server can do.
///
/// The server says so on sign-in and at every start (`features` in `POST /lead-collection/auth/login` and
/// `GET /lead-collection/auth/me`), so the app never offers a step the server would refuse. An older server
/// says nothing, and then they are all off. Which server settings switch them is in backend/README.md,
/// "A field agent's visit".
class LeadFeatures {
  const LeadFeatures({this.visitCheckIn = false, this.customerOtp = StepNeed.off, this.customerReview = StepNeed.off});

  factory LeadFeatures.fromJson(Object? json) => json is Map
      ? LeadFeatures(
          visitCheckIn: json['visitCheckIn'] == true,
          customerOtp: StepNeed.from(json['customerOtp']),
          customerReview: StepNeed.from(json['customerReview']),
        )
      : const LeadFeatures();

  /// Checking in at the shop before an update, and out after it.
  final bool visitCheckIn;

  /// The code the customer gets on their phone and tells the agent, before an update.
  final StepNeed customerOtp;

  /// The customer's own review of the visit, given on their phone, before the lead is completed.
  final StepNeed customerReview;

  Map<String, dynamic> toJson() => {'visitCheckIn': visitCheckIn, 'customerOtp': customerOtp.name, 'customerReview': customerReview.name};

  static const _everything = LeadFeatures(visitCheckIn: true, customerOtp: StepNeed.required, customerReview: StepNeed.required);
  static LeadFeatures _current = const LeadFeatures();

  /// What the signed-in agent's server can do (AuthService keeps it up to date). Demo mode shows every step.
  static LeadFeatures get current => demoMode ? _everything : _current;
  static set current(LeadFeatures value) => _current = value;
}
