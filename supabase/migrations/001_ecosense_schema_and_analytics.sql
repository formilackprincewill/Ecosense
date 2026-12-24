-- ============================================================================
-- EcoSense Standardized Schema, RLS, Atomic Triggers & Analytics RPC Functions
-- Compatible with PostgreSQL 15+ / Supabase (Idempotent Migration)
-- ============================================================================

-- 1. USERS PROFILE TABLE
CREATE TABLE IF NOT EXISTS public.users (
  id UUID PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  display_name TEXT NOT NULL DEFAULT 'Anonymous',
  email TEXT NOT NULL,
  points INTEGER NOT NULL DEFAULT 0 CHECK (points >= 0),
  avatar_url TEXT,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- 2. ENVIRONMENTAL DATA POINTS TABLE (Standardized on Air Pressure in hPa)
CREATE TABLE IF NOT EXISTS public.data_points (
  id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
  author_id UUID NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
  submitted_by_name TEXT NOT NULL DEFAULT 'Anonymous',
  latitude DOUBLE PRECISION NOT NULL,
  longitude DOUBLE PRECISION NOT NULL,
  altitude DOUBLE PRECISION,
  gps_accuracy DOUBLE PRECISION,
  pressure DOUBLE PRECISION,
  noise_level DOUBLE PRECISION,
  light_intensity INTEGER,
  sample_count INTEGER NOT NULL DEFAULT 1,
  timestamp TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

-- Idempotent column upgrades for existing EcoSense databases
DO $$
BEGIN
  -- Migrate legacy air_quality column to pressure if present
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'data_points' AND column_name = 'air_quality'
  ) AND NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'data_points' AND column_name = 'pressure'
  ) THEN
    ALTER TABLE public.data_points RENAME COLUMN air_quality TO pressure;
    ALTER TABLE public.data_points ALTER COLUMN pressure TYPE DOUBLE PRECISION USING pressure::DOUBLE PRECISION;
  END IF;

  -- Migrate legacy lowercase submittedbyname column if present
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'data_points' AND column_name = 'submittedbyname'
  ) AND NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'data_points' AND column_name = 'submitted_by_name'
  ) THEN
    ALTER TABLE public.data_points RENAME COLUMN submittedbyname TO submitted_by_name;
  END IF;

  -- Migrate legacy mixed-case "submittedByName" column if present
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'data_points' AND column_name = 'submittedByName'
  ) AND NOT EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema = 'public' AND table_name = 'data_points' AND column_name = 'submitted_by_name'
  ) THEN
    ALTER TABLE public.data_points RENAME COLUMN "submittedByName" TO submitted_by_name;
  END IF;
END $$;

ALTER TABLE public.data_points ADD COLUMN IF NOT EXISTS submitted_by_name TEXT NOT NULL DEFAULT 'Anonymous';
ALTER TABLE public.data_points ADD COLUMN IF NOT EXISTS pressure DOUBLE PRECISION;
ALTER TABLE public.data_points ADD COLUMN IF NOT EXISTS altitude DOUBLE PRECISION;
ALTER TABLE public.data_points ADD COLUMN IF NOT EXISTS gps_accuracy DOUBLE PRECISION;
ALTER TABLE public.data_points ADD COLUMN IF NOT EXISTS sample_count INTEGER NOT NULL DEFAULT 1;

-- Backfill submitted_by_name on existing readings from public.users
UPDATE public.data_points dp
SET submitted_by_name = u.display_name
FROM public.users u
WHERE dp.author_id = u.id
  AND (dp.submitted_by_name IS NULL OR dp.submitted_by_name IN ('', 'Unknown', 'Anonymous'))
  AND u.display_name IS NOT NULL
  AND TRIM(u.display_name) <> '';

