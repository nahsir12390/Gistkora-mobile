# GistKora gap register

Baseline: backend 5f9f8fa (157 tests, 2544 assertions); mobile 92f266b (32 passed, 3 skipped, analyzer clean), user-reported local results. Existing suite success does not establish dedicated coverage for every change. Both development branches remain unmerged.

Status: Open = unresolved; Partial = changes made, acceptance outstanding; Decision = product policy needed; Planned = feature integration outstanding; Closed = prior audit resolved.

| ID | Gap | Current status | Evidence or remaining work |
|---|---|---|---|
| GK-001 | Match termination targets correct match | Verified | Pair-locked owned match termination covered by DatingMatchingTest. |
| GK-002 | Unmatch after eligibility changes | Verified in automation | Owned match management and unmatch after eligibility changes covered by DatingMatchingTest and Flutter widgets. |
| GK-003 | Reconnection chat history | Verified in automation | Approved December 1, 2026. PrivateMessagingTest verifies that a pending request cannot restore access and that a newly accepted connection restores retained history to both participants. |
| GK-004 | Eligibility normalization | Verified | EligibilityPolicy normalizes legacy ineligible to rejected. |
| GK-005 | Private profile access for connections | Decision | Accepted connections do not independently unlock a private profile. |
| GK-006 | Connection request authorization | Partial | SocialGraph checks consent, adult eligibility, blocking and cooldown. Private-target request context policy remains open. |
| GK-007 | Independent post/profile visibility explanation | Partial | Both visibility controls are labeled. Their independence needs clearer explanation. |
| GK-008 | Google JWKS rotation | Verified | GoogleAuthenticationTest covers one bounded refresh for an unknown cached signing key. |
| GK-009 | Device session management | Open | Current-token logout exists, per-device session management is missing. |
| GK-010 | Gist Trail author identity | Decision | ReadFeed applies author visibility. Private-author presentation needs approval. |
| GK-011 | Like count visibility semantics | Decision | Blocked-user like-count semantics need a policy. |
| GK-012 | Media cleanup recovery | Partial | FeedImages attempts cleanup. Durable reconciliation remains open. |
| GK-013 | Community owner blocking | Decision | CommunityAccess excludes blocked owner pairs. Member continuity needs a policy. |
| GK-014 | Community ownership continuity | Decision | Ownership succession and continuity need product rules. |
| GK-015 | Push provider calls under DB lock | Open | DeliverPush still calls the provider inside a device row lock. |
| GK-016 | Notification dispatch recovery | Partial | NotificationInbox queues after commit. Failed dispatch recovery remains open. |
| GK-017 | Historical moderation evidence | Partial | Evidence reads are authorized and audited. Historical content retention needs a policy. |
| GK-018 | Suspension expiry monitoring | Partial | Suspension expiry is scheduled. Heartbeat and overdue alerts remain unverified. |
| GK-019 | Specialist safety workflow | Partial | Specialist flag and critical priority exist. Assignment and deadlines remain open. |
| GK-020 | Admin role scalability | Open | Admin management exists. Delegation and granular roles remain open. |
| GK-021 | Audit log protection | Partial | AdminAudit records actions. Export access, retention and tamper protection remain unverified. |
| GK-022 | Critical report prioritization | Partial | Case priorities exist. Automatic triage and response targets remain open. |
| GK-023 | Image decoding memory limits | Partial | File and dimension limits exist. Decoder memory stress coverage remains open. |
| GK-024 | Dating recommendation quality | Partial | Reciprocal filtering and deterministic ranking exist. Scale and recommendation quality remain unverified. |
| GK-025 | Background service monitoring | Open | Worker and scheduler health monitoring remain unverified. |
| GK-026 | Dating navigation and discovery | Partial | Dating navigation, discovery and mutual matches verified on the Galaxy. Remaining physical checks are listed under GK-056. |
| GK-027 | Community journey | Planned | Community list exists. Full mobile membership, posting and live journey remain future work. |
| GK-028 | Profile partial save | Partial | Profile editor reports which stages saved. Retry regression remains open. |
| GK-029 | Relationship capabilities | Partial | Relationship capabilities and match actions exist. Context policy and broader acceptance remain open. |
| GK-030 | Disconnect confirmation | Implemented, unverified | Disconnect confirmations exist in profile and network lists. Cross-screen acceptance pending. |
| GK-031 | Account-specific draft recovery | Partial | Text drafts are account-scoped. Image and restart recovery incomplete. |
| GK-032 | Duplicate gist prevention | Partial | Author-scoped gist retries tested. Client submission key does not survive restart. |
| GK-033 | Individual image editing | Implemented, unverified | Individual photo removal exists. Combined retain/replace and failure recovery need coverage. |
| GK-034 | Refresh error visibility | Partial | Feed retry is tested. Refresh can discard appended pages before success. |
| GK-035 | Field validation feedback | Partial | Forms provide errors. Consistent field-level feedback remains unverified. |
| GK-036 | Session expiration | Verified | Auth flow tests cover centralized current-session 401 handling. |
| GK-037 | Account isolation | Verified for covered paths | Auth and social tests cover old responses, late logout and protected media scope disposal. Draft switching needs broader coverage. |
| GK-038 | Offline logout | Partial | Offline logout clears local credentials. Server revocation needs connectivity. |
| GK-039 | Protected media expansion | Partial | Protected profile, gist and dating images exist. Broader media remains planned. |
| GK-040 | Accessible age policy | Partial | Policy version is displayed. Full accessible policy navigation remains open. |
| GK-041 | Restricted account safety controls | Partial | Restricted users can access notices and match termination. Appeals and recovery acceptance pending. |
| GK-042 | Session bootstrap efficiency | Open | Session bootstrap latency and call count remain unmeasured. |
| GK-043 | Discovery context | Partial | Cards show age, state, intention and consented biography. Compatibility context remains limited. |
| GK-044 | Relationship state synchronization | Partial | Local graph and dating invalidation, resume and explicit refresh exist. Remote changes require a refresh. |
| GK-045 | Discovery list scalability | Partial | Social discovery appends cursor pages. Dating uses page replacement. Large lists unverified. |
| GK-046 | Accessibility | Partial | Navigation semantics and compact layouts tested. TalkBack, large text and contrast device review pending. |
| GK-047 | Dark mode | Open | Flutter uses one light theme. |
| GK-048 | Motion and transitions | Partial | Standard route and match transitions exist. Reduced motion remains open. |
| GK-049 | Android production signing | Open | Android release configuration still references debug signing. |
| GK-050 | iOS OAuth configuration | Open | iOS OAuth callback configuration and device verification pending. |
| GK-051 | End-to-end integration tests | Open | Backend and mocked Flutter suites cover key flows. Two Google accounts completed sign-in, dating setup, discovery, pass, one-way like and mutual match on the Galaxy. Remaining journey checks are tracked below. |
| GK-052 | Network counts and request access | Partial | Network summary and request shortcuts exist. Badge lifecycle acceptance pending. |
| GK-053 | Stale open gist details after privacy changes | Partial | Gist Trail rechecks on local relationship changes. Remote privacy changes need a fresh read. |

