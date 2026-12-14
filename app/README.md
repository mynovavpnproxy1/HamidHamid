# NOVA VPN Flutter client

The user-facing app has a single Connect/Disconnect control; it does not display raw profiles or provide configuration-management UI. The owner manages profiles through the separate backend `/admin` dashboard.

## Settings

- **Per-app VPN**: opens the installed-app list and stores the apps that should use the VPN. On the next connection the remaining launchable user apps are passed to the Xray engine as `blockedApps`. The Android package query permission is supplied by the `installed_apps` plugin.
- **Language**: opens a searchable picker covering the language list in `lib/l10n/app_language.dart`. Persian and English have full UI strings; other selections keep the native language name and correct text direction while using English as a fallback until translations are added.
- **One-tap disconnect**: the Home screen tracks the user's disconnect intent separately from native engine events. A late `CONNECTED` callback can no longer revive the session after the user disconnects, and the service retries a dropped stop command before reporting failure.

## Android setup

Install Flutter and the Android SDK. From this directory:

```sh
flutter create --platforms=android --org=com.novavpn --project-name=app --no-pub .
flutter pub get
flutter run --dart-define=API_BASE_URL=https://your-api.example
```

On Connect the app refreshes the active server directory, tries the last successful server first, then each other active server at most once. Profiles are requested just in time and held only in memory. The app considers a tunnel connected only after a native `CONNECTED` event. Connection attempts have a finite timeout.

## Important security and test status

On the first connection attempt, the app registers a device identity. New devices remain blocked until the owner approves them in `/admin` under «دستگاه‌های کاربران». After approval, the app obtains a short-lived client token and requests the selected profile over HTTPS. Missing credentials return 401 and unapproved devices return 403. Do not embed administrator credentials or a shared API key in the APK. A profile delivered to a user device cannot be guaranteed to be impossible to extract.

Build and test on an Android device before release. Never commit profiles or use public profiles pasted in chats for private traffic; consider those credentials disclosed. No build or real tunnel test is claimed from repository edits alone.
