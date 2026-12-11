#!/usr/bin/env bash
# ==============================================================================
# wait_for_bronze.sh - Empirical Datastream Backfill Sentinel
# Polls BigQuery until all 14 Bronze CDC tables are populated by Datastream.
# Prevents Dataform compilation and execution race conditions.
# ==============================================================================
set -euo pipefail

PROJECT_ID="${PROJECT_ID:-example-project-id}"
DATASET_ID="${DATASET_ID:-bronze_cdc}"
MAX_ATTEMPTS="${MAX_ATTEMPTS:-30}"
SLEEP_SECONDS="${SLEEP_SECONDS:-15}"

REQUIRED_TABLES=(
  "public_tide_bkg_master"
  "public_tide_ecm_bkg_master"
  "public_tide_bkg_cntr"
  "public_tide_dmt_pck"
  "public_tide_dmt_chg"
  "public_tide_dmt_mnu"
  "public_tide_ar_his"
  "public_tide_user_lm"
  "public_master_countries"
  "public_master_features"
  "public_user_profiles"
  "public_mob_user_actions"
  "public_mob_app_downloads"
  "public_dmc_period"
)

echo "================================================================="
echo "⏳ Waiting for Datastream CDC backfill into BigQuery [${DATASET_ID}]..."
echo "================================================================="

for ((i=1; i<=MAX_ATTEMPTS; i++)); do
  echo "[Attempt ${i}/${MAX_ATTEMPTS}] Checking table population in ${PROJECT_ID}.${DATASET_ID}..."

  ALL_PRESENT=true
  for tbl in "${REQUIRED_TABLES[@]}"; do
    COUNT_QUERY="SELECT COUNT(1) FROM \`${PROJECT_ID}.${DATASET_ID}.${tbl}\`"
    ROW_COUNT=$(bq query --use_legacy_sql=false --format=csv --quiet "${COUNT_QUERY}" 2>&1 | grep -E '^[0-9]+$' | tail -n 1 || true)
    ROW_COUNT="${ROW_COUNT:-0}"

    if [[ "${ROW_COUNT}" -gt 0 ]]; then
      echo "  ✓ Table ${tbl}: ${ROW_COUNT} rows populated."
    else
      echo "  ⏳ Table ${tbl}: waiting for initial backfill (current rows: ${ROW_COUNT})..."
      ALL_PRESENT=false
      break
    fi
  done

  if [ "${ALL_PRESENT}" = true ]; then
    echo "================================================================="
    echo "✓ All 14 Bronze CDC tables successfully populated in BigQuery!"
    echo "================================================================="
    exit 0
  fi

  sleep "${SLEEP_SECONDS}"
done

echo "ERROR: Timed out waiting for Datastream backfill after $((MAX_ATTEMPTS * SLEEP_SECONDS)) seconds." >&2
exit 1
