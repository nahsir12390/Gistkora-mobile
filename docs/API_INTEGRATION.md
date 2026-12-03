# API integration

The Dio client uses the versioned Laravel API and validates its base address. Responses unwrap the Laravel `data` object. It maps common HTTP errors, supports cancellation, retries a GET once for connection timeout or gateway failure, and has cursor and multipart foundations. Writes are never retried automatically.

Phase 11A uses `GET /api/v1/health` for connectivity and prepares token restoration with `GET /me/safety/status`, `GET /me/status` and `GET /me/eligibility`. Logout calls `POST /auth/logout` and clears local secure storage. Unauthorized tokens are discarded. A restricted session is routed to account status. The server remains the authority on eligibility and capabilities. Google identification, token issuance, and all feature writes are pending.


## Phase 11E text messaging

Flutter reads the server private_chat capability before enabling Chats and Open chat. The Chats tab uses the versioned inbox API. Open chat in accepted connections uses POST /conversations, then the conversation and history endpoints. Public profile display names can appear in authorized conversation summaries. Private profiles retain a generic label. The summary supplies the configured composer length.

The text composer keeps a UUID for an unchanged retry while the screen stays open. No chat history or draft is persisted by this integration. Opening or refreshing a conversation reads authorized history and sends a read acknowledgment for the newest visible incoming message. Current conversations recheck authorization on foreground and every 20 seconds while visible. Account changes hide the previous conversation and clear its draft. Authorization failures hide the thread and composer. Push remains outside the chat integration.

On Android, the conversation detail advertises voice-note limits only while voice notes are enabled. The composer records AAC-LC, previews it before sending and posts multipart audio to `POST /api/v1/conversations/{id}/messages/voice`. An unchanged retry sends the same client message UUID. Playback requests the protected audio route with the current session and releases the player when the conversation or authorization changes. Temporary recording files are removed after capture or disposal.

For controlled Android testing, run a local Laravel process with both messaging and voice enabled, reachable via ADB reverse. The backend needs FFmpeg and ffprobe on its PATH or set using `FFMPEG_BINARY` and `FFPROBE_BINARY`. Test record, preview, discard, send, retry, playback, block and account switching on an authorized test pair. Shared runtime flags remain disabled.

Local Galaxy S21 acceptance completed on 2 December 2026. The earlier dedicated pair used one test note. The sending account recorded and uploaded it, and the receiving account played the existing incoming note after signing in locally. Laravel served the protected audio endpoint during both playback checks. The isolated communications tests covered retry and revoked access. Hosted playback and two-phone staging acceptance are still pending.




### December 1, 2026 Galaxy S21 validation

The Galaxy used the original two dedicated Google test accounts and their accepted connection. A temporary loopback Laravel listener enabled text chat only. The default runtime remained disabled. The test preserved the existing connection and did not change either account's eligibility.

- Account A opened a chat through Connections. The empty state rendered, and the composer and Send button remained above the Samsung keyboard. A sent a synthetic text and saw the sent bubble.
- After login as B, the Chats inbox showed unread state. B opened A's message and sent a reply. Laravel recorded the corresponding read watermark.
- Temporarily removing the USB reverse tunnel produced a recoverable send error. The draft and Retry action remained visible. Restoring the tunnel and retrying produced one stored copy of the synthetic retry message.
- After switching back to A, the Galaxy showed the original bubble with Read, the two B messages, and a timestamp.
- Flutter changes preserve the mounted composer and keyboard during refresh, hide old history during authorization, and show local-time timestamps alongside receipts. The widget regression holds a refresh open to verify keyboard, draft and access behavior.

Older history cursor navigation and account-scope removal are covered by Flutter tests. Laravel's isolated tests verify cursor boundaries, replay of an already accepted message ID, refusal for a dating match alone, unauthorized reads, receipt progression, and block and disconnect revocation followed by history restoration only after acceptance. Blocking and disconnection were exercised only on isolated fixtures to preserve the Galaxy test pair. Physical pagination beyond the first page, unauthorized cross-account access, and a lost acknowledgment after server persistence were not performed on the phone.