Next batch: GK-053, GK-033, GK-031; add dedicated network summary coverage. Prioritize privacy over cosmetic work. No production feature flag activation or main merge without approval. Each closure requires relevant regression coverage and device acceptance where applicable. Policy decisions must be explicitly approved.

## Newly tracked dating gaps

| ID | Status | Evidence or remaining work |
|---|---|---|
| GK-054 | Implemented, device acceptance pending | Likes and matches have context-authorized dating photo URLs. DatingMatchingTest checks loss of access after pause and unmatch. The Galaxy verified a match photo and its removal after pause. The Likes photo remains automation-verified. |
| GK-055 | Partial | Dating refreshes on resume and local relationship updates. A remote change during continuous foreground viewing becomes visible on the next refresh. |
| GK-056 | Open | The Galaxy run verified two logins and a mutual match. Unmatch, post-match reporting and refresh-based photo revocation verified. Fresh request, acceptance, block and the outgoing-like photo screen need a disposable pair for physical checks. |
| GK-057 | Verified in automation | The Home composer actions stack when they do not fit. A widget test verifies both actions at a 280 logical-pixel width with 1.5x text. |

## Chat gaps reviewed December 4, 2026

| ID | Gap | Current status | Evidence or remaining work |
|---|---|---|---|
| GK-058 | Background phone alerts on staging | Verified on Galaxy | Render startup commit 533fce8 gave the worker access to the Firebase service-account file. The user confirmed background notifications worked on December 4, 2026. Worker monitoring and dispatch recovery are tracked separately in GK-025 and GK-016. |
| GK-059 | Older chat history interrupts the conversation | Partial | Flutter appends older cursor pages to the timeline and keeps the composer enabled. Regression coverage verifies an older-page failure can be retried with recent messages still visible. Physical scroll and keyboard checks are pending. |
| GK-060 | Drafts and pending sends are held in memory | Partial | Text drafts and failed text sends use secure storage scoped to backend, account and chat. Widget coverage verifies restoration, account isolation and idempotent retry. Voice recordings still use memory. |
| GK-061 | Reply gestures on the Galaxy | Partial | Reply selection, cancellation, and retry are covered in widget tests. Physical keyboard, gesture discoverability, and screen reader behavior need device acceptance. |
| GK-062 | A retried chat deletion can hide newer messages | Verified in automation | Flutter submits the last displayed message ID. Laravel advances only the requesting participant's history marker and preserves messages received after the confirmation boundary. |
| GK-063 | Interactive chat two-device acceptance | Partial | The Laravel and Flutter activities are implemented. Verify live collection updates, game turns, locked-screen invitation alerts, and access revocation on two isolated phones. |
| GK-064 | Interactive chat PostgreSQL acceptance | Verified in automation | The three migrations and messaging regressions ran on isolated PostgreSQL 16.4, including simultaneous game choices from two worker connections. |
| GK-065 | Android system notification tap routing | Partial | Foreground Open actions and Android push taps resolve a notice ID through the current authenticated account. Routing and account-switch regressions cover denied destinations and expired invitations. Background, cold-start and locked-screen taps still need staging device acceptance. |