-- Safe CHECK constraints (NOT VALID on noise_level preserves legacy negative rows while enforcing 0-160 dB on all new writes)
DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'users_points_non_negative') THEN
    ALTER TABLE public.users ADD CONSTRAINT users_points_non_negative CHECK (points >= 0);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'data_points_latitude_range') THEN
    ALTER TABLE public.data_points ADD CONSTRAINT data_points_latitude_range CHECK (latitude BETWEEN -90 AND 90);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'data_points_longitude_range') THEN
    ALTER TABLE public.data_points ADD CONSTRAINT data_points_longitude_range CHECK (longitude BETWEEN -180 AND 180);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'data_points_pressure_range') THEN
    ALTER TABLE public.data_points ADD CONSTRAINT data_points_pressure_range CHECK (pressure IS NULL OR pressure BETWEEN 300 AND 1200);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'data_points_noise_range') THEN
    ALTER TABLE public.data_points ADD CONSTRAINT data_points_noise_range CHECK (noise_level IS NULL OR noise_level BETWEEN 0 AND 160) NOT VALID;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'data_points_light_non_negative') THEN
    ALTER TABLE public.data_points ADD CONSTRAINT data_points_light_non_negative CHECK (light_intensity IS NULL OR light_intensity >= 0);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'data_points_sample_count_positive') THEN
    ALTER TABLE public.data_points ADD CONSTRAINT data_points_sample_count_positive CHECK (sample_count >= 1);
  END IF;
END $$;

-- 3. INDEXES (Foreign keys, chronological queries, spatial bounds, leaderboard)
CREATE INDEX IF NOT EXISTS data_points_author_id_timestamp_idx
  ON public.data_points (author_id, timestamp DESC);

CREATE INDEX IF NOT EXISTS data_points_timestamp_idx
  ON public.data_points (timestamp DESC);

CREATE INDEX IF NOT EXISTS data_points_created_at_idx
  ON public.data_points (created_at DESC);

CREATE INDEX IF NOT EXISTS data_points_lat_lng_idx
  ON public.data_points (latitude, longitude);

CREATE INDEX IF NOT EXISTS users_points_idx
  ON public.users (points DESC);

-- 4. ROW LEVEL SECURITY (Optimized with (SELECT auth.uid()) and explicit TO roles)
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.data_points ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS "Profiles are viewable by everyone" ON public.users;
DROP POLICY IF EXISTS "Users can edit their own profile" ON public.users;
DROP POLICY IF EXISTS "Users can insert their own profile" ON public.users;
DROP POLICY IF EXISTS "Data points are viewable by everyone" ON public.data_points;
DROP POLICY IF EXISTS "Logged-in users can insert data points." ON public.data_points;
DROP POLICY IF EXISTS "Users can delete their own data points" ON public.data_points;

CREATE POLICY "Profiles are viewable by everyone"
  ON public.users
  FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "Users can insert their own profile"
  ON public.users
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT auth.uid()) = id AND points = 0);

CREATE POLICY "Users can edit their own profile"
  ON public.users
  FOR UPDATE
  TO authenticated
  USING ((SELECT auth.uid()) = id)
  WITH CHECK ((SELECT auth.uid()) = id);

CREATE POLICY "Data points are viewable by everyone"
  ON public.data_points
  FOR SELECT
  TO anon, authenticated
  USING (true);

CREATE POLICY "Logged-in users can insert data points."
  ON public.data_points
  FOR INSERT
  TO authenticated
  WITH CHECK ((SELECT auth.uid()) = author_id);

CREATE POLICY "Users can delete their own data points"
  ON public.data_points
  FOR DELETE
  TO authenticated
  USING ((SELECT auth.uid()) = author_id);

-- 5. SECURITY & AUTOMATION TRIGGERS
-- 5a. Auto-create user profile on Supabase Auth signup
CREATE OR REPLACE FUNCTION public.handle_new_user()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  INSERT INTO public.users (id, email, display_name, points)
  VALUES (
    NEW.id,
    COALESCE(NEW.email, ''),
    COALESCE(
      NULLIF(TRIM(NEW.raw_user_meta_data ->> 'display_name'), ''),
      NULLIF(TRIM(NEW.raw_user_meta_data ->> 'full_name'), ''),
      split_part(COALESCE(NEW.email, 'Anonymous'), '@', 1)
    ),
    0
  )
  ON CONFLICT (id) DO NOTHING;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS on_auth_user_created ON auth.users;
CREATE TRIGGER on_auth_user_created
  AFTER INSERT ON auth.users
  FOR EACH ROW
  EXECUTE FUNCTION public.handle_new_user();

