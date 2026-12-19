# Abra Travels: what is done, and the App Store (iPhone) work

Written 3 December 2026. Project folder: `D:\New_project\abra-travels`.

## 1. The four apps

| App | Folder | Name on phone | App ID / bundle ID | Version |
|---|---|---|---|---|
| Customer | `apps/customer_app` | Abra Travels | `com.abratravels.customer` | 0.1.0 (1) |
| Driver | `apps/driver_app` | Abra Travels Captain | `com.abratravels.driver` | 0.1.0 (2) |
| Admin | `apps/admin_app` | Abra Travels Workspace | `com.abratravels.workspace` | 0.1.0 (1) |
| Client portal (bus owners) | `apps/client_portal` | Abra Travels Partner | `com.abratravels.partner` | 0.1.0 (1) |

## 2. What is done

### Language (earlier work)
- Customer and driver apps follow the chosen language (8 languages) for the app's own text.
- Translations were made by machine (Gemini) with some written by Claude. **No native speaker has reviewed them.**
- Ticket PDF is in English only.
- Server text, the welcome tour page and the assistant labels are partly or fully in English.

### Driver app fixes
- Passenger list now shows passengers; manual check-in works (checked on a test server).
- Profile shows the phone number.
- Assistant (robot icon) and SOS buttons are in their own row above the tabs.
- Dark Mode switch is commented out.

### Server address
- Release builds of all four apps use `https://api.abra-travels.com` (live updates use the same address).
- Debug and profile runs use the local backend (port 4000). `--dart-define=ABRA_API_BASE_URL=...` overrides it.
- The customer, admin and portal builds still contain the text `10.0.2.2` (emulator code, not used in release).

### Android
- Upload signing key: `D:\New_project\abra-secrets\abra-upload.jks`, alias `upload`.
  Each app reads it from `android/key.properties`. **Back up the key and password. Never share or commit them.**
- Signed `.aab` files were built for all four apps; signed `.apk` files for customer, admin and portal.
  The driver `.apk` is older and test-signed: rebuild it before using it.
- `google-services.json` added to the customer app; Web client ID built into the sign-in code.
- Driver app: background location permission removed, so **live location works only while the app is open on screen**.
- Admin and portal: Android setup added; Download and View open the phone's share sheet; portal call and WhatsApp links open phone apps. **Not tried on a phone.**

### Google Play (as last checked, 2 December)
- Customer: closed testing release available to selected testers.
- Driver: closed testing submission published; internal testing has build 2.
- Public release needs at least 12 testers opted in for 14 days (personal account).
- Declare **trader status** by 1 February 2027.
- Admin and portal: **not uploaded**. Old drafts "Abra Admin" (`com.abratravels.admin`) and "Abra Operator" (`com.abratravels.operator`) have different IDs; create new apps for `workspace` and `partner`.

### Firebase (project `abra-travels`)
- Android app `com.abratravels.customer` has the SHA-1 and SHA-256 of both the upload key and Google Play's signing key.
- Google sign-in is enabled; Google Cloud has the Android entry for Google Play's SHA-1.

## 3. Open problems

1. **Google sign-in fails in the Play-downloaded customer app** ("Sign-in failed. Please try again."). It worked in the `.apk`. Google Play's fingerprints were added on 3 December; retest after a few hours. If it still fails, read the phone's log over USB.
2. Admin and portal screens are not checked on phone size.
3. No push notification setup for driver, admin or portal (`google-services.json` not added).
4. The usual Gradle cache `D:\.gradle` is damaged. Builds were run with `GRADLE_USER_HOME=D:\gradle-home-abra`.
5. Drive C: was nearly full during the builds.

## 4. App Store (iPhone): current state

**No iPhone build has been made or tested.** This computer runs Windows; building needs a Mac with Xcode, or a cloud Mac service.

| Item (from the project files) | Customer | Driver | Workspace | Partner |
|---|---|---|---|---|
| iOS folder and bundle ID | Yes | Yes | Yes (new) | Yes (new) |
| `GoogleService-Info.plist` | **Missing** | Missing | Missing | Missing |
| Signing team set in Xcode | **No** | **No** | **No** | **No** |
| `Podfile` | Not there yet (Flutter creates it on a Mac) | same | same | same |
| Permission texts | Location, microphone, speech | Camera, location, microphone, speech | Photos | Photos |
| Background mode | Remote notification | **Location** | None | None |
| Maps setup in `AppDelegate` | Present (key not checked) | Present (key not checked) | **Missing** | **Missing** |
| Entitlements file | Yes (includes Sign in with Apple) | None | None | None |
| Icon | Own | Own | Copy of customer | Copy of customer |

## 5. App Store: steps

### Accounts and Mac
1. Apple Developer Program account (yearly fee). An organisation account suits a business.
2. A Mac with a current Xcode, Flutter and CocoaPods, or a cloud build service such as Codemagic.

### Apple Developer and App Store Connect
3. Register the four bundle IDs above. **They cannot be changed after upload.**
4. Turn on the capabilities each app needs (Push Notifications; Sign in with Apple for the customer app).
5. Create the app records in App Store Connect.

### Project setup (on the Mac)
6. Add an iOS app in Firebase for each app that uses Firebase, and add `GoogleService-Info.plist`.
7. For Google sign-in on iPhone, add the reversed client ID as a URL scheme (none is set now).
8. For Apple sign-in, enable the Apple provider in Firebase.
9. Add the Maps API key where maps are used, restricted to the bundle ID.
10. Select the signing team in Xcode.
11. Build: `flutter build ipa --release` in each app folder, then upload with Xcode or Transporter.

### Testing
12. Use **TestFlight** first. Test sign-in, booking, payments, maps, notifications, download and share.

### Review
13. Privacy policy: `https://abra-travels.com/privacy-policy.php` (check it covers every app).
14. Fill in App Privacy answers, age rating, screenshots and description.
15. Give reviewers a working test sign-in that cannot change real data.
16. Account deletion must be available in apps where people create accounts (check the customer app's delete screen works).
17. **Driver background location:** the iPhone app still declares it. Either justify it to Apple with a demonstration, or remove it as was done on Android.
18. **Workspace (staff only):** Apple may reject it as a public app. Consider unlisted or private (Apple Business Manager) distribution.
19. Check payments: bus tickets are a real-world service paid through Razorpay; confirm the current App Store rules before submitting.

## 6. Useful commands

Local run (each app folder): `flutter run`

Android release (Windows Command Prompt):

```
cd /d D:\New_project\abra-travels\apps\customer_app && set GRADLE_USER_HOME=D:\gradle-home-abra&& flutter build appbundle --release
```

Change the folder for each app. Raise the number after `+` in `pubspec.yaml` before every new upload.

Files: `build\app\outputs\bundle\release\app-release.aab` and `build\app\outputs\flutter-apk\app-release.apk`.

## 7. Backups made

Folders starting with `backup_task_` in `D:\New_project\abra-travels` hold copies of files before changes.
Claude made no Git commits. Before building on a Mac, get these changes to the Mac (commit or copy),
and never include `key.properties` or the key file.

All builds use the **live shared database**: anything created while testing on a phone is real data.
