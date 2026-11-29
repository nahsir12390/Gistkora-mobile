# API integration

The Dio client uses the versioned Laravel API and validates its base address. Responses unwrap the Laravel `data` object. It maps common HTTP errors, supports cancellation, retries a GET once for connection timeout or gateway failure, and has cursor and multipart foundations. Writes are never retried automatically.

Phase 11A uses `GET /api/v1/health` for connectivity and prepares token restoration with `GET /me/safety/status`, `GET /me/status` and `GET /me/eligibility`. Logout calls `POST /auth/logout` and clears local secure storage. Unauthorized tokens are discarded. A restricted session is routed to account status. The server remains the authority on eligibility and capabilities. Google identification, token issuance, and all feature writes are pending.
