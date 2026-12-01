# Phase 11D dating and matching

Dating profile photos use a one-to-one private database record and never fall back to a social photo. Flutter previews the selected image before upload, and Laravel validates the format, dimensions and file size, then decodes and re-encodes to JPEG without the original metadata. The owner can replace or remove it. Deleting the dating profile cascades to the photo row.

Candidate photo endpoints require the same authenticated discovery scope as the card. A blocked, paused, opted-out, suspended, hidden or otherwise ineligible candidate is excluded. A viewer also loses access when their discovery readiness changes. Likes and matches use separate authenticated photo URLs. A like photo requires a current outgoing like, and a match photo requires an active mutual match. All three contexts require current dating participation, visibility, adult eligibility, reciprocal preferences, and no block. Authenticating as the owner allows private maintenance while a dating profile is hidden or paused, subject to the account's adult access gate. Image responses use no-store. Flutter retains bytes for the current protected-media provider lifecycle and refreshes after local relationship changes, explicit dating refresh, and app resume. A remote change takes effect on a fresh request, so an uninterrupted foreground card can remain visible until refreshed.

Discovery reporting and blocking resolve dating profile IDs on the server. Reports enter the existing user report and moderation case pipeline. Blocking uses the same transactional social graph service as ordinary account blocking. The match confirmation offers a direct route to matches. Accept, decline, cancel, block, withdraw, and unmatch use the current account's authorized APIs. Accepted connections display a disabled Open chat control until Phase 11E supplies the mobile messaging integration.

Manage existing matches is accessible from Dating and eligible account-status screens. It uses a separate authenticated read that exposes only owned match IDs and dates even when discovery or matching is disabled. Ending a match preserves an accepted social connection. It grants no access to the other person's profile, media, or contact details.

## Automated verification

- Laravel full suite on gistkora_test passed 162 tests with 2,719 assertions. The focused dating suite passed 19 tests with 382 assertions.
- Flutter default suite passed 37 tests with three preview-only skips. Flutter analysis, Dart format, and Laravel Pint passed.
- Composer reported no security advisories. No schema changes were required for this checkpoint.

## Two-account Galaxy S21 acceptance plan

Use two authorized synthetic accounts, A and B, in a disposable isolated acceptance environment. Enable discovery and matching only in that environment. Keep messaging, voice notes, notifications, and live rooms disabled. Use two different synthetic social and dating photos so a fallback is easy to detect. Reload the screen or reopen the app after each remote state change.

1. Sign in as A and B, complete the current MVP declaration and basic profile, opt into dating, and set reciprocal preferences. Give both accounts private social profiles and allow connection requests.
2. As A, pick a dating photo, cancel the preview, then repeat and save. Replace it and confirm the updated photo. As B, confirm discovery shows the dating photo and never shows A's social photo.
3. As B, remove B's photo, confirm A sees a fallback, and upload a replacement. Capture an authenticated candidate image path through the isolated test client. Verify a signed-out request fails.
4. As A, report B from discovery before matching. Verify the existing moderation sync imports the report. A passes B and confirms the card is removed. Use another disposable pair or wait for the configured pass expiry before testing mutual likes.
5. A likes B. Confirm A sees the entry in My likes. B likes A. Confirm the match dialog opens Your matches and A sees the same match on refresh.
6. A sends a social connection request. Verify outgoing status in matches and network views. B accepts, and both show Connected with Open chat disabled. Repeat with a disposable pair to exercise decline and cancel.
7. Pause B or make B hidden, then confirm a fresh match-photo request is denied where the photo was previously visible. From A's Manage matches screen, end the match and verify the accepted social connection remains. Repeating the server unmatch is safe.
8. Use a fresh disposable pair to block from discovery and then from an existing match. Verify live requests deny photo access and the applicable dating and social edges are removed.
9. Delete an isolated dating profile. Verify the dedicated image disappears and the ordinary social photo is unchanged. Capture the device, build, checks, and failures in the acceptance record.

This checklist is prepared for device execution. Automated checks do not substitute for running it.


## Galaxy acceptance environment

Use the loopback Laravel listener on port 8011 and ADB reverse over USB. Set discovery and matching to true in the listener process only. Keep other gated features false. Use the dedicated Google accounts and synthetic images only, and never use the automated test database for this interactive run. The debug APK targets the USB tunnel and uses the already configured public Google server client ID. Sign out through in-app settings when switching accounts. Stop the dedicated listener and remove only the port 8011 ADB reverse when the run ends.

The photo migration was verified as already applied in batch 19 on both gistkora and gistkora_test. Neither database needed a migration or reset.

## Final verification and visual review

