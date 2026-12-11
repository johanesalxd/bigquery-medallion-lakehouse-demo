-- ==============================================================================
-- cq_stateful_stream_join.sql
-- BigQuery Continuous Query: Stateful Stream-to-Stream Time-Bounded INNER JOIN (Preview).
--
-- ARCHITECTURE & OPERATIONAL PRINCIPLES:
-- 1. Stream-to-Stream Time-Bounded Join (Preview Feature):
--    - Evaluates real-time joins between two independent append-only CDC streams (`bkg_master`
--      and `bkg_cntr`) within a bounded temporal window.
--    - Reference: https://cloud.google.com/bigquery/docs/continuous-query-joins
--
-- 2. BigQuery Join Constraints:
--    - Both sides of the join MUST be `APPENDS(TABLE ..., start_time)` change streams.
--    - Only `INNER JOIN` is supported (no `LEFT JOIN`, `FULL OUTER JOIN`, or stream-to-static
--      dimension table joins).
--    - The join condition MUST bound `_CHANGE_TIMESTAMP` on both sides to a constant interval.
--      Note: `_CHANGE_TIMESTAMP` reflects the BigQuery ingestion/commit time, not OLTP business time.
--
-- 3. CDC Change Handling & Backfill Note:
--    - Filters on `change_type = 'INSERT'` on both streams to prevent `N x M` duplicate matches
--      from operational updates.
--    - Datastream initial load/backfill commits rows simultaneously, which can cause cross-product
--      bursts if run against historical backfills; start this continuous query strictly after
--      initial backfill has completed.
--    - Note: `public_tide_*` table names are retained from the sandbox seed dataset to simulate
--      BEACON's append-only Bronze (`APPENDS`) stream.
--
-- 4. Target DDL Prerequisite:
--    - Continuous queries cannot include DDL statements (`CREATE TABLE`).
--    - Run `03_streaming_alerts/ddl_streaming_sinks.sql` ONCE to create the destination table
--      `silver_conformed.cq_booking_container_matches` before launching this job.
--
-- Execution:
--   bq query --project_id=example-project-id --continuous=true --use_legacy_sql=false < cq_stateful_stream_join.sql
-- ==============================================================================

INSERT INTO `example-project-id.silver_conformed.cq_booking_container_matches` (
  event_id,
  booking_no,
  container_no,
  booking_status_code,
  container_tpsz_code,
  booking_committed_at,
  container_committed_at
)
SELECT
  CONCAT(bkg.bkg_no, '|', cntr.cntr_no, '|', CAST(cntr._CHANGE_TIMESTAMP AS STRING)) AS event_id,
  bkg.bkg_no AS booking_no,
  cntr.cntr_no AS container_no,
  bkg.bkg_sts_cd AS booking_status_code,
  cntr.cntr_tpsz_cd AS container_tpsz_code,
  bkg._CHANGE_TIMESTAMP AS booking_committed_at,
  cntr._CHANGE_TIMESTAMP AS container_committed_at
FROM
  APPENDS(TABLE `example-project-id.bronze_cdc.public_tide_bkg_master`, CURRENT_TIMESTAMP() - INTERVAL 10 MINUTE) AS bkg
INNER JOIN
  APPENDS(TABLE `example-project-id.bronze_cdc.public_tide_bkg_cntr`, CURRENT_TIMESTAMP() - INTERVAL 10 MINUTE) AS cntr
  ON bkg.bkg_no = cntr.bkg_no
  AND cntr._CHANGE_TIMESTAMP BETWEEN (bkg._CHANGE_TIMESTAMP - INTERVAL 10 MINUTE)
                                 AND (bkg._CHANGE_TIMESTAMP + INTERVAL 30 MINUTE)
WHERE
  COALESCE(bkg.datastream_metadata.change_type, 'INSERT') = 'INSERT'
  AND COALESCE(cntr.datastream_metadata.change_type, 'INSERT') = 'INSERT';