-- 5b. Prevent clients from directly tampering with their points balance
CREATE OR REPLACE FUNCTION public.prevent_direct_points_update()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
BEGIN
  IF NEW.points IS DISTINCT FROM OLD.points
     AND pg_trigger_depth() = 1
     AND current_user IN ('authenticated', 'anon') THEN
    RAISE EXCEPTION 'Points cannot be modified directly by clients.';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_prevent_direct_points_update ON public.users;
CREATE TRIGGER trg_prevent_direct_points_update
  BEFORE UPDATE ON public.users
  FOR EACH ROW
  EXECUTE FUNCTION public.prevent_direct_points_update();

-- 5c. Automatically populate submitted_by_name from public.users on insert
CREATE OR REPLACE FUNCTION public.populate_submitted_by_name()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = ''
AS $$
DECLARE
  v_display_name TEXT;
BEGIN
  SELECT display_name INTO v_display_name
  FROM public.users
  WHERE id = NEW.author_id;

  IF v_display_name IS NOT NULL AND TRIM(v_display_name) <> '' THEN
    NEW.submitted_by_name := v_display_name;
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_populate_submitted_by_name ON public.data_points;
CREATE TRIGGER trg_populate_submitted_by_name
  BEFORE INSERT ON public.data_points
  FOR EACH ROW
  EXECUTE FUNCTION public.populate_submitted_by_name();

-- 5d. Atomically award +10 points whenever a valid data point is inserted
CREATE OR REPLACE FUNCTION public.award_points_on_data_point_insert()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = ''
AS $$
BEGIN
  UPDATE public.users
  SET points = points + 10
  WHERE id = NEW.author_id;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_award_points_on_insert ON public.data_points;
CREATE TRIGGER trg_award_points_on_insert
  AFTER INSERT ON public.data_points
  FOR EACH ROW
  EXECUTE FUNCTION public.award_points_on_data_point_insert();

-- Revoke direct RPC execution of trigger functions from public roles
REVOKE EXECUTE ON FUNCTION public.handle_new_user() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.award_points_on_data_point_insert() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.prevent_direct_points_update() FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.populate_submitted_by_name() FROM PUBLIC, anon, authenticated;

