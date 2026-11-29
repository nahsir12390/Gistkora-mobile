# Flutter architecture

`main.dart` boots Riverpod. The app module owns GoRouter and redirects on session changes. The core module configures Dio and Laravel response handling. The authentication module reads Sanctum credentials from secure storage and fetches server status and eligibility. The design module provides shared brand tokens and components.

Preview presentation lives in a separate feature module. Its routes require a compile-time debug flag. Sample actions use ephemeral UI state and do not call Laravel. Future real features should move into separate modules as their repositories and UI are implemented.
