# CrediSafe iOS privacy data inventory (release engineering)

This inventory describes the native iOS client source at the current release-candidate branch. It is an engineering input to the public privacy notice and App Store Connect privacy answers, not a substitute for legal review.

| Data | Why the app uses it | Linked to account | Tracking |
| --- | --- | --- | --- |
| Name and email address | Sign-in and account display | Yes | No |
| Account/user ID | Authenticate and associate journeys, vehicles and progression | Yes | No |
| Installation/device ID | Bind refresh sessions to an installation | Yes | No |
| Precise location and location timestamps | Record an explicitly started journey and provide route evidence for server verification | Yes | No |
| Driving/motion telemetry, safety events and vehicle details | Preserve journey evidence, derive server-side verification and show the user's vehicles/history | Yes | No |

The iOS app records location and motion only during an explicitly started journey. It sends journey evidence to the CrediSafe API; account and trip data are stored in the CrediSafe backend database. Road-context lookups use the backend's road-context service. The website companion uses a separate Supabase identity. A mobile-account deletion disconnects that website association but does not delete the separate website identity; the user must use its own account-deletion process.

The iOS release keeps reward finalization disabled. The backend is the source of truth for eligibility, XP and reward points; this iOS build does not calculate rewards locally.

Before publication, the product owner must verify the legal controller name, support/privacy contact, actual retention schedule, all current hosting/subprocessor locations, and the website's separate account-deletion process. Publish the reviewed public privacy policy and use its live URL in the app and App Store Connect. Do not treat this engineering inventory as a published privacy notice.
