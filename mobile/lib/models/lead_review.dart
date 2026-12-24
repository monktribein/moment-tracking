/// Where the customer's review of a lead stands, as the server reports it.
class LeadReviewStatus {
  const LeadReviewStatus({required this.done, this.rating, this.comment = '', this.otpVerified = false});

  final bool done;
  final int? rating;
  final String comment;
  final bool otpVerified;

  factory LeadReviewStatus.fromJson(Map<String, dynamic> json) => LeadReviewStatus(
        done: json['status'] == 'done',
        rating: (json['rating'] as num?)?.toInt(),
        comment: '${json['comment'] ?? ''}',
        otpVerified: json['otpVerified'] == true,
      );
}
