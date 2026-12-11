-- ==============================================================================
-- looker_studio_metrics.sql
-- Calculated Metrics, KPI Definitions, and BI Engine Validation Queries
-- for ACME Target Architecture Dashboards (Looker Studio / Looker Core).
-- ==============================================================================

-- ------------------------------------------------------------------------------
-- 1. Dashboard 1: Detention & Demurrage (DMT) Performance
-- Source Table: `gold_marts.fct_detention_demurrage` (Shift-Left: Pre-aggregated Star Mart)
-- ------------------------------------------------------------------------------

-- KPI 1: Gross Demurrage Incurred
-- Formula: SUM(basic_tariff_amount)

-- KPI 2: Approved Commercial Waivers
-- Formula: SUM(manual_waiver_discount_amount)

-- KPI 3: Net Billed Demurrage
-- Formula: SUM(net_billed_amount)

-- KPI 4: Overall Waiver Discount Ratio (%)
-- Formula: SAFE_DIVIDE(SUM(manual_waiver_discount_amount), SUM(basic_tariff_amount)) * 100

-- Breakdown Query: Port of Discharge Performance & Demurrage Risk
SELECT
  pod_code AS port_of_discharge,
  COUNT(DISTINCT container_no) AS active_demurrage_containers,
  SUM(overdue_days) AS total_terminal_dwell_days,
  ROUND(AVG(overdue_days), 1) AS avg_days_overdue,
  SUM(basic_tariff_amount) AS gross_tariff_usd,
  SUM(manual_waiver_discount_amount) AS approved_waivers_usd,
  SUM(net_billed_amount) AS net_billed_demurrage_usd,
  ROUND(SAFE_DIVIDE(SUM(manual_waiver_discount_amount), SUM(basic_tariff_amount)) * 100.0, 2) AS waiver_ratio_pct
FROM
  `example-project-id.gold_marts.fct_detention_demurrage`
GROUP BY
  pod_code
ORDER BY
  net_billed_demurrage_usd DESC;


-- ------------------------------------------------------------------------------
-- 2. Dashboard 2: Booking Turnaround Time & 2-Hour SLA Adherence
-- Source Table: `gold_marts.fct_booking_turn_time`
-- ------------------------------------------------------------------------------

-- KPI 1: Global 2-Hour SLA Adherence Rate (%)
-- Formula: ROUND(COUNTIF(sla_target_met_bool = TRUE) / COUNT(booking_no) * 100.0, 2)

-- KPI 2: Total Teu Shipped
-- Formula: SUM(total_teu)

-- Breakdown Query: Booking Office Operations & SLA Adherence
SELECT
  booking_office_code,
  COUNT(booking_no) AS total_bookings_processed,
  COUNTIF(sla_target_met_bool = TRUE) AS bookings_under_2h,
  COUNTIF(sla_target_met_bool = FALSE) AS sla_breaches,
  ROUND(COUNTIF(sla_target_met_bool = TRUE) / COUNT(booking_no) * 100.0, 2) AS sla_adherence_pct,
  ROUND(AVG(turnaround_time_hours), 2) AS avg_processing_hours,
  SUM(total_teu) AS total_volume_teu
FROM
  `example-project-id.gold_marts.fct_booking_turn_time`
GROUP BY
  booking_office_code
ORDER BY
  total_bookings_processed DESC;


-- ------------------------------------------------------------------------------
-- 3. Dashboard 3: Accounts Receivable Aging & Risk Exposure
-- Source Table: `gold_marts.fct_ar_history`
-- ------------------------------------------------------------------------------

-- Breakdown Query: Financial Exposure by Aging Tier
SELECT
  aging_bucket,
  COUNT(invoice_key) AS invoice_count,
  SUM(invoice_total_amount) AS total_invoiced_usd,
  SUM(credited_amount) AS total_collected_usd,
  SUM(balance_amount) AS total_outstanding_exposure_usd,
  ROUND(SAFE_DIVIDE(SUM(credited_amount), SUM(invoice_total_amount)) * 100.0, 2) AS collection_rate_pct
FROM
  `example-project-id.gold_marts.fct_ar_history`
GROUP BY
  aging_bucket
ORDER BY
  CASE aging_bucket
    WHEN 'Settled' THEN 1
    WHEN 'Current (Not Due)' THEN 2
    WHEN '1-30 Days Overdue' THEN 3
    WHEN '31-60 Days Overdue' THEN 4
    ELSE 5
  END;


-- ------------------------------------------------------------------------------
-- 4. BI Engine Acceleration Empirical Audit
-- Verifies that queries against Gold Marts are accelerated in-memory (sub-second).
-- ------------------------------------------------------------------------------

SELECT
  job_id,
  user_email,
  query,
  total_bytes_processed,
  total_slot_ms,
  bi_engine_statistics.bi_engine_mode,
  bi_engine_statistics.acceleration_mode,
  ROUND(TIMESTAMP_DIFF(end_time, start_time, MILLISECOND) / 1000.0, 3) AS elapsed_seconds
FROM
  `example-project-id.region-us-central1.INFORMATION_SCHEMA.JOBS_BY_PROJECT`
WHERE
  creation_time > TIMESTAMP_SUB(CURRENT_TIMESTAMP(), INTERVAL 1 HOUR)
  AND query LIKE '%gold_marts%'
ORDER BY
  creation_time DESC
LIMIT 10;


-- ------------------------------------------------------------------------------
-- 5. Dashboard 4: ACME Mobile App Usage & Adoption Performance
-- Source Table: `gold_marts.fct_mobile_app_usage_mart` (or `looker_sim.v_mobile_app_usage_explore`)
-- ------------------------------------------------------------------------------

