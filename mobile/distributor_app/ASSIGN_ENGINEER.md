# Distributor / dealer: assign a field agent

The Service tab opens a request, shows a 5-step tracker, the visit details (field agent, date, note)
and an **Assign field agent / Change field agent** button.

The button shows when the login has the permission `complaints.assign` (`lib/assign_flag.dart`). The server gives it
to every distributor and dealer, for the complaints of their own customers only. To switch it off for a company, take
the permission away from the Distributor role (`PUT /v1/roles/:id/permissions`).

## Calls
- `GET /v1/complaints/engineers` -> `{ data: [{ engineerId, name, mobile, activeJobs }] }`, the least busy first
- `POST /v1/complaints/:id/assign` `{ engineerId, scheduledDate, note }`
- `POST /v1/complaints/:id/reassign` `{ engineerId, scheduledDate, note, reason }`
- `GET /v1/complaints` carries `engineerName`, `engineerMobile`, `scheduledDate`, `assignmentNote`
