-- ==============================================================================
-- cq_demurrage_critical_alerts.sql
-- BigQuery Continuous Query for Real-Time Demurrage Exception Alerting & Reverse ETL (Path C).
--
-- ARCHITECTURE & OPERATIONAL PRINCIPLES:
-- 1. Decoupled Streaming Path (Path C):
--    - Reads directly from the append-only Bronze CDC table via APPENDS().
--    - Note: `public_tide_dmt_chg` table name is retained from the sandbox seed dataset to
--      simulate BEACON's append-only Bronze (`APPENDS`) stream.
--    - Does NOT query Gold Marts (e.g. `fct_detention_demurrage`), eliminating batch rebuild
--      dependencies and avoiding duplicate alert storms during periodic batch re-materialization.
--    - Event-Driven vs. Absence-of-Event Alerting: Continuous Queries are strictly
--      event-driven—they evaluate and fire only when new CDC events arrive (e.g.,
--      billing updates, overdue day increments, reefer excursions, or late gate-out
--      arrivals). To detect an *absence* of an event before a deadline (e.g., no
--      gate-out before free-time expiry), pair this CQ with a short-interval
--      scheduled query or Cloud Dataflow stateful timers.
--
-- 2. CDC Change Handling & Idempotency:
--    - Filters on `COALESCE(datastream_metadata.change_type, 'INSERT') IN ('INSERT', 'UPDATE-INSERT')`.
--    - Explicitly discards `UPDATE-DELETE` before-images so updates do not emit false duplicate alerts.
--    - Emits a deterministic `event_id` combining the composite business key with the CDC sequence
--      number (`change_sequence_number`) or `_CHANGE_TIMESTAMP` to enable at-least-once downstream
--      deduplication by Pub/Sub consumers.
--
-- 3. BigQuery Continuous Query Boundaries (Platform Constraints):
--    - NO window functions (e.g. `ROW_NUMBER() OVER (...)`) or self-joins.
--    - NO `NOT EXISTS` anti-joins (latest-state reconciliation belongs in Path A or Path B).
--    - NO stream-to-static dimension joins (enrichment must be done downstream by consumer microservices).
--    - At-least-once delivery semantics (consumers must be idempotent).
--    - Requires an isolated reservation assignment with `job_type = "CONTINUOUS"` to guarantee
--      zero resource contention with scheduled Dataform batch jobs (`QUERY` / `PIPELINE`).
--
-- Configuration:
--   Replace `example-project-id` with your target Google Cloud Project ID (<YOUR_PROJECT_ID>).
--   (Note: Also substitute `example-project-id` on the UDF/table references below when deploying to another PROJECT_ID.)
--
-- Execution:
--   bq query --continuous=true --use_legacy_sql=false < cq_demurrage_critical_alerts.sql
-- ==============================================================================

EXPORT DATA OPTIONS (
  uri = 'https://pubsub.googleapis.com/projects/example-project-id/topics/demurrage-alerts',
  format = 'CLOUD_PUBSUB'
) AS
SELECT
  TO_JSON_STRING(
    STRUCT(
      -- Composite business primary key (null-safe)
      CONCAT(
        COALESCE(svr_id, ''), '|', COALESCE(cntr_no, ''), '|', COALESCE(CAST(cntr_cyc_no AS STRING), ''), '|',
        COALESCE(dmdt_trf_cd, ''), '|', COALESCE(dmdt_chg_loc_div_cd, ''), '|', COALESCE(CAST(chg_seq AS STRING), '')
      ) AS charge_id,

      -- Null-safe idempotency key for downstream subscriber deduplication
      CONCAT(
        COALESCE(svr_id, ''), '|', COALESCE(cntr_no, ''), '|', COALESCE(CAST(cntr_cyc_no AS STRING), ''), '|',
        COALESCE(dmdt_trf_cd, ''), '|', COALESCE(dmdt_chg_loc_div_cd, ''), '|', COALESCE(CAST(chg_seq AS STRING), ''),
        ':',
        COALESCE(CAST(datastream_metadata.change_sequence_number AS STRING), CAST(_CHANGE_TIMESTAMP AS STRING), '')
      ) AS event_id,

      bkg_no AS booking_no,
      bl_no AS bill_of_lading_no,
      cntr_no AS container_no,
      dmdt_trf_cd AS tariff_code,
      dmdt_chg_loc_div_cd AS location_division_code,
      fm_mvmt_yd_cd AS from_yard_code,
      to_mvmt_yd_cd AS to_yard_code,
      ovr_dys AS overdue_days,
      bzc_trf_amt AS basic_tariff_amount,
      aft_expt_dc_amt AS discount_amount,
      bil_amt AS net_billed_amount,
      dmdt_chg_sts_cd AS charge_status_code,
      'CRITICAL_DEMURRAGE_EXCEEDED' AS alert_type,
      CONCAT('Demurrage overdue days (', CAST(ovr_dys AS STRING), ') exceeded critical threshold; carrier action required.') AS alert_reason,
      CURRENT_TIMESTAMP() AS alert_published_at
    )
  ) AS message
FROM
  -- Reads directly from append-only Bronze CDC stream (<YOUR_PROJECT_ID>.bronze_cdc.public_tide_dmt_chg)
  APPENDS(TABLE `example-project-id.bronze_cdc.public_tide_dmt_chg`, CURRENT_TIMESTAMP() - INTERVAL 10 MINUTE)
WHERE
  -- Post-image CDC records only (suppress before-image UPDATE-DELETE rows)
  COALESCE(datastream_metadata.change_type, 'INSERT') IN ('INSERT', 'UPDATE-INSERT')
  -- Shared persistent SQL UDF threshold (>= 7 overdue days or >= $1,000.00 billed;
  -- identical rule to Dataform batch Silver `fct_demurrage_charges`; explicit SAFE_CAST
  -- guards against Bronze type variance such as STRING/FLOAT64/BIGNUMERIC).
  AND `example-project-id.silver_conformed.fn_is_critical_demurrage`(
    SAFE_CAST(ovr_dys AS INT64),
    SAFE_CAST(bil_amt AS NUMERIC)
  );