-- Query 1 (mobile_feature_usage_by_region): Mobile Feature Usage by RHQ & Country
SELECT
  rhq_code,
  country_name,
  module_name,
  SUM(total_clicks) AS total_clicks,
  IF(COUNTIF(distinct_devices_sketch IS NOT NULL) = 0, NULL, HLL_COUNT.MERGE(distinct_devices_sketch)) AS distinct_active_devices
FROM
  `example-project-id.gold_marts.fct_mobile_app_usage_mart`
WHERE
  record_type = 'INTERACTION_EVENT'
GROUP BY
  rhq_code,
  country_name,
  module_name
ORDER BY
  rhq_code,
  total_clicks DESC;


-- Query 2 (mobile_downloads_by_region): App Store Downloads by Platform & RHQ
SELECT
  rhq_code,
  country_name,
  SUM(total_android_downloads) AS android_downloads,
  SUM(total_ios_downloads) AS ios_downloads,
  SUM(total_apk_downloads) AS china_apk_downloads,
  SUM(total_downloads_incl_apk) AS total_downloads_incl_apk,
  SUM(total_downloads_excl_apk) AS total_downloads_excl_apk
FROM
  `example-project-id.gold_marts.fct_mobile_app_usage_mart`
WHERE
  record_type = 'APP_STORE_DOWNLOAD'
GROUP BY
  rhq_code,
  country_name
ORDER BY
  rhq_code,
  total_downloads_incl_apk DESC;


-- Query 3: Eco Calculator & Eco-Route Conversion Analysis
SELECT
  rhq_code,
  SUM(total_p2p_searches) AS total_p2p_searches,
  SUM(total_eco_route_searches) AS total_eco_route_searches,
  ROUND(SAFE_DIVIDE(SUM(total_eco_route_searches), SUM(total_p2p_searches)) * 100.0, 2) AS eco_route_adoption_pct,
  SUM(total_co2_sorted_searches) AS total_co2_sorted_searches,
  ROUND(SAFE_DIVIDE(SUM(total_co2_sorted_searches), SUM(total_p2p_searches)) * 100.0, 2) AS co2_sort_preference_pct,
  SUM(total_eco_calculator_visits) AS total_eco_calc_visits,
  SUM(total_eco_calc_clicks) AS total_eco_calc_clicks
FROM
  `example-project-id.gold_marts.fct_mobile_app_usage_mart`
WHERE
  record_type = 'INTERACTION_EVENT'
GROUP BY
  rhq_code
ORDER BY
  total_p2p_searches DESC;


-- Query 4: HLL Sketch Approximation Reconciliation Audit
-- Reconciles HLL_COUNT.MERGE(distinct_devices_sketch) in Gold against exact COUNT(DISTINCT device_id) in Silver
SELECT
  g.rhq_code,
  HLL_COUNT.MERGE(g.distinct_devices_sketch) AS gold_hll_distinct_devices,
  s.silver_exact_distinct_devices,
  ABS(HLL_COUNT.MERGE(g.distinct_devices_sketch) - s.silver_exact_distinct_devices) AS absolute_difference,
  ROUND(
    SAFE_DIVIDE(
      ABS(HLL_COUNT.MERGE(g.distinct_devices_sketch) - s.silver_exact_distinct_devices),
      s.silver_exact_distinct_devices
    ) * 100.0, 
    3
  ) AS relative_error_pct
FROM
  `example-project-id.gold_marts.fct_mobile_app_usage_mart` g
JOIN (
  SELECT
    rhq_code,
    COUNT(DISTINCT device_id) AS silver_exact_distinct_devices
  FROM
    `example-project-id.silver_conformed.fct_mobile_events`
  GROUP BY
    rhq_code
) s ON g.rhq_code = s.rhq_code
WHERE
  g.record_type = 'INTERACTION_EVENT'
GROUP BY
  g.rhq_code,
  s.silver_exact_distinct_devices
ORDER BY
  g.rhq_code;


-- Query 5: Multi-Grain DMC_PERIOD Rollup (Quarter / Month / ISO Week from 1 Daily Gold Mart)
-- Answers the key architectural question: "How do 10 dashboard tiles
-- at different time grains share 1 daily pre-aggregation table without losing distinct-device accuracy?"
SELECT
  calendar_year_quarter,
  calendar_quarter_desc,
  rhq_code,
  SUM(total_clicks) AS quarterly_clicks,
  IF(COUNTIF(distinct_devices_sketch IS NOT NULL) = 0, 0, HLL_COUNT.MERGE(distinct_devices_sketch)) AS quarterly_distinct_devices
FROM
  `example-project-id.gold_marts.fct_mobile_app_usage_mart`
WHERE
  record_type = 'INTERACTION_EVENT'
GROUP BY
  calendar_year_quarter,
  calendar_quarter_desc,
  rhq_code
ORDER BY
  calendar_year_quarter,
  quarterly_clicks DESC;


-- ------------------------------------------------------------------------------
-- 6. Dashboard 5: Medallion Pipeline & Data Quality Audit (Replaces legacy_sp_audit_log)
-- Source View: `looker_sim.v_pipeline_execution_audit`
-- ------------------------------------------------------------------------------
SELECT
  medallion_layer,
  target_table_name,
  legacy_sp_equivalent,
  domain_pipeline,
  materialized_row_count,
  failed_assertion_rows,
  execution_status,
  last_materialized_at
FROM
  `example-project-id.looker_sim.v_pipeline_execution_audit`
ORDER BY
  medallion_layer,
  target_table_name;
