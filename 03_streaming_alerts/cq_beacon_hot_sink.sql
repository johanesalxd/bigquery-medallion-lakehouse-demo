-- ==============================================================================
-- cq_beacon_hot_sink.sql
-- BigQuery Continuous Query Table-to-Table Streaming Sink (Path C).
--
-- ARCHITECTURE & OPERATIONAL PRINCIPLES:
-- 1. Continuous Table-to-Table Streaming:
--    - Ingests streaming mobile/operational events from append-only Bronze (`bronze_cdc.public_mob_user_actions`)
--      directly into a hot Silver operational table (`silver_conformed.hot_beacon_mobile_events_stream`).
--    - Note: `public_mob_user_actions` table name is retained from the sandbox seed dataset to
--      simulate BEACON's append-only Bronze (`APPENDS`) stream.
--    - Bypasses scheduled Dataform batch cycles for immediate single-event operational ingestion.
--
-- 2. Processing Semantics:
--    - Performs in-flight JSON parsing via `JSON_VALUE()` for semi-structured payloads.
--    - Evaluates single-event filtering rules (e.g. valid actions, post-image CDC records only).
--    - Appends records in micro-batches (seconds latency) directly into the clustered Silver table.
--
-- 3. Compute Isolation:
--    - Runs under a dedicated reservation assignment with `job_type = "CONTINUOUS"`.
--    - Zero impact on scheduled Dataform batch ETL (`job_type = "PIPELINE"`) or Looker BI (`job_type = "QUERY"`).
--
-- 4. Target DDL Prerequisite:
--    - BigQuery Continuous Queries (`--continuous=true`) cannot contain `CREATE TABLE` DDL.
--    - Run `03_streaming_alerts/ddl_streaming_sinks.sql` ONCE to create the destination table
--      before starting this continuous query.
--
-- Configuration:
--   Substitute `example-project-id` with your target `PROJECT_ID` across the sink, UDF, and Bronze references below when deploying to another project.
--
-- Execution:
--   bq query --project_id=example-project-id --continuous=true --use_legacy_sql=false < cq_beacon_hot_sink.sql
-- ==============================================================================

INSERT INTO `example-project-id.silver_conformed.hot_beacon_mobile_events_stream` (
  event_id,
  event_date,
  event_timestamp,
  user_id,
  device_id,
  country_code,
  module_name,
  action_type,
  entity,
  skd_iqry_sub_type,
  screen_name,
  booking_no,
  search_keyword,
  cdc_change_type,
  cdc_sequence_id,
  ingested_at
)
SELECT
  id AS event_id,
  evnt_dt AS event_date,
  created_at AS event_timestamp,
  user_id,
  device_id,
  `example-project-id.silver_conformed.fn_norm_upper_code`(country_code) AS country_code,
  module_name,
  action_type,
  entity,
  skd_iqry_sub_type,
  -- Extract semi-structured attributes in real time (1:1 fn_norm_upper_code parity with domain_rules.js / stg_mobile_events)
  NULLIF(TRIM(JSON_VALUE(extra, '$.screen_name')), '') AS screen_name,
  COALESCE(
    `example-project-id.silver_conformed.fn_norm_upper_code`(JSON_VALUE(extra, '$.bkgNo')),
    `example-project-id.silver_conformed.fn_norm_upper_code`(JSON_VALUE(extra, '$.booking_no'))
  ) AS booking_no,
  NULLIF(TRIM(JSON_VALUE(extra, '$.search_keyword')), '') AS search_keyword,
  -- CDC post-image tracking
  COALESCE(datastream_metadata.change_type, 'INSERT') AS cdc_change_type,
  COALESCE(CAST(datastream_metadata.change_sequence_number AS STRING), CAST(_CHANGE_TIMESTAMP AS STRING)) AS cdc_sequence_id,
  CURRENT_TIMESTAMP() AS ingested_at
FROM
  APPENDS(TABLE `example-project-id.bronze_cdc.public_mob_user_actions`, CURRENT_TIMESTAMP() - INTERVAL 10 MINUTE)
WHERE
  -- Post-image records only
  COALESCE(datastream_metadata.change_type, 'INSERT') IN ('INSERT', 'UPDATE-INSERT')
  -- Single-event filtering: filter out corrupted or empty device records
  AND device_id IS NOT NULL;
