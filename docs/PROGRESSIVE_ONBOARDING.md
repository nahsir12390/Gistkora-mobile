# Progressive onboarding

1. Google sign-in creates or restores an account through Laravel.
2. The authenticated app reads the current age policy version from GET /api/v1/me/eligibility. It requires an explicit 18+ answer and acceptance before sending is_at_least_18 and the server version as policy_version to PUT /api/v1/me/eligibility/declaration.
3. Laravel's complete_profile capability controls whether the app can offer basic profile setup. GET /api/v1/me/onboarding and GET /api/v1/me/profile provide progress and existing values. GET /api/v1/me supplies the verified account display name as a fallback. PATCH /api/v1/me/profile validates and saves display_name and username. The save response enforces uniqueness. There is no username availability endpoint.
4. Photos, biography, interests, location preferences and dating preferences remain optional.

Unknown declarations open age confirmation. A self-declared adult normally enters review_required and can complete an authorized basic profile. Self-declared adults with a complete profile and current policy acceptance reach the authenticated home shell. A current adult declaration satisfies the initial server-side age gate. Dating discovery, matching and private chat also require their respective feature switches and consent or relationship policies. Independent verification is a future option. Underage or rejected accounts reach a restricted screen. Suspended or safety-only sessions use the existing safety status and notice endpoints and can sign out. Status refresh obtains a new decision from Laravel.

The app stores no birth date, identity evidence or Google ID token. Confirmation references Laravel's current policy version and stores only the declaration Laravel already supports. Independent verification and moderation remain server decisions.
