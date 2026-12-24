/// How often the agent's screen asks whether the customer has reviewed the visit.
///
/// The customer gives the review from their own phone, behind a link the server sends them (or in the customer
/// app). The agent never types it. Whether the step is offered or needed comes from the server: see
/// lead_features.dart.
const leadReviewPollSeconds = 5;
