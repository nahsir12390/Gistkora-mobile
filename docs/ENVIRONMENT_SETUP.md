# Environment setup

The Android emulator can reach the Laravel development host at `http://10.0.2.2:8000/api/v1`. Override using `--dart-define=API_BASE_URL=https://your-host/api/v1`. For a physical Android device, use the development machine's private LAN IPv4 address and a reachable Laravel listener. Android cleartext is debug-only and the API client limits it to emulator, loopback and private LAN addresses. Staging and production require explicit HTTPS. iOS verification requires an Apple development environment.

Flutter 3.47.2 and Dart 3.13.2 were detected with Temurin JDK 17.0.21, Gradle wrapper 9.3.1, Android platform 37 and a running Pixel 6a AVD. Flutter Doctor reported unknown Android SDK license status.
