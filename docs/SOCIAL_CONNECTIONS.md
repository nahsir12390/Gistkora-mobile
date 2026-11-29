# Social connections

Discover uses GET /api/v1/people with optional search, shared, and cursor parameters. Search matches a username or display-name prefix. The directory excludes the viewer and blocked peers. It lists only eligible accounts with public, discoverable profiles. The shared-interest filter also respects whether the candidate shares their interests. Results include limited profile metadata and no location or contact data.

GET /api/v1/profiles/{username} opens a public profile. Profile editing uses PATCH /api/v1/me/profile, GET /api/v1/interests, PUT /api/v1/me/interests, and POST or DELETE /api/v1/me/profile/photo.

GET /api/v1/users/{peer}/relationship supplies follow and connection state. PUT or DELETE /follow changes a one-way follow. PUT /connection sends a request. POST /connection/accept, /reject, or /cancel updates a pending request. DELETE /connection removes an accepted connection. Request, connection, follow and block list screens use Laravel cursors. The client refreshes relationship state after conflict responses and leaves cooldown and crossed-request decisions to Laravel. Blocking and unblocking use PUT and DELETE /block. User reports go to POST /api/v1/me/reports.

Following and accepted connections are separate. Messaging and dating discovery are outside this phase. The current age gate recognizes a valid adult self-declaration and preserves independent verification as a distinct status. Public-launch decisions about age assurance, moderation capacity, and the approved verification policy remain open.
