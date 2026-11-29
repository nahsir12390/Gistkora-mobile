# GistKora gap register

Baseline: backend 5f9f8fa (157 tests, 2544 assertions); mobile 92f266b (32 passed, 3 skipped, analyzer clean), user-reported local results. Existing suite success does not establish dedicated coverage for every change. Both development branches remain unmerged.

Status: Open = unresolved; Partial = changes made, acceptance outstanding; Decision = product policy needed; Planned = feature integration outstanding; Closed = prior audit resolved.

| ID | Gap | Status |
|---|---|---|
| GK-001 | Match termination targets correct match | Open |
| GK-002 | Unmatch after eligibility changes | Open |
| GK-003 | Reconnection chat history | Decision |
| GK-004 | Eligibility normalization | Closed |
| GK-005 | Private profile access for connections | Decision |
| GK-006 | Connection request authorization | Open |
| GK-007 | Independent post/profile visibility explanation | Open |
| GK-008 | Google JWKS rotation | Open |
| GK-009 | Device session management | Open |
| GK-010 | Gist Trail author identity | Decision |
| GK-011 | Like count visibility semantics | Decision |
| GK-012 | Media cleanup recovery | Open |
| GK-013 | Community owner blocking | Decision |
| GK-014 | Community ownership continuity | Decision |
| GK-015 | Push provider calls under DB lock | Open |
| GK-016 | Notification dispatch recovery | Open |
| GK-017 | Historical moderation evidence | Open |
| GK-018 | Suspension expiry monitoring | Open |
| GK-019 | Specialist safety workflow | Open |
| GK-020 | Admin role scalability | Open |
| GK-021 | Audit log protection | Open |
| GK-022 | Critical report prioritization | Open |
| GK-023 | Image decoding memory limits | Open |
| GK-024 | Dating recommendation quality | Partial |
| GK-025 | Background service monitoring | Open |
| GK-026 | Dating navigation and discovery | Partial |
| GK-027 | Community journey | Planned |
| GK-028 | Profile partial save | Partial |
| GK-029 | Relationship capabilities | Partial |
| GK-030 | Disconnect confirmation | Partial |
| GK-031 | Account-specific draft recovery | Partial |
| GK-032 | Duplicate gist prevention | Partial |
| GK-033 | Individual image editing | Open |
| GK-034 | Refresh error visibility | Partial |
| GK-035 | Field validation feedback | Partial |
| GK-036 | Session expiration | Partial |
| GK-037 | Account isolation | Partial |
| GK-038 | Offline logout | Partial |
| GK-039 | Protected media expansion | Planned |
| GK-040 | Accessible age policy | Open |
| GK-041 | Restricted account safety controls | Open |
| GK-042 | Session bootstrap efficiency | Open |
| GK-043 | Discovery context | Open |
| GK-044 | Relationship state synchronization | Partial |
| GK-045 | Discovery list scalability | Open |
| GK-046 | Accessibility | Open |
| GK-047 | Dark mode | Open |
| GK-048 | Motion and transitions | Partial |
| GK-049 | Android production signing | Open |
| GK-050 | iOS OAuth configuration | Open |
| GK-051 | End-to-end integration tests | Open |
| GK-052 | Network counts and request access | Partial |
| GK-053 | Stale open gist details after privacy changes | Open |

Next batch: GK-053, GK-033, GK-031; add dedicated network summary coverage. Prioritize privacy over cosmetic work. No production feature flag activation or main merge without approval. Each closure requires relevant regression coverage and device acceptance where applicable. Policy decisions must be explicitly approved.
