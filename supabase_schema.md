# EcoSense Supabase Schema & Analytics RPC Setup

Run the full idempotent migration script in [supabase/migrations/001_ecosense_schema_and_analytics.sql](supabase/migrations/001_ecosense_schema_and_analytics.sql) inside your Supabase **SQL Editor** (or via `supabase db push`).

## What This Migration Sets Up

1. **Standardized Tables (`public.users`, `public.data_points`)**
   - Standardizes all environmental metrics on **Air Pressure (`pressure` in hPa)**, **Noise Level (`noise_level` in dB SPL)**, and **Light Intensity (`light_intensity` in lux)**, plus `altitude`, `gps_accuracy`, `sample_count`, and `submitted_by_name`.
   - Automatically migrates legacy `air_quality` or `"submittedByName"` columns if present.
   - Adds range `CHECK` constraints (`latitude`, `longitude`, `pressure`, `noise_level`, `light_intensity`, `points`) to protect dataset integrity.

2. **Indexes**
   - `data_points_author_id_timestamp_idx` (foreign-key & user contribution history)
   - `data_points_timestamp_idx` & `data_points_created_at_idx` (global feed & exports)
   - `data_points_lat_lng_idx` (geospatial filtering)
   - `users_points_idx` (leaderboard ranking)

3. **Hardened Row Level Security (RLS)**
   - Uses `(SELECT auth.uid())` for optimal query planning and explicit `TO anon, authenticated` clauses.
   - Prevents client-side point tampering via `trg_prevent_direct_points_update`.
   - Awards `+10` points atomically server-side via `trg_award_points_on_insert` whenever a new reading is inserted.
   - Auto-fills `submitted_by_name` from `public.users.display_name` on insert.

4. **Server-Side Analytics & Geospatial RPC Functions**
   - `public.get_sensor_insights(p_days INTEGER DEFAULT 30)`: Computes summary stats (`avg`/`min`/`max`), OLS linear regression forecasts (`REGR_SLOPE` / `REGR_INTERCEPT`), daily time-series buckets for charts, and spatial grid clusters.
   - `public.get_data_points_in_radius(p_lat, p_lng, p_radius_km, p_start, p_end, p_limit)`: Accurate Haversine radius + date-window map filtering.
   - `public.get_user_stats(p_user_id UUID)`: Returns the user's live leaderboard rank, total users, and exact total contribution count (not capped at 50).
