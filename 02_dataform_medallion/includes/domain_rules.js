/**
 * domain_rules.js - Shared Dataform JavaScript Business-Rule Macros.
 *
 * Single source of truth for SQL expressions shared across Staging (`01_staging`),
 * Silver (`02_silver`), and Real-Time Lambda (`04_lambda`) models, eliminating
 * copy-pasted CASE mappings, JSON extraction, and interaction flags.
 */

/**
 * Canonical booking status code -> human-readable description mapping.
 * Shared across `dim_booking`, `dim_booking_scd2`, and `v_realtime_booking`.
 *
 * @param {string} statusCol - SQL column expression for `booking_status_code`.
 * @param {string} [fallbackLabel="'Unknown'"] - SQL string literal for unrecognized codes.
 * @returns {string} GoogleSQL CASE expression.
 */
function bookingStatusDesc(statusCol, fallbackLabel = "'Unknown'") {
  return `CASE ${statusCol}
    WHEN 'W' THEN 'Waiting'
    WHEN 'F' THEN 'Firm'
    WHEN 'A' THEN 'Approved'
    WHEN 'S' THEN 'Split'
    WHEN 'X' THEN 'Cancelled'
    ELSE ${fallbackLabel}
  END`;
}

/**
 * Canonical demurrage charge status code -> human-readable description mapping.
 * Shared across `fct_demurrage_charges` and `v_realtime_demurrage`.
 *
 * @param {string} statusCol - SQL column expression for `charge_status_code`.
 * @param {string} [fallbackLabel="'Unknown'"] - SQL string literal for unrecognized codes.
 * @returns {string} GoogleSQL CASE expression.
 */
function demurrageChargeStatusDesc(statusCol, fallbackLabel = "'Unknown'") {
  return `CASE ${statusCol}
    WHEN 'C' THEN 'Calculated'
    WHEN 'F' THEN 'Confirmed'
    WHEN 'I' THEN 'Invoiced'
    WHEN 'U' THEN 'Uninvoiced'
    WHEN 'N' THEN 'No Charge'
    WHEN 'E' THEN 'Error'
    ELSE ${fallbackLabel}
  END`;
}

/**
 * Canonical 8 binary interaction flags derived from mobile clickstream events
 * (aligned with legacy mobile usage interaction rules).
 * Shared verbatim between `fct_mobile_events` and `v_realtime_mobile_app_usage`.
 *
 * @param {string} [alias=""] - Optional table alias (e.g., "e").
 * @returns {string} Comma-separated SQL select-list expressions for all 8 flags.
 */
function mobileInteractionFlags(alias = "") {
  const p = alias ? `${alias}.` : "";
  return `-- Derived interaction flags conforming to legacy mobile usage interaction rules
  -- Rule 1: P2P_SRCH_KNT
  CASE
    WHEN ${p}entity IN ('POINTTOPOINTSCHEDULE', 'ECO_SEARCH_P2P_SCHEDULE_DISABLE_ECO_ROUTE_MODE', 'ECO_SEARCH_P2P_SCHEDULE_ENABLE_ECO_ROUTE_MODE')
    THEN 1
    ELSE 0
  END AS is_p2p_search,
  -- Rule 2: P2P_SRCH_ECO_RTE_KNT
  CASE
    WHEN ${p}entity = 'ECO_SEARCH_P2P_SCHEDULE_ENABLE_ECO_ROUTE_MODE'
    THEN 1
    ELSE 0
  END AS is_eco_route_search,
  -- Rule 3: P2P_SORT_CO2_KNT
  CASE
    WHEN ${p}entity = 'ECO_P2P_SCHEDULE_RESULT_PAGE_SORT_BY_TYPE' AND ${p}p2p_sort_by = 'LOWEST_CO2_EMISSION'
    THEN 1
    ELSE 0
  END AS is_co2_sort,
  -- Rule 4: P2P_ECO_RTE_ON_KNT
  CASE
    WHEN ${p}skd_iqry_sub_type = 'With Eco-Route'
    THEN 1
    ELSE 0
  END AS is_eco_route_active,
  -- SP:234: ECO_DIR_ACSS_VST_KNT
  CASE
    WHEN ${p}entity IN ('ECO_ACCESS_ECO_CALCULATOR_SEARCH_RESULT_PAGE_FROM_P2P', 'ECO_ACCESS_ECO_CALCULATOR_PAGE_FROM_SCHEDULE_ENQUIRY')
    THEN 1
    ELSE 0
  END AS is_eco_direct_visit,
  -- SP:236: ECO_SRCH_CALC_KNT
  CASE
    WHEN ${p}entity = 'ECO_CALCULATOR_PAGE_TRIGGER_CALCULATE_BUTTON'
    THEN 1
    ELSE 0
  END AS is_eco_calc_click,
  -- SP:180: SCAN_KNT
  CASE
    WHEN ${p}entity IN ('TEXTSCANNING', 'TEXT_SCANNING_EDIT', 'TEXTSCANNING_RETAKE')
    THEN 1
    ELSE 0
  END AS is_ocr_scan,
  -- SP:244: RMD_SMT_VGM_KNT
  CASE
    WHEN ${p}entity = 'REMINDER_SUBMIT_VGM'
    THEN 1
    ELSE 0
  END AS is_reminder_action`;
}

/**
 * Unpacks semi-structured mobile telemetry JSON attributes safely via native JSON_VALUE.
 * Applies `fn_norm_upper_code` semantics (trim + uppercase + empty-to-NULL) on port and
 * booking codes (`porCode`, `delCode`, and `bkgNo`/`booking_no` inside COALESCE so an empty
 * `$.bkgNo` cleanly falls back to `$.booking_no`), while preserving original casing
 * (`NULLIF(TRIM(...), '')`) on `sortBy` and `emissionType` for 1:1 parity with
 * the legacy mobile usage batch pipeline and `cq_beacon_hot_sink.sql`.
 *
 * @param {string} [extraCol="extra"] - JSON/STRING column containing event payload.
 * @param {string|null} [normFn=null] - Optional persistent SQL UDF ref (e.g., `ref("fn_norm_upper_code")`).
 * @returns {string} Comma-separated SQL select-list expressions for unpacked fields.
 */
function unpackMobileExtraJson(extraCol = "extra", normFn = null) {
  const normUpper = (expr) => (normFn ? `${normFn}(${expr})` : `NULLIF(UPPER(TRIM(${expr})), '')`);
  const trimOnly = (expr) => `NULLIF(TRIM(${expr}), '')`;
  return `${normUpper(`JSON_VALUE(${extraCol}, '$.porCode')`)} AS p2p_origin_port_code,
  ${normUpper(`JSON_VALUE(${extraCol}, '$.delCode')`)} AS p2p_destination_port_code,
  ${trimOnly(`JSON_VALUE(${extraCol}, '$.sortBy')`)} AS p2p_sort_by,
  COALESCE(${normUpper(`JSON_VALUE(${extraCol}, '$.bkgNo')`)}, ${normUpper(`JSON_VALUE(${extraCol}, '$.booking_no')`)}) AS tracking_booking_no,
  ${trimOnly(`JSON_VALUE(${extraCol}, '$.emissionType')`)} AS emission_calculation_type`;
}

module.exports = {
  bookingStatusDesc,
  demurrageChargeStatusDesc,
  mobileInteractionFlags,
  unpackMobileExtraJson
};
