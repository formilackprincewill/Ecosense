# EcoSense — Full Project Analysis & Improvement Roadmap

**Tech Stack Audited:** Flutter (Dart SDK `^3.9.0`), Provider, Supabase (`supabase_flutter`), OpenStreetMap (`flutter_map`), `sensors_plus`, `flutter_sound`, `light`, `geolocator`, ASP.NET Core Analytics API (`http`).

EcoSense has a strong, well-scoped concept for a BTech project: **crowdsourced mobile environmental sensing** combining real phone hardware sensors, geospatial mapping, gamification (points & leaderboards), offline caching, data export, and predictive analytics. The codebase has a clean foundational structure (`models/`, `providers/`, `services/`, `screens/`), uses `String.fromEnvironment` for Supabase keys instead of committing secrets, and already thinks about offline resilience and Row Level Security.

However, a deep code audit reveals several **critical runtime crashes, broken core flows, sensor physics/accuracy bugs, backend/schema mismatches, and UI/UX rough edges** that could hurt a live BTech demo or grading defense. Below is a prioritized breakdown with exact file references and concrete fixes.

---

## 1. Critical Bugs & Runtime Crashes (Fix Immediately)

> [!CAUTION]
> Several core screens will currently crash, fail silently, or submit invalid data during a live demonstration.