-- 6. ANALYTICS & TREND PREDICTION RPC (Replaces C# localhost backend)
CREATE OR REPLACE FUNCTION public.get_sensor_insights(p_days INTEGER DEFAULT 30)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY INVOKER
SET search_path = ''
AS $$
DECLARE
  v_cutoff TIMESTAMPTZ := CASE
    WHEN p_days IS NULL OR p_days <= 0 THEN '-infinity'::TIMESTAMPTZ
    ELSE NOW() - (p_days || ' days')::INTERVAL
  END;
  v_result JSONB;
BEGIN
  WITH scoped AS (
    SELECT
      id,
      author_id,
      latitude,
      longitude,
      pressure,
      noise_level,
      light_intensity,
      timestamp,
      ROW_NUMBER() OVER (ORDER BY timestamp ASC) AS seq
    FROM public.data_points
    WHERE timestamp >= v_cutoff
  ),
  agg AS (
    SELECT
      COUNT(*)::INTEGER AS total_records,
      COALESCE(ROUND(AVG(noise_level)::NUMERIC, 2), 0) AS avg_noise,
      COALESCE(ROUND(MIN(noise_level)::NUMERIC, 2), 0) AS min_noise,
      COALESCE(ROUND(MAX(noise_level)::NUMERIC, 2), 0) AS max_noise,
      COALESCE(ROUND(AVG(light_intensity)::NUMERIC, 2), 0) AS avg_light,
      COALESCE(ROUND(MIN(light_intensity)::NUMERIC, 2), 0) AS min_light,
      COALESCE(ROUND(MAX(light_intensity)::NUMERIC, 2), 0) AS max_light,
      COALESCE(ROUND(AVG(pressure)::NUMERIC, 2), 0) AS avg_pressure,
      COALESCE(ROUND(MIN(pressure)::NUMERIC, 2), 0) AS min_pressure,
      COALESCE(ROUND(MAX(pressure)::NUMERIC, 2), 0) AS max_pressure,
      COALESCE(REGR_SLOPE(noise_level, seq), 0) AS slope_noise,
      COALESCE(REGR_INTERCEPT(noise_level, seq), AVG(noise_level), 0) AS intercept_noise,
      COALESCE(REGR_SLOPE(light_intensity, seq), 0) AS slope_light,
      COALESCE(REGR_INTERCEPT(light_intensity, seq), AVG(light_intensity), 0) AS intercept_light,
      COALESCE(REGR_SLOPE(pressure, seq), 0) AS slope_pressure,
      COALESCE(REGR_INTERCEPT(pressure, seq), AVG(pressure), 0) AS intercept_pressure,
      COALESCE(MAX(seq), 0) AS max_seq
    FROM scoped
  ),
  series AS (
    SELECT
      date_trunc('day', timestamp) AS bucket,
      ROUND(COALESCE(AVG(noise_level), 0)::NUMERIC, 2) AS avg_noise,
      ROUND(COALESCE(AVG(light_intensity), 0)::NUMERIC, 2) AS avg_light,
      ROUND(COALESCE(AVG(pressure), 0)::NUMERIC, 2) AS avg_pressure,
      COUNT(*)::INTEGER AS record_count
    FROM scoped
    GROUP BY date_trunc('day', timestamp)
    ORDER BY bucket ASC
  ),
  locations AS (
    SELECT
      ROUND(latitude::NUMERIC, 2) AS grid_lat,
      ROUND(longitude::NUMERIC, 2) AS grid_lng,
      COUNT(*)::INTEGER AS record_count,
      ROUND(COALESCE(AVG(noise_level), 0)::NUMERIC, 2) AS avg_noise,
      ROUND(COALESCE(AVG(light_intensity), 0)::NUMERIC, 2) AS avg_light,
      ROUND(COALESCE(AVG(pressure), 0)::NUMERIC, 2) AS avg_pressure,
      COALESCE(REGR_SLOPE(noise_level, seq), 0) AS slope_noise,
      COALESCE(REGR_SLOPE(light_intensity, seq), 0) AS slope_light,
      COALESCE(REGR_SLOPE(pressure, seq), 0) AS slope_pressure
    FROM scoped
    GROUP BY ROUND(latitude::NUMERIC, 2), ROUND(longitude::NUMERIC, 2)
    ORDER BY COUNT(*) DESC
    LIMIT 10
  )
  SELECT jsonb_build_object(
    'total_records', agg.total_records,
    'noise', jsonb_build_object(
      'average', agg.avg_noise,
      'min', agg.min_noise,
      'max', agg.max_noise
    ),
    'light', jsonb_build_object(
      'average', agg.avg_light,
      'min', agg.min_light,
      'max', agg.max_light
    ),
    'pressure', jsonb_build_object(
      'average', agg.avg_pressure,
      'min', agg.min_pressure,
      'max', agg.max_pressure
    ),
    'predictions', jsonb_build_object(
      'next_noise', ROUND(GREATEST(0, LEAST(140, agg.intercept_noise + agg.slope_noise * (agg.max_seq + 1)))::NUMERIC, 2),
      'next_light', ROUND(GREATEST(0, agg.intercept_light + agg.slope_light * (agg.max_seq + 1))::NUMERIC, 2),
      'next_pressure', ROUND(GREATEST(300, LEAST(1200, agg.intercept_pressure + agg.slope_pressure * (agg.max_seq + 1)))::NUMERIC, 2),
      'noise_trend', CASE
        WHEN agg.slope_noise > 0.25 THEN 'Increasing'
        WHEN agg.slope_noise < -0.25 THEN 'Decreasing'
        ELSE 'Stable'
      END,
      'light_trend', CASE
        WHEN agg.slope_light > 5.0 THEN 'Increasing'
        WHEN agg.slope_light < -5.0 THEN 'Decreasing'
        ELSE 'Stable'
      END,
      'pressure_trend', CASE
        WHEN agg.slope_pressure > 0.15 THEN 'Increasing'
        WHEN agg.slope_pressure < -0.15 THEN 'Decreasing'
        ELSE 'Stable'
      END
    ),
    'time_series', COALESCE(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'bucket', to_char(s.bucket AT TIME ZONE 'UTC', 'YYYY-MM-DD"T"HH24:MI:SS"Z"'),
            'avg_noise', s.avg_noise,
            'avg_light', s.avg_light,
            'avg_pressure', s.avg_pressure,
            'record_count', s.record_count
          )
          ORDER BY s.bucket ASC
        )
        FROM series s
      ),
      '[]'::JSONB
    ),
    'location_insights', COALESCE(
      (
        SELECT jsonb_agg(
          jsonb_build_object(
            'coordinates', l.grid_lat::TEXT || ', ' || l.grid_lng::TEXT,
            'readable_address', 'Zone (' || l.grid_lat::TEXT || ', ' || l.grid_lng::TEXT || ')',
            'record_count', l.record_count,
            'avg_noise', l.avg_noise,
            'avg_light', l.avg_light,
            'avg_pressure', l.avg_pressure,
            'noise_trend', CASE
              WHEN l.slope_noise > 0.25 THEN 'Increasing'
              WHEN l.slope_noise < -0.25 THEN 'Decreasing'
              ELSE 'Stable'
            END,
            'light_trend', CASE
              WHEN l.slope_light > 5.0 THEN 'Increasing'
              WHEN l.slope_light < -5.0 THEN 'Decreasing'
              ELSE 'Stable'
            END,
            'pressure_trend', CASE
              WHEN l.slope_pressure > 0.15 THEN 'Increasing'
              WHEN l.slope_pressure < -0.15 THEN 'Decreasing'
              ELSE 'Stable'
            END
          )
        )
        FROM locations l
      ),
      '[]'::JSONB
    )
  )
  INTO v_result
  FROM agg;

  RETURN v_result;
