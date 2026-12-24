/// Where the customer's review of a lead stands, as the server reports it.
class LeadReviewStatus {
  const LeadReviewStatus({required this.done, this.requested = false, this.rating, this.comment = '', this.otpVerified = false});

  final bool done;

  /// The customer was asked, on this or an earlier opening of the screen.
  final bool requested;
  final int? rating;
  final String comment;

  /// The customer gave it in the customer app and confirmed it with an OTP. Through the link there is no OTP.
  final bool otpVerified;

  /// The `review` kept on a lead: asked for, and answered once it has a rating.
  static LeadReviewStatus? ofLead(Object? json) => json is Map<String, dynamic>
      ? LeadReviewStatus.fromJson({...json, 'status': json['rating'] is num ? 'done' : 'waiting', 'requested': true})
      : null;

  factory LeadReviewStatus.fromJson(Map<String, dynamic> json) => LeadReviewStatus(
        done: json['status'] == 'done',
        requested: json['requested'] == true,
        rating: (json['rating'] as num?)?.toInt(),
        comment: '${json['comment'] ?? ''}',
        otpVerified: json['otpVerified'] == true,
      );
}