### 1.1 `context.watch` Called Inside Button Handlers (Runtime Crash)
Calling `context.watch<T>()` outside of `build()` throws a `ProviderException` at runtime. This currently breaks three screens on submit:
- [reset_pass.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/auth/reset_pass.dart#L33) inside `_submit()`
- [edit_profile.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/profileStuff/edit_profile.dart#L49) inside `_saveProfile()`
- [change_password.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/settingsStuff/change_password.dart#L46) inside `_changePassword()`

**Fix:** Replace `context.watch<AuthProvider>()` with `context.read<AuthProvider>()` in all callbacks and async methods.

### 1.2 Second Sensor Capture Session Breaks Audio Stream
In [sensor_manager.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/sensor_manager.dart#L25-L26) and [sensor_manager.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/sensor_manager.dart#L368), `_audioStreamController` is a `final` broadcast controller that is **permanently closed** inside `stopCapturing()`, and `_audioStreamSubscription` is set to `null`.
- **Impact:** Starting a **second** scan throws `Bad state: Cannot add event after closing` or silently stops measuring noise.
- **Fix:** Make `_audioStreamController` nullable (`StreamController<Uint8List>?`), recreate and subscribe to it fresh inside `startCapturing()`, and close/nullify it cleanly in `stopCapturing()`.

### 1.3 Data Export Fails When No Dates Are Picked & Drops Start Date
In [data_export_screen.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/data_export_screen.dart#L77-L125):
1. If both Start Date and End Date are left blank (even though the UI says *"Optional"*), `query` stays `null` and always throws `"No environmental recordings found"`.
2. If **both** dates are selected, line 93 **overwrites** `query` with a fresh `.select().lte(...)` instead of chaining `.lte(...)` onto the existing filter—discarding `_startDate`.
3. If the query returns an empty list `[]`, `data.first` on line 125 throws `Bad state: No element`.

**Fix:** Initialize `var query = _supabase.from('data_points').select();`, conditionally chain `.gte()` and `.lte()` on the same `PostgrestFilterBuilder`, validate `endDate >= startDate`, and check `if (data.isEmpty)` before formatting CSV/JSON.

### 1.4 Login & Registration Forms Bypass All Validation
In [login.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/auth/login.dart#L113-L172) and [register.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/auth/register.dart#L167-L293), the screens use `TextField` (with `onSubmitted: eSubmit`) inside a `Form` instead of `TextFormField` (with `validator: eSubmit`).
- **Impact:** `_formKey.currentState!.validate()` always returns `true`, letting empty emails, invalid formats, and mismatched passwords hit Supabase directly.
- **Fix:** Switch all inputs to `TextFormField` with `validator:` and set appropriate `keyboardType` (`TextInputType.emailAddress`) and `textInputAction` (`TextInputAction.next` / `.done`).

### 1.5 Password Security Bugs in Change Password
In [change_password.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/settingsStuff/change_password.dart#L135-L216) and [auth_provider.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/providers/auth_provider.dart#L212-L221):
- None of the three password inputs have `obscureText: true` (passwords are typed in **plaintext**).
- "Confirm New Password" never checks `value != _newPasswordController.text`.
- `AuthProvider.changePassword()` completely ignores `oldPassword` without re-authenticating the user.

### 1.6 Map Search Bar Is Hidden Behind the Map + Broken Marker Colors
In [map.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/map.dart):
- **Hidden search bar** ([map.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/map.dart#L588-L650)): The `Positioned` Search Bar is listed *before* `FlutterMap` in the `Stack`. In Flutter, later children paint on top, so `FlutterMap` completely covers the search bar! Move the Search Bar *after* `FlutterMap`.
- **Broken marker color logic** ([map.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/map.dart#L171-L183) & [map.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/map.dart#L318)):
  - The filter dropdown emits `'air_quality'`, while `_getMarkerColor` and `_getMarkerValue` check `'pressure'`.
  - `_getLightColor(dp.lightIntensity!)` is missing a `return` keyword, so it always falls through to `Colors.grey`.
  - When `_selectedParameter == 'all'` (the default), every single marker renders grey.
- **Multiple FAB Hero tag collision** ([map.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/map.dart#L660-L695)): Three `FloatingActionButton`s exist on the same `Scaffold` without unique `heroTag` properties, causing Hero animation exceptions during navigation.

---

## 2. System, Architecture & Hardware/Sensor Improvements

```mermaid
flowchart LR
    subgraph Current["Current Architecture (Gaps)"]
        S1["Sensors (50-100Hz Accel/Gyro + AAC Bytes)"] -->|"No Throttling / Bad dB Math"| SP1["SensorProvider"]
        SP1 -->|"Non-atomic +10 pts"| SB1["Supabase (Schema Mismatch)"]
        SP1 -->|"Syncs only on next submit"| PQ1["SharedPreferences Queue"]
        UI1["Insights Screen"] -->|"https://localhost:7238 (Fails on Phone)"| API1["C# API"]
        API1 -.->|"Silent Fake Buea Fallback"| UI1
    end

    subgraph Target["Recommended Architecture"]
        S2["Sensors (PCM16 RMS dB SPL + GPS Fix + 500ms Throttle)"] -->|"Averaged Window Snapshot"| SP2["SensorProvider"]
        SP2 -->|"Single RPC / DB Trigger"| SB2["Supabase (Unified Schema + Strict RLS)"]
        SP2 <-->|"Auto-sync on Connectivity Change + App Start"| PQ2["Local Queue (SQLite / Hive)"]
        UI2["Insights Screen"] -->|"Deployed API URL or Supabase SQL RPC"| API2["Analytics Backend"]
        API2 -->|"Honest Offline/Error Banner"| UI2
    end
```

### 2.1 Sensor Data Accuracy, Physics & Battery Drain
In [sensor_manager.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/sensor_manager.dart):
1. **Microphone dB Calculation Is Physically Incorrect:**
   - Currently, `_audioRecorder.startRecorder` streams `Codec.aacADTS` (compressed audio bitstream) into `_calculateAmplitude(Uint8List)` ([sensor_manager.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/sensor_manager.dart#L58-L66)), which averages unsigned bytes (`0..255`) and computes `20 * log10(amp)` clamped to `[-60, 0]`.
   - Meanwhile, [sensor_reading.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/sensor_reading.dart#L403-L408) and [map.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/map.dart#L194-L199) expect **positive dB SPL** (`< 40`, `< 60`, `< 80`), so negative numbers always show as "Quiet / Green".
   - **Fix:** Use `Codec.pcm16` (raw signed 16-bit PCM) to compute true RMS amplitude—or use `flutter_sound`'s built-in `onProgress` decibel stream (or the `noise_meter` package)—and calibrate with a documented offset (e.g., `dBFS + 90` to approximate dB SPL) and moving average smoothing. Mentioning microphone calibration limitations in your BTech thesis report is also great academic rigor!
2. **Stationary GPS Lock Bug:**
   - `Geolocator.getCurrentPosition()` is commented out ([sensor_manager.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/sensor_manager.dart#L241-L253)), leaving only `getPositionStream(distanceFilter: 10)`. If a user scans while standing still, GPS may never emit a point, leaving coordinates at `(0.0, 0.0)` and blocking submission.
   - **Fix:** Immediately fetch `getLastKnownPosition()` (for instant feedback) + `getCurrentPosition()` on capture start, then refine with `getPositionStream()`. Also display GPS accuracy (e.g., `±8 m`) and disable submission until a valid lock is acquired.
3. **Unnecessary 100Hz Rebuilds & Battery Drain:**
   - `accelerometerEventStream()` and `gyroscopeEventStream()` fire 50–100+ times per second and call `notifyListeners()` on every tick ([sensor_manager.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/sensor_manager.dart#L148-L174)), yet accelerometer/gyroscope data is neither shown in the UI nor stored in Supabase.
   - **Fix:** Remove unused sensor listeners (or throttle UI updates to 2–4 Hz with a `Timer` / sampling window). Also stop capture automatically in `LiveSensorReadingsPage` via `PopScope` / `dispose` so navigating back never leaves the mic and GPS running.
4. **Device Capability Handling:**
   - Many mid-range Android phones lack a hardware **barometer**. Currently, `barometerEventStream()` silently fails and displays `N/A hPa`. Show a clear "Barometer not available on this device" badge so examiners know it's hardware-dependent, not broken.

### 2.2 Database Schema, Security & Gamification Integrity
Comparing [supabase_schema.md](file:///c:/Users/Admin/Desktop/Ecosense/supabase_schema.md), [sensor_provider.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/providers/sensor_provider.dart), [data_point.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/models/data_point.dart), and [analytics_api_service.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/analytics_api_service.dart):
1. **Column Name Mismatches:**
   - `supabase_schema.md` defines `air_quality INTEGER`, whereas `sensor_provider.dart` inserts `pressure` (`double?`). Align the schema (`pressure DOUBLE PRECISION`) and all UI labels (replace remaining "Air Quality" labels in `onboarding.dart` and `map.dart` with "Air Pressure", or integrate a real AQI API like Open-Meteo/WAQI if Air Quality is a thesis objective).
   - `SensorData.fromJson` in [analytics_api_service.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/analytics_api_service.dart#L60) reads `user_id` / `userId` instead of `author_id`, causing every row in the Insights table to print `"Unknown Node"`.
   - `submittedByName` is never populated during submission (`sensor_provider.dart` omits it), so map pins always show `"Contributor: Unknown"`. Better yet, join `users(display_name)` in Supabase (`select('*, users(display_name)')`) so name updates stay consistent everywhere.
2. **Insecure & Non-Atomic Points System:**
   - Currently, the client reads `points`, adds `10`, and updates `public.users` directly ([sensor_provider.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/providers/sensor_provider.dart#L146-L158)). Because RLS allows `UPDATE` on the user's own row, any user could tamper with their score—and concurrent submissions cause race conditions.
   - **Fix:** Move point awarding into a **PostgreSQL trigger** on `INSERT INTO public.data_points` (using `SECURITY DEFINER`), and restrict the `users` UPDATE RLS policy so clients can only update `display_name` / `avatar_url`, never `points`. Also add an `INSERT` policy or rely solely on the `handle_new_user` trigger so `registerWithEmailAndPassword` doesn't hit RLS violations.
3. **Unbounded Queries:**
   - [sensor_insights_screen.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/sensor_insights_screen.dart#L42-L44) runs `_supabase.from('data_points').select()` with **no `.limit()` and no `.order()`**, pulling the entire database on every tab open.
   - [profile.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/profileStuff/profile.dart#L134) shows `contributionHistory.length` as total contributions, which caps at `50` due to `limit: 50`. Fetch an exact `count` via Supabase `.count(CountOption.exact)`.

### 2.3 Analytics Backend & Honest Fallback Handling
- In [analytics_api_service.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/analytics_api_service.dart#L7), `baseUrl` is hardcoded to `"https://localhost:7238/api"`. On any physical phone or emulator, `localhost` points to the phone itself, so **the backend call always fails**.
- Worse, [sensor_insights_screen.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/sensor_insights_screen.dart#L63-L113) silently replaces the failed API call with **hardcoded mock data** (*"Molyko, Buea"*, *"Great Soppo, Buea"*) while the warning banner ([lines 204–233](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/sensor_insights_screen.dart#L204-L233)) is **commented out**!
- **Fixes:**
  1. Inject the backend URL via `String.fromEnvironment('ANALYTICS_API_URL')` and deploy the C# API (e.g., Render, Railway, Azure App Service) OR compute basic summary/trend analytics via **Supabase PostgreSQL RPC functions** (eliminating an extra server to host/maintain for your defense!).
  2. If you keep the C# API for ML/predictions, compute **real client-side fallback averages/min/max** from the fetched Supabase rows when the API is unreachable, and **always display a visible status banner** rather than faking data silently.

### 2.4 Offline Queue & Sync Reliability
- Currently, [sensor_provider.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/providers/sensor_provider.dart#L102-L108) only calls `_attemptSubmitCachedData()` when the user submits a **new** reading while online. If a user scans offline and later regains internet, their data sits unsynced indefinitely.
- **Fix:**
  - Listen to `Connectivity().onConnectivityChanged` in `SensorProvider` and trigger sync automatically on reconnect and on app startup.
  - Add a boolean `_isSyncing` lock to prevent duplicate uploads.
  - Expose `pendingQueueCount` to the UI so users see a badge like *"2 readings waiting to sync"* with a manual "Sync Now" button.

### 2.5 Platform Config, Dead Code & Testing
- **Missing iOS Permission Strings:** [Info.plist](file:///c:/Users/Admin/Desktop/Ecosense/ios/Runner/Info.plist) lacks `NSLocationWhenInUseUsageDescription`, `NSMicrophoneUsageDescription`, and `NSMotionUsageDescription`.
- **Android Google OAuth Redirect:** [AndroidManifest.xml](file:///c:/Users/Admin/Desktop/Ecosense/android/app/src/main/AndroidManifest.xml) has no custom URL scheme `<intent-filter>` for Supabase OAuth callbacks (`signInWithOAuth`), and `google_sign_in` in [pubspec.yaml](file:///c:/Users/Admin/Desktop/Ecosense/pubspec.yaml#L42) is unused.
- **Dead / Unwired Files:** [app_theme.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/app_theme.dart), [location_service.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/location_service.dart), [onboarding.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/onboarding.dart), and [admin.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/admin.dart) (100% hardcoded dummy users) are not integrated.
- **Failing Default Test:** [widget_test.dart](file:///c:/Users/Admin/Desktop/Ecosense/test/widget_test.dart) is still Flutter's default counter test. Adding unit tests for `DataPoint.fromJson`, offline queue serialization, and widget tests for login/dashboard will significantly strengthen your BTech software engineering score.
- **Hardcoded Personal Email:** [sensor_manager.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/services/sensor_manager.dart#L383) contains a personal Gmail address in the OSM Nominatim `User-Agent`.
- **Unused/Unpinned Dependencies & Docs:** Pin versions for `intl`, `supabase_flutter`, `share_plus`, and `csv` in `pubspec.yaml`, validate `SUPABASE_URL`/`SUPABASE_ANON_KEY` on startup in [main.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/main.dart#L8-L15), and replace the boilerplate [README.md](file:///c:/Users/Admin/Desktop/Ecosense/README.md) with architecture, setup (`--dart-define`), and screenshots.

---

## 3. UI/UX Analysis & Specific Improvements

### 3.1 Design System & Theming Consistency
- **Wire Up `AppTheme`:** You already built [app_theme.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/app_theme.dart) with light/dark themes, yet [main.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/main.dart#L39-L41) ignores it and hardcodes `ThemeData.light()`, while every screen manually repeats hex colors (`0xFFF9FBF9`, `0xFFEAF1E9`, `0xFF298321`, `0xFF101910`).
- **Action:** Centralize your green palette in `AppTheme` (`ColorScheme.fromSeed`), wire `theme: AppTheme.lightTheme` and `darkTheme: AppTheme.darkTheme`, add a **Dark Mode toggle** in [settings.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/settingsStuff/settings.dart), and replace hardcoded `Colors.*` / `Color(0xFF...)` with `Theme.of(context).colorScheme`.

### 3.2 Navigation Architecture Fixes
1. **Bottom Navigation Bar ([nav_wrapper.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/nav_wrapper.dart)):**
   - With 5 items, Flutter defaults `BottomNavigationBar` to `type: BottomNavigationBarType.shifting`, which hides unselected labels and overrides background colors. Set `type: BottomNavigationBarType.fixed` (or upgrade to Material 3 `NavigationBar`).
   - Wrap `_pages` in an `IndexedStack(index: _selectedIndex, children: _pages)` so switching tabs preserves scroll state and avoids re-fetching Supabase data every time.
   - **Remove back arrows from root tabs:** [leaderboard.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/leaderboard.dart#L80), [settings.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/settingsStuff/settings.dart#L38), and [profile.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/profileStuff/profile.dart#L66) all have a back button that calls `Navigator.pop()`—which pops `NavWrapper` itself into a blank screen!
2. **Map Navigation Loop ([dash.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/dash.dart#L167) & [map.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/map.dart#L571)):**
   - "View Map" uses `Navigator.pushReplacement` (destroying `NavWrapper`), and Map's back button pushes a brand-new `NavWrapper`.
   - **Fix:** Use standard `Navigator.push` to open Map and `Navigator.pop` to return—or even better, **make Map a first-class bottom tab** (e.g., *Home · Map · Insights · Leaderboard · Profile*, moving Settings to a gear icon in Profile/Home AppBar). A 5-tab bar with Map directly accessible feels dramatically more cohesive for a geospatial app!
3. **Auth Navigation:**
   - On Logout ([profile.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/profileStuff/profile.dart#L340)), don't push a new `AuthWrapper`—the root `AuthWrapper`'s `authStateChanges` stream already redirects automatically.
   - On Sign Up's *"Already have an account? Sign In"* ([register.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/auth/register.dart#L330)), use `Navigator.pop(context)` instead of pushing another `SignInPage`.

### 3.3 Screen-by-Screen UI/UX Fixes

| Screen | Current UX Issue | Recommended Improvement |
| :--- | :--- | :--- |
| **Dashboard** ([dash.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/dash.dart)) | • 3 metric cards in a `Row` have `24px` padding & `24pt` font → text wraps/overflows on normal phones.<br>• Horizontal contribution cards (`~221px` tall) are clipped inside `SizedBox(height: 120)` + horizontal row overflows `width: 200`.<br>• All cards hardcode `images/sound.png`.<br>• `FutureBuilder` inside `StatelessWidget.build()` refetches on every rebuild; no pull-to-refresh. | • Convert to `StatefulWidget` with `RefreshIndicator` and cached futures.<br>• Use compact metric cards (`12px` padding, `FittedBox` or `18pt` value, sensor icon + status color pill) and show 3 cards in empty state too.<br>• Fix card height (`~235px`), show readable location/time + clean metric chips instead of cramped inline text, and pick icon/visual based on dominant reading or map preview. |
| **Live Sensor Capture** ([sensor_reading.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/sensor_reading.dart)) | • Grades (`Good`, `Moderate`, `Bright`) are **hardcoded** even when values are `N/A` or dangerous.<br>• Huge `200px` static images push cards off-screen.<br>• Only a combined `Stop & Submit` button—no pause, no discard, no sampling duration indicator, no permission denial message.<br>• Shows `0.0000, 0.0000` before GPS fix. | • Compute dynamic status labels & color badges from real thresholds.<br>• Replace tall decorative banners with compact live telemetry cards (value + animated progress bar/gauge + mini sparkline).<br>• Add a live **session timer**, GPS lock status pill (*"Acquiring GPS…"* → *"GPS Locked ±6m"*), and separate **Stop** vs **Submit / Discard** actions.<br>• Surface clear permission error dialogs with an *"Open App Settings"* button (`openAppSettings()`). |
| **Global Map** ([map.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/map.dart)) | • Search bar hidden behind map.<br>• Filters are UI-only placeholders; radius slider isn't applied.<br>• Starts at `(0, 0)` zoom `2.0` (middle of the ocean).<br>• Raw timestamp string in pin popup; `Share` button is a no-op. | • Move search bar above `FlutterMap` in `Stack`; add a **"My Location"** FAB to center on the user's current GPS position.<br>• Wire real filtering (by parameter, date range, and radius from map center/user location) + add a compact **color legend** chip bar.<br>• Format popup timestamps with `DateFormat`, show a reverse-geocoded place name, and wire `SharePlus` to the Share button. |
| **Sensor Insights** ([sensor_insights_screen.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/sensor_insights_screen.dart)) | • Text-only progress bars and a wide horizontal `DataTable`; no actual charts.<br>• "Increasing" is always colored red (even for Light/Pressure).<br>• Duplicate CSV export functionality (also exists in `DataExportScreen`). | • Add lightweight interactive time-series charts (`fl_chart`) showing Noise/Light/Pressure trends over the last 7/30 days.<br>• Use context-aware trend colors (e.g., neutral blue/indigo for Light & Pressure, warning orange/red only for excessive Noise).<br>• Add pull-to-refresh and an honest connectivity status pill (*"Live API"* vs *"Local Summary"*). |
| **Leaderboard** ([leaderboard.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/leaderboard.dart)) | • Unused `TabController(length: 3)` with a blank `20px` divider instead of tabs.<br>• Doesn't highlight the currently logged-in user's own rank.<br>• Avatar `NetworkImage` is commented out. | • Add a **Top 3 Podium** header + a sticky **"Your Rank"** card at the bottom/top.<br>• Add real `TabBar` tabs (e.g., *All-Time* vs *This Week*, or *Global* vs *Nearby*) or remove the unused `TabController`.<br>• Show user initials inside `CircleAvatar` when `photoUrl` is null. |
| **Profile & Edit Profile** ([profile.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/profileStuff/profile.dart), [edit_profile.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/profileStuff/edit_profile.dart)) | • Hardcoded `'Joined 2025'`.<br>• Nested `SizedBox(height: 200)` `ListView` feels cramped.<br>• Avatar edit icon does nothing; updating display name doesn't refresh `AuthProvider` state. | • Read real `created_at` from Supabase.<br>• Remove the `height: 200` wrapper and use `NeverScrollableScrollPhysics()` inside the main `ListView` (or `CustomScrollView` + `SliverList`).<br>• Wire avatar upload to Supabase Storage (or remove the dead edit badge) and call `refreshUserProfile()` after saving. |
| **Auth & Onboarding** ([login.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/auth/login.dart), [onboarding.dart](file:///c:/Users/Admin/Desktop/Ecosense/lib/screens/onboarding.dart)) | • Dead "Continue with Apple" button on Android.<br>• `OnboardingScreen` uses `picsum.photos` and is unreachable. | • Hide Apple Sign-In on Android (or remove until implemented).<br>• Wire `OnboardingScreen` on first launch via `SharedPreferences` (`has_seen_onboarding`), replacing `picsum.photos` with local illustrations/icons that work offline. |

---

## 4. High-Impact Enhancements to Stand Out in a BTech Defense

If you have time after fixing the bugs above, these 4 additions turn a good student app into an impressive final-year engineering project:

1. **Data Quality & Validation Pipeline (Great Thesis Talking Point):**
   - Instead of submitting a single noisy instantaneous sensor sample, capture a **5-second rolling window** and submit the **mean (plus min/max or sample count)** while rejecting obvious anomalies (e.g., phone in pocket with `0 lux` or GPS accuracy `> 50m`). Documenting this in your report shows genuine signal-processing rigor.
2. **Real Geospatial Queries (PostGIS / Spatial Filtering):**
   - Enable Supabase's built-in **PostGIS** extension to power true radius queries (`ST_DWithin`) and real heatmap/grid aggregation for the Map and Location Insights—directly replacing hardcoded Buea fallback locations with live spatial clustering.
3. **Interactive Environmental Visuals (`fl_chart` + Map Heatmap Layer):**
   - Adding time-of-day charts (e.g., average noise by hour) and a color-coded map legend makes the data immediately understandable to non-technical evaluators.
4. **Automated Test Suite + Architecture Documentation:**
   - Replace the broken default `widget_test.dart` with unit tests (sensor aggregation, model parsing, offline queue) and update `README.md` with an architecture diagram, Supabase SQL setup, and build instructions.

---

## 5. Suggested Implementation Order

1. **Phase 1 — Stability & Correctness (Must-Do):** Fix `context.watch` crashes, `Form`/`TextFormField` validation, `change_password.dart` security, `DataExportScreen` query bug, `SensorManager` audio stream reopen & PCM16 dB calculation, and `map.dart` search bar/marker colors/FAB Hero tags.
2. **Phase 2 — Navigation & UI Polish:** Wire `AppTheme`, fix `NavWrapper` (`IndexedStack` + `fixed` bar + remove tab back arrows), fix `dash.dart` layout overflows, make sensor grades dynamic, and clean up dead buttons (`Apple`, avatar edit, map share, `admin.dart`).
3. **Phase 3 — Backend & Offline Reliability:** Align Supabase schema (`pressure` vs `air_quality`), move points awarding to a PostgreSQL trigger, add automatic connectivity-restored offline sync with a pending queue indicator, and replace silent `localhost` fallback fakes with real Supabase RPCs or a deployed analytics endpoint.
4. **Phase 4 — Polish & Defense Readiness:** Add `fl_chart` visualizations, 5-second averaged sampling with GPS accuracy check, iOS `Info.plist` permissions, unit/widget tests, and a proper `README.md`.