END;
$$;

GRANT EXECUTE ON FUNCTION public.get_sensor_insights(INTEGER) TO anon, authenticated;

-- 7. SPATIAL HAVERSINE FILTER RPC (Powers Map Radius + Date Filtering)
CREATE OR REPLACE FUNCTION public.get_data_points_in_radius(
  p_lat DOUBLE PRECISION,
  p_lng DOUBLE PRECISION,
  p_radius_km DOUBLE PRECISION DEFAULT 50.0,
  p_start TIMESTAMPTZ DEFAULT NULL,
  p_end TIMESTAMPTZ DEFAULT NULL,
  p_limit INTEGER DEFAULT 200
)
RETURNS SETOF public.data_points
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  SELECT dp.*
  FROM public.data_points dp
  WHERE
    (p_start IS NULL OR dp.timestamp >= p_start)
    AND (p_end IS NULL OR dp.timestamp <= p_end)
    AND (
      6371.0 * acos(
        LEAST(1.0, GREATEST(-1.0,
          cos(radians(p_lat)) * cos(radians(dp.latitude)) *
          cos(radians(dp.longitude) - radians(p_lng)) +
          sin(radians(p_lat)) * sin(radians(dp.latitude))
        ))
      )
    ) <= p_radius_km
  ORDER BY dp.timestamp DESC
  LIMIT LEAST(GREATEST(COALESCE(p_limit, 200), 1), 1000);
$$;

GRANT EXECUTE ON FUNCTION public.get_data_points_in_radius(
  DOUBLE PRECISION, DOUBLE PRECISION, DOUBLE PRECISION, TIMESTAMPTZ, TIMESTAMPTZ, INTEGER
) TO anon, authenticated;

-- 8. USER RANK & EXACT CONTRIBUTION STATS RPC
CREATE OR REPLACE FUNCTION public.get_user_stats(p_user_id UUID)
RETURNS JSONB
LANGUAGE sql
STABLE
SECURITY INVOKER
SET search_path = ''
AS $$
  WITH ranked AS (
    SELECT
      id,
      points,
      RANK() OVER (ORDER BY points DESC) AS user_rank,
      COUNT(*) OVER () AS total_users
    FROM public.users
  ),
  contrib AS (
    SELECT COUNT(*)::INTEGER AS contribution_count
    FROM public.data_points
    WHERE author_id = p_user_id
  )
  SELECT jsonb_build_object(
    'rank', COALESCE((SELECT user_rank FROM ranked WHERE id = p_user_id), 0),
    'total_users', COALESCE((SELECT total_users FROM ranked LIMIT 1), 0),
    'points', COALESCE((SELECT points FROM ranked WHERE id = p_user_id), 0),
    'contribution_count', (SELECT contribution_count FROM contrib)
  );
$$;

GRANT EXECUTE ON FUNCTION public.get_user_stats(UUID) TO anon, authenticated;
