# ==============================================================================
# lookml_golden_template_example.lkml
# Reference LookML Architecture for Mobile App Telemetry Pattern (4-Join Refactoring)
#
# Reference Architectural Objectives:
# 1. Eliminates runtime multi-table LookML joins (4-join `mobile_app_usage` -> 0 joins).
# 2. Replaces derived-table SQL (`legacy_calendar_pdt.view` GROUP BY) with pre-conformed
#    daily dimensions (`DMC_PERIOD`) and mergeable HyperLogLog++ (`HLL_COUNT.MERGE`)
#    sketches so 10+ dashboard tiles query 1 single daily Gold Mart.
# 3. Demonstrates LookML `extends` / refinements to override dimensions or add
#    departmental KPIs without duplicating base SQL.
# 4. Enforces multi-tenant security via `access_filter` in Looker while keeping
#    BigQuery Gold storage RLS-free for sub-second BI Engine acceleration.
# 5. Replaces legacy `legacy_sp_audit_log` monitoring with `v_pipeline_execution_audit`.
# ==============================================================================

connection: "acme_bigquery_lakehouse_governed_sa"

# ------------------------------------------------------------------------------
# 1. BASE VIEW: Direct Table Reference to Gold Star Mart (Zero Runtime Joins)
# ------------------------------------------------------------------------------
view: base_mobile_app_usage_mart {
  sql_table_name: `example-project-id.gold_marts.fct_mobile_app_usage_mart` ;;
  drill_fields: [rhq_code, country_name, module_name, action_type]

  # --- Primary & Partition Keys ---
  dimension_group: event {
    type: time
    timeframes: [raw, date, day_of_week, month_name]
    convert_tz: no
    datatype: date
    sql: ${TABLE}.event_date ;;
    description: "Partition key (event_date). Always include in dashboard filters for partition pruning."
  }

  # --- Pre-Conformed DMC_PERIOD Hierarchy (Replaces `legacy_calendar_pdt.view` join) ---
  dimension: calendar_year {
    type: number
    sql: ${TABLE}.calendar_year ;;
    label: "BSE Year (DMC_PERIOD)"
  }

  dimension: calendar_year_quarter {
    type: string
    sql: ${TABLE}.calendar_year_quarter ;;
    label: "BSE Year-Quarter (e.g., 2024Q1)"
  }

  dimension: calendar_year_month {
    type: number
    sql: ${TABLE}.calendar_year_month ;;
    label: "BSE Year-Month (YYYYMM)"
  }

  dimension: iso_year_week {
    type: number
    sql: ${TABLE}.iso_year_week ;;
    label: "ISO Year-Week (YYYYWW)"
  }

  # --- Pre-Conformed Geography Hierarchy (Replaces `legacy_location_hierarchy` join) ---
  dimension: rhq_code {
    type: string
    sql: ${TABLE}.rhq_code ;;
    label: "Regional HQ (RHQ)"
  }

  dimension: country_code {
    type: string
    sql: ${TABLE}.country_code ;;
    label: "Country ISO Code"
  }

  dimension: country_name {
    type: string
    sql: ${TABLE}.country_name ;;
    label: "Country Name"
  }

  # --- Telemetry & Module Dimensions ---
  dimension: record_type {
    type: string
    sql: ${TABLE}.record_type ;;
    label: "Telemetry Stream (INTERACTION_EVENT vs APP_STORE_DOWNLOAD)"
  }

  dimension: module_name {
    type: string
    sql: ${TABLE}.module_name ;;
    label: "App Feature Module"
  }

  dimension: action_type {
    type: string
    sql: ${TABLE}.action_type ;;
    label: "Granular Action Type"
  }

  # --- Additive Measures (Roll up across any DMC_PERIOD grain: Day/Week/Month/Qtr/Year) ---
  measure: total_clicks {
    type: sum
    sql: ${TABLE}.total_clicks ;;
    label: "Total Feature Clicks"
    value_format_name: decimal_0
  }

  measure: total_downloads_incl_apk {
    type: sum
    sql: ${TABLE}.total_downloads_incl_apk ;;
    label: "Total Downloads (Incl. China APK)"
    value_format_name: decimal_0
  }

  measure: total_downloads_excl_apk {
    type: sum
    sql: ${TABLE}.total_downloads_excl_apk ;;
    label: "Total Store Downloads (iOS + Google Play)"
    value_format_name: decimal_0
  }

  measure: total_apk_downloads {
    type: sum
    sql: ${TABLE}.total_apk_downloads ;;
    label: "China Direct APK Downloads"
    value_format_name: decimal_0
  }

  # --- Non-Additive Cardinality Measure via Mergeable HLL++ Sketch ---
  # Answers the key architectural question: "How do 10 dashboard tiles at different
  # grains share 1 daily pre-aggregation table without losing distinct-device accuracy?"
  measure: distinct_active_devices {
    type: number
    sql: IF(COUNTIF(${TABLE}.distinct_devices_sketch IS NOT NULL) = 0, 0, HLL_COUNT.MERGE(${TABLE}.distinct_devices_sketch)) ;;
    label: "Distinct Active Devices (HLL++ Merge)"
    value_format_name: decimal_0
  }
}

