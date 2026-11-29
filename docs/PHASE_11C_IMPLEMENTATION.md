# Phase 11C implementation

The signed-in Flutter app uses Laravel for feed content, engagement, public profiles, discovery and relationships. The local development database and age policy are reused. See [Social feed](SOCIAL_FEED.md) and [Social connections](SOCIAL_CONNECTIONS.md) for endpoint and UI behavior.

Device testing uses the Galaxy S21, XAMPP MariaDB and Laravel through USB ADB reverse. Run adb reverse tcp:8000 tcp:8000 and build with the ignored .env.mobile.local.json file. This local build requires USB access to the development PC. A remote tester needs a reachable Laravel API and a suitable OAuth client configuration.

For a separate offline UI review APK, run flutter build apk --debug --dart-define=GISTKORA_PREVIEW=true and copy the resulting APK to a separate name. Use Open design preview on Welcome. The previews use sample data and do not require Laravel. Release builds exclude preview routes.

## Local image processing

Image uploads require the PHP GD extension. If the normal Laravel development server has GD disabled, run the bundled PHP executable with GD enabled for this process. From the Laravel public directory:

```powershell
php -d extension=gd -S 127.0.0.1:8001 ../vendor/laravel/framework/src/Illuminate/Foundation/resources/server.php
adb reverse tcp:8000 tcp:8001
```

The APK still calls localhost port 8000 on the phone. USB forwarding maps it to the GD-enabled Windows server on port 8001. This setup uses the same gistkora database and leaves the regular local server and global PHP settings alone.

## Verification

Flutter analysis passed and the default suite passed 28 tests. The preview-specific run passed four tests with the preview option. The complete Laravel suite on gistkora_test passed 154 tests and 2,536 assertions with GD enabled.

## Galaxy S21 UI and media checks

The signed-in navigation follows the handoff arrangement of Home, Discover, a central Create action, Chats, and Profile. Discover includes a Communities entry. The Chats action explains its availability while the messaging switch is disabled. Profile editing keeps its Save profile action visible and displays a preview of the selected photo.

On the Galaxy S21, a dedicated Google test account loaded the live feed, published a private text gist and a private image gist, and saved a profile photograph. The first image attempt exposed a missing GD setting in the local PHP process. Both media paths were verified after starting the GD-enabled local server. An automated reply initially landed on another post and was removed through the normal comment service.

[Before and after](../artifacts/android-phase-11c/profile-before-after.png) · [Home](../artifacts/android-phase-11c/07-home-refined.png) · [Discover](../artifacts/android-phase-11c/08-discover-refined.png) · [Uploaded profile photo](../artifacts/android-phase-11c/12-profile-uploaded.png)

The Galaxy S21 also verified liking and unliking the owned synthetic gist, adding a reply to it, editing it, and deleting it. The database confirmed the reply belonged to the owned gist and the gist was soft-deleted. The first dedicated test account is public and discoverable for the planned two-account test. Physical discovery of that account by the second account, follow and unfollow, connection acceptance, block and report, and the formal second-account restart check are pending because device testing was paused. The current feature switches remain disabled.
