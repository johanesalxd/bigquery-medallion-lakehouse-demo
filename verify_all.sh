#!/usr/bin/env bash
# ==============================================================================
# verify_all.sh - End-to-End Test Suite & Verification Sentinel
# ==============================================================================
set -euo pipefail
export PATH="${HOME}/.local/share/mise/shims:${HOME}/.local/bin:${PATH}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_ID="${PROJECT_ID:-example-project-id}"

resolve_dataform_bin() {
  if command -v dataform >/dev/null 2>&1; then
    command -v dataform
    return 0
  fi
  local cached_bin
  cached_bin=$(find "${HOME}/.npm/_npx" -maxdepth 4 \( -type f -o -type l \) -name "dataform" 2>/dev/null | head -n 1 || true)
  if [ -n "${cached_bin}" ] && [ -x "${cached_bin}" ]; then
    echo "${cached_bin}"
    return 0
  fi
  echo "npx --yes @dataform/cli@3.0.59"
}

echo "================================================================="
echo "🔍 Running ACME Modern Lakehouse Verification Suite"
echo "================================================================="

# 1. Component Self-Verifications
echo "--> [1/6] Verifying OLTP Synthetic Maritime Generator..."
python3 "${SCRIPT_DIR}/01_source_oltp/seed_data.py" --verify

echo "--> [2/6] Verifying Mobile App Usage Telemetry Generator..."
python3 "${SCRIPT_DIR}/01_source_oltp/seed_mobile_data.py" --verify

echo "--> [3/6] Verifying Live Transaction & CDC Mutator..."
python3 "${SCRIPT_DIR}/01_source_oltp/cdc_mutator.py" --verify

echo "--> [4/6] Verifying Reverse ETL Alert Publisher..."
python3 "${SCRIPT_DIR}/03_streaming_alerts/sandbox_alert_publisher.py" --verify

echo "--> [5/6] Verifying Reverse ETL Alert Subscriber..."
python3 "${SCRIPT_DIR}/03_streaming_alerts/alert_subscriber.py" --verify

echo "--> [6/6] Verifying Dataform Medallion Architecture Compilation..."
DATAFORM_CMD=$(resolve_dataform_bin)
COMPILE_OUTPUT=$(${DATAFORM_CMD} compile "${SCRIPT_DIR}/02_dataform_medallion")
echo "${COMPILE_OUTPUT}"
echo "${COMPILE_OUTPUT}" | grep -q "Compiled 72 action(s)" || {
  echo "❌ ERROR: Expected Dataform to compile exactly 72 actions."
  exit 1
}

# Optional BigQuery Live Environment Sanity Checks
if command -v bq >/dev/null 2>&1; then
  echo "-----------------------------------------------------------------"
  echo "Checking BigQuery Gold Mart schema resolutions (Dry-Runs)..."
  
  DRY_RUN_DEMURRAGE="SELECT COUNT(1) FROM \`${PROJECT_ID}.gold_marts.fct_detention_demurrage\`"
  if bq query --use_legacy_sql=false --dry_run "${DRY_RUN_DEMURRAGE}" >/dev/null 2>&1; then
    echo "  ✓ Gold Mart 'fct_detention_demurrage' query resolution: PASS"
  else
    echo "  ℹ Note: BigQuery datasets not yet deployed to live cloud (run ./deploy.sh to deploy)."
  fi

  DRY_RUN_MOBILE="SELECT COUNT(1) FROM \`${PROJECT_ID}.gold_marts.fct_mobile_app_usage_mart\`"
  if bq query --use_legacy_sql=false --dry_run "${DRY_RUN_MOBILE}" >/dev/null 2>&1; then
    echo "  ✓ Gold Mart 'fct_mobile_app_usage_mart' query resolution: PASS"
  fi

  DRY_RUN_AUDIT="SELECT COUNT(1) FROM \`${PROJECT_ID}.looker_sim.v_pipeline_execution_audit\`"
  if bq query --use_legacy_sql=false --dry_run "${DRY_RUN_AUDIT}" >/dev/null 2>&1; then
    echo "  ✓ Pipeline Observability 'v_pipeline_execution_audit' query resolution: PASS"
  fi
fi

echo "================================================================="
echo "✅ ALL VERIFICATION GATES PASSED (100% GREEN)"
echo "================================================================="