- The final Laravel suite passed 163 tests and 2,740 assertions. The focused dating suite passed 20 tests and 403 assertions.
- Flutter passed 39 default tests with three preview-only skips and four separately enabled preview tests. Analysis and format checks passed. The dating refresh regression checks that a previously loaded match photo is fetched again.
- Source review confirmed the discovery photo has a dedicated card area, activity rows show a dating avatar and clear controls, and the match confirmation has distinct continue and view-matches actions. The editor exposes photo preview, visibility and biography consent. Physical review of spacing, keyboard scrolling, large text, and photo cropping remains part of the device run.


## Galaxy S21 checkpoint

Two dedicated Google accounts signed in. The phone restored its session after an update. Account A reviewed and approved the grouped editor layout and saved a dating photo. Account B set up dating and viewed A's photo in discovery. B reported A's synthetic card, passed, and liked A after the temporary one-minute pass expired. Account A then liked B. The phone showed the mutual match and B's dating photo, and Laravel recorded an active match. The test pair already had an accepted social connection when the run began.

The Galaxy screenshots exposed clipped form helper copy and a match status row that wrapped one word across lines. The revised screens use a pinned editor Save action, a photo-led discovery card, a direct View likes action, and a dedicated relationship panel inside each match card.

The Galaxy run also verified photo replacement, removal and re-upload, reports before and after matching, the match photo and its disappearance after a participant paused, and the explicit Manage matches unmatch flow. Laravel confirmed the match terminated with the unmatched reason and the existing social connection remained accepted. An 18?50 dating preference was saved through the phone, reopened, and checked in the database on December 1. The updated match design was accepted on-device. The empty match state now links directly to match management.

Fresh connection request and acceptance and blocking passed in the isolated Laravel suite. The phone pair already had a social connection which the user asked to preserve. A separate disposable pair is needed for those device checks and to view a new outgoing-like photo after this test pair's terminal unmatch. Direct expired match-photo URL denial was verified in Laravel. The Galaxy verified the card and photo disappeared from the app after refresh.

Final acceptance APK is build/app/outputs/flutter-apk/GistKora-Phase-11D-acceptance-final-debug.apk, 210143689 bytes, built November 30, 2026, and installed on the Galaxy December 1. The dedicated listener and USB reverse are stopped at the end of acceptance. The test profile paused during the run remains paused.

## Checkpoint risk triage

The gap register records 57 findings. Counts are 4 Verified, 1 Verified in automation, 1 Verified for covered paths, 30 Partial, 11 Open, 6 Decision, 1 Planned, 2 Implemented and unverified, and 1 Implemented with device acceptance pending. Severity below is a checkpoint assessment based on the affected privacy, safety, or release workflow. No unresolved issue is confirmed critical.

- Before Phase 11E integration, agree on reconnection history (GK-003) and private-target request context (GK-006), and keep accepted-connection, block and account-switch authorization regressions as entry checks. GK-051 and GK-056 track the pending physical acceptance scope. GK-037, GK-038, GK-039, GK-044 and GK-055 require messaging-specific access, session, media and invalidation coverage before enabling private chat.
- Before public launch or enabling the relevant features, resolve push delivery lock and recovery (GK-015, GK-016), moderation evidence, escalation, audit and critical triage (GK-017, GK-019, GK-021, GK-022), decoder stress limits (GK-023), worker and suspension monitoring (GK-018, GK-025), restricted-account recovery (GK-041), stale gist privacy (GK-053), production Android signing (GK-049), and iOS OAuth (GK-050) if iOS ships.
- Other catalogued decisions, polish, performance and planned modules can follow their feature roadmaps. GK-054 tracks context-authorized dating photos, GK-055 foreground freshness, GK-056 physical acceptance and GK-057 large-text Home composer overflow.

## Final development checkpoint

Backend development branch fix/dating-demographics was verified and pushed at 039f6ddcbb8f5f9b0e438a2f6109ee9f42770917. Mobile development branch fix/phase-11c1-session-privacy carries this record.

The December 1 checkpoint reran Laravel with 163 passing tests and 2,740 assertions and Flutter with 39 passing tests and 3 preview-only skips. The separate preview run passed four tests. Pint, Dart format, Flutter analysis, and Composer audit passed.

The additional device run reached the Galaxy Google chooser. Laravel observed the earlier test account signing back in, and no new disposable pair was verified. The user chose to skip the remaining device cases and move on. Keep GK-054 and GK-056 open for the outgoing-like photo, fresh request and acceptance, dating block and the complete disposable account-switch scenario. Earlier physical and automated evidence remains valid. The earlier pair and its accepted connection were preserved. The temporary listener and USB reverse were removed and all seven regular runtime feature switches were verified off.