# ------------------------------------------------------------------------------
# 2. EXTENSION LAYER: LookML Inheritance (`extends`) for Departmental KPIs
#    Demonstrates overriding labels and adding derived Eco/Sustainability KPIs
#    without touching the base view or creating new SQL derived tables.
# ------------------------------------------------------------------------------
view: ext_sustainability_and_eco_kpis {
  extends: [base_mobile_app_usage_mart]

  # Override base dimension label for executive sustainability reporting
  dimension: module_name {
    label: "Digital Sustainability & E-Commerce Module"
  }

  measure: total_p2p_searches {
    type: sum
    sql: ${TABLE}.total_p2p_searches ;;
    label: "Total P2P Schedule Searches"
  }

  measure: total_eco_route_searches {
    type: sum
    sql: ${TABLE}.total_eco_route_searches ;;
    label: "Eco-Route Checked Searches"
  }

  measure: eco_route_adoption_rate {
    type: number
    sql: SAFE_DIVIDE(${total_eco_route_searches}, ${total_p2p_searches}) ;;
    label: "Eco-Route Adoption Rate (%)"
    value_format_name: percent_1
  }

  measure: total_co2_sorted_searches {
    type: sum
    sql: ${TABLE}.total_co2_sorted_searches ;;
    label: "CO2 Low-Emission Sorted Searches"
  }

  measure: co2_sort_preference_rate {
    type: number
    sql: SAFE_DIVIDE(${total_co2_sorted_searches}, ${total_p2p_searches}) ;;
    label: "CO2 Sort Preference Rate (%)"
    value_format_name: percent_1
  }
}

# ------------------------------------------------------------------------------
# 3. TIER 1 GOVERNED EXPLORE: Zero-Join BI Engine Accelerated Explore
#    Replaces the 4-Join `mobile_app_usage` model with 1 extended view + `access_filter`
# ------------------------------------------------------------------------------
explore: mobile_app_usage_golden {
  from: ext_sustainability_and_eco_kpis
  label: "Tier 1: ACME Mobile App Usage & Adoption (BI Engine Accelerated)"
  description: "Single-table Star Mart replacing 4 runtime joins. Enforces RHQ tenancy via Looker access_filter while keeping BigQuery storage RLS-free for sub-second BI Engine caching."

  # Mandatory Partition Filter to prevent full-table scans
  always_filter: {
    filters: [mobile_app_usage_golden.event_date: "365 days"]
  }

  # Row-Level Tenancy enforced in Looker (preserving BigQuery BI Engine cache)
  access_filter: {
    field: mobile_app_usage_golden.rhq_code
    user_attribute: acme_user_rhq
  }
}

# ------------------------------------------------------------------------------
# 4. PIPELINE OBSERVABILITY EXPLORE: Replaces `legacy_sp_audit_log` Stored Procedure Logs
# ------------------------------------------------------------------------------
view: v_pipeline_execution_audit {
  sql_table_name: `example-project-id.looker_sim.v_pipeline_execution_audit` ;;

  dimension: medallion_layer {
    type: string
    sql: ${TABLE}.medallion_layer ;;
  }

  dimension: target_table_name {
    type: string
    sql: ${TABLE}.target_table_name ;;
    primary_key: yes
  }

  dimension: legacy_sp_equivalent {
    type: string
    sql: ${TABLE}.legacy_sp_equivalent ;;
    label: "Replaced Legacy Stored Procedure"
  }

  dimension: execution_status {
    type: string
    sql: ${TABLE}.execution_status ;;
    label: "Pipeline Health Status (SUCCESS / FAIL)"
  }

  measure: total_materialized_rows {
    type: sum
    sql: ${TABLE}.materialized_row_count ;;
  }

  measure: total_failed_assertions {
    type: sum
    sql: ${TABLE}.failed_assertion_rows ;;
    label: "Failed Data Quality Assertions"
  }
}

explore: pipeline_execution_audit {
  from: v_pipeline_execution_audit
  label: "DataOps: Medallion Pipeline & Assertion Monitor (Replaces legacy_sp_audit_log)"
}
