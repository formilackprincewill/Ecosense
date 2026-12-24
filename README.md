# EcoSense — Crowdsourced Mobile Environmental Sensing

EcoSense is a cross-platform Flutter mobile application (BTech Project) that turns smartphones into participatory environmental monitoring nodes. Users capture geotagged **Air Pressure (hPa)**, **Ambient Noise (dB SPL)**, and **Light Intensity (lux)** measurements, explore readings on a clustered OpenStreetMap view, inspect statistical trend forecasts, export datasets, and earn community EcoPoints.

## Key Features

- **Multi-Sensor Telemetry Pipeline:** Captures raw PCM16 RMS ambient noise (dB SPL), ambient illuminance (lux), barometric air pressure (hPa), and high-accuracy GPS coordinates with a 5-second rolling averaging window and 4 Hz UI throttling.
- **Offline-First Resilience:** Queues readings locally when offline and syncs automatically via `connectivity_plus` upon reconnect (with duplicate-upload locking and manual sync controls).
- **Supabase Backend & SQL Analytics:** Uses hardened Row Level Security (RLS), atomic server-side point-awarding triggers (`+10` EcoPoints per reading), Haversine spatial radius filtering (`get_data_points_in_radius`), and PostgreSQL OLS linear regression trend forecasting (`get_sensor_insights`).
- **Interactive Visualization:** Clustered OpenStreetMap map with search, parameter/date/radius filters, color legend, and `fl_chart` time-series trend curves.
- **Research Data Export:** Export filtered environmental readings to RFC-4180 CSV or formatted JSON via the native share sheet.
- **Material 3 Design System:** Full Light, Dark, and System theme support with persistent preferences.

## Setup & Running Locally

### 1. Configure Supabase Database
Run the idempotent SQL migration in your Supabase SQL Editor:
- [supabase/migrations/001_ecosense_schema_and_analytics.sql](supabase/migrations/001_ecosense_schema_and_analytics.sql)

See [supabase_schema.md](supabase_schema.md) for table, RLS, trigger, and RPC details.

### 2. Install Dependencies
```bash
flutter pub get
```

### 3. Run the App
Provide your Supabase project URL and publishable/anon key via `--dart-define`:
```bash
flutter run \
  --dart-define=SUPABASE_URL=https://YOUR_PROJECT_REF.supabase.co \
  --dart-define=SUPABASE_ANON_KEY=YOUR_SUPABASE_ANON_KEY
```

### 4. Run Static Analysis & Automated Tests
```bash
flutter analyze
flutter test
```
