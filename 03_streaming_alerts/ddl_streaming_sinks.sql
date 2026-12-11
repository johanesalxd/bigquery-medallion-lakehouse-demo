-- ==============================================================================
-- ddl_streaming_sinks.sql
-- DDL for BigQuery Continuous Query Streaming Sink Tables (Path C).
--
-- ARCHITECTURE NOTE:
-- BigQuery Continuous Queries (`--continuous=true`) cannot contain DDL statements
-- (`CREATE TABLE`) in the same file. Continuous query execution files must begin
-- directly with `INSERT INTO` or `EXPORT DATA`.
--
-- Execute this DDL script ONCE before starting continuous query streaming jobs:
--   bq query --project_id=<YOUR_PROJECT_ID> --use_legacy_sql=false < ddl_streaming_sinks.sql
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 0. Shared Persistent BigQuery SQL UDFs (Single Source of Truth in Dataform)
-- ------------------------------------------------------------------------------
-- The persistent UDFs referenced by Continuous Queries (`fn_is_critical_demurrage`
-- and `fn_norm_upper_code` in `silver_conformed`) are defined once under:
--   `02_dataform_medallion/definitions/00_udfs/`
-- Deploy Dataform (`--tags udfs`) BEFORE starting Continuous Queries so both
-- batch Dataform and streaming CQs share one single source of truth.
--
-- OPERATIONAL WARNING (CQ UDF Lifecycle):
-- Scheduled Dataform runs use `CREATE FUNCTION IF NOT EXISTS` so they never
-- disrupt active Continuous Queries. When intentionally updating a UDF's logic,
-- run `CREATE OR REPLACE FUNCTION` in CI/CD together with a coordinated CQ
-- restart resuming from `end_time + 1 microsecond`.
-- ------------------------------------------------------------------------------

-- ------------------------------------------------------------------------------
-- 1. Stateless Table-to-Table Streaming Sink (cq_beacon_hot_sink.sql)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `example-project-id.silver_conformed.hot_beacon_mobile_events_stream` (
  event_id INT64,
  event_date DATE,
  event_timestamp TIMESTAMP,
  user_id STRING,
  device_id STRING,
  country_code STRING,
  module_name STRING,
  action_type STRING,
  entity STRING,
  skd_iqry_sub_type STRING,
  screen_name STRING,
  booking_no STRING,
  search_keyword STRING,
  cdc_change_type STRING,
  cdc_sequence_id STRING,
  ingested_at TIMESTAMP
)
PARTITION BY event_date
CLUSTER BY module_name, action_type, country_code
OPTIONS (
  description = "Hot operational streaming sink populated by BigQuery Continuous Queries from raw mobile CDC events."
);

-- ------------------------------------------------------------------------------
-- 2. Stateful 15-Minute Tumbling Window Aggregation Sink (cq_stateful_tumble_15m.sql)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `example-project-id.silver_conformed.cq_mobile_activity_15m` (
  window_start TIMESTAMP,
  window_end TIMESTAMP,
  module_name STRING,
  country_code STRING,
  total_events INT64,
  search_events INT64,
  approx_unique_devices INT64
)
PARTITION BY DATE(window_start)
CLUSTER BY module_name, country_code
OPTIONS (
  description = "Stateful 15-minute tumbling window mobile activity aggregation sink populated by BigQuery Continuous Queries (Preview)."
);

-- ------------------------------------------------------------------------------
-- 3. Stateful Stream-to-Stream Match Sink (cq_stateful_stream_join.sql)
-- ------------------------------------------------------------------------------
CREATE TABLE IF NOT EXISTS `example-project-id.silver_conformed.cq_booking_container_matches` (
  event_id STRING,
  booking_no STRING,
  container_no STRING,
  booking_status_code STRING,
  container_tpsz_code STRING,
  booking_committed_at TIMESTAMP,
  container_committed_at TIMESTAMP
)
PARTITION BY DATE(container_committed_at)
CLUSTER BY booking_no
OPTIONS (
  description = "Stateful stream-to-stream time-bounded inner join match sink between bookings and containers (Preview)."
);