Laravel passed 163 tests and 2,752 assertions. Flutter passed 44 default tests, with three preview-only skips, and four separately enabled preview tests. Analyzer and Pint passed.

The December 1 debug APK is build/app/outputs/flutter-apk/GistKora-Phase-11E-acceptance-debug.apk (210166766 bytes). All changes remain local. The acceptance listener and USB reverse were removed.

### Keyboard overflow follow-up

Replaced the fixed-height conversation loading skeleton with a compact progress indicator. Empty and error states scroll when space is tight. A constrained keyboard regression covers post-send revalidation with the keyboard open. On Galaxy S21 the corrected APK sent a synthetic message with the keyboard open, kept the composer visible, and logged zero RenderFlex overflow errors. Flutter passed 45 default tests, three preview-only skips and four preview tests. The corrected APK is GistKora-Phase-11E-keyboard-fix-debug.apk.

### Send feedback and navigation

Sending adds a pending bubble without reloading the thread. The POST response supplies the persisted message, which replaces the pending bubble and shows Sent. Normal history refreshes reconcile by server message ID. A failed send retains the draft and exposes a labeled Retry action using the same UUID for unchanged text. Empty inboxes link to Connections, and older history gives a direct route back to Latest messages.

The delayed-acknowledgment widget test verifies that existing history and the keyboard stay visible, the message transitions from Sending to Sent, and Send makes no history request. Flutter passed 46 default tests, three preview-only skips and four preview tests.


### Reverb chat updates

A mobile build can set `REVERB_WS_URL` and the public `REVERB_APP_KEY`. Use `wss://` for hosted services and loopback `ws://` for local debug builds. Laravel returns the current account's channel in `GET /api/v1/me/status` only when private messaging and real-time messaging are enabled and the account is eligible. Flutter sends the socket ID to the existing Sanctum-protected authorization endpoint, subscribes to the signed channel, and treats incoming events as refresh signals. Conversation polling continues during reconnects. The subscription closes when the account changes or all chat screens close. API authorization still applies to every refresh.


Conversation and inbox refreshes keep previously loaded content visible while the current account and relationship remain valid. Access failures still clear the thread. While typing, Flutter sends a rate-limited empty POST to the conversation typing endpoint. Laravel authorizes the current pair and sends only the conversation ID to the recipient's private Reverb channel. Flutter shows the indicator for five seconds after the most recent signal. Typing signals do not refresh history or affect receipts.


### In-app notifications

When the eligibility API advertises `in_app_notifications`, Home shows the Notifications bell. The app reads `GET /api/v1/me/notifications` and `GET /api/v1/me/notifications/unread-count`. It uses server cursors for older items, and `PUT /api/v1/me/notifications/{id}/read` or `PUT /api/v1/me/notifications/read-all` for read state. The unread badge refreshes while Home is visible, on resume, and after Reverb chat updates. Message and voice notices open an authorized chat, and connection notices open requests or accepted connections. Other categories appear as activity entries. The app uses only recognized destinations from the current authorized response.

For local testing set `IN_APP_NOTIFICATIONS_ENABLED=true` in the Laravel process. Push delivery remains off and requires separate configuration.


While the app is in the foreground, an authorized Reverb notification signal refreshes the unread count and inbox. A count increase plays the Android system notification tone. Initial loading and unchanged counts are silent. A 45-second foreground check remains available when the socket is offline. System push delivery and alerts while the app is closed remain separate.


Android background push requires a matching, Git-ignored `android/app/google-services.json`. With the Laravel `background_push` capability, Home ? Notifications ? Phone alerts offers explicit opt-in. The app requests Android permission, registers the Firebase token on `POST /api/v1/me/devices`, then saves the account push preference. Registration is refreshed for opted-in sessions and when Firebase rotates its token. Laravel binds each registration to the current Sanctum token and deletes it when that token is revoked after sign-out.
