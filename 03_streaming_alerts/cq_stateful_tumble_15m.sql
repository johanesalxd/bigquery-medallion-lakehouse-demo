-- ==============================================================================
-- cq_stateful_tumble_15m.sql
-- BigQuery Continuous Query: Stateful 15-Minute Tumbling Window Aggregation (Preview).
--
-- ARCHITECTURE & OPERATIONAL PRINCIPLES:
-- 1. Stateful Tumbling Window Aggregation (Preview Feature):
--    - Employs the native `TUMBLE()` Table-Valued Function (TVF) to aggregate streaming CDC
--      events over fixed, non-overlapping 15-minute time windows.
--    - Reference: https://cloud.google.com/bigquery/docs/window-aggregations
--
-- 2. Timestamp Column & Window Limits:
--    - Continuous query window aggregations strictly require `_CHANGE_TIMESTAMP` (the metadata
--      commit timestamp provided by BigQuery change streams) as the time descriptor column.
--      In this query, it is projected as `bq_changed_ts` in the upstream CTE.
--    - The window size must be a constant interval between 1 minute and 24 hours (15 MINUTE here).
--
-- 3. Watermarking & Emit-on-Close Semantics:
--    - BigQuery Continuous Queries evaluate windows based on event arrival; the aggregate result
--      for window `[window_start, window_end)` is emitted only after a record with
--      `_CHANGE_TIMESTAMP >= window_end` arrives in the source stream.
--    - If a continuous query is started mid-window, the first emitted window may be partial.
--    - Downstream consumers can enforce idempotency by using `(window_start, module_name, country_code)`
--      as the composite deduplication key.
--
-- 4. Change Data Capture (CDC) Discipline:
--    - Filters on `COALESCE(datastream_metadata.change_type, 'INSERT') = 'INSERT'` so update
--      records or before-images do not double-count operational metrics.
--    - Note: `public_mob_user_actions` table name is retained from the sandbox seed dataset to
--      simulate BEACON's append-only Bronze (`APPENDS`) stream.
--
-- 5. Target DDL Prerequisite:
--    - Continuous queries cannot include DDL statements (`CREATE TABLE`).
--    - Run `03_streaming_alerts/ddl_streaming_sinks.sql` ONCE to create the destination table
--      `silver_conformed.cq_mobile_activity_15m` before launching this job.
--
-- Execution:
--   bq query --project_id=example-project-id --continuous=true --use_legacy_sql=false < cq_stateful_tumble_15m.sql
-- ==============================================================================

INSERT INTO `example-project-id.silver_conformed.cq_mobile_activity_15m` (
  window_start,
  window_end,
  module_name,
  country_code,
  total_events,
  search_events,
  approx_unique_devices
)
WITH mobile_events AS (
  SELECT
    _CHANGE_TIMESTAMP AS bq_changed_ts,
    module_name,
    country_code,
    device_id,
    action_type
  FROM
    APPENDS(TABLE `example-project-id.bronze_cdc.public_mob_user_actions`, CURRENT_TIMESTAMP() - INTERVAL 10 MINUTE)
  WHERE
    COALESCE(datastream_metadata.change_type, 'INSERT') = 'INSERT'
    AND device_id IS NOT NULL
)
SELECT
  window_start,
  window_end,
  module_name,
  country_code,
  COUNT(*) AS total_events,
  COUNTIF(action_type = 'SEARCH') AS search_events,
  APPROX_COUNT_DISTINCT(device_id) AS approx_unique_devices
FROM
  TUMBLE(TABLE mobile_events, "bq_changed_ts", INTERVAL 15 MINUTE)
GROUP BY
  window_start,
  window_end,
  module_name,
  country_code;
