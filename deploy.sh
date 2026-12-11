#!/usr/bin/env bash
# ==============================================================================
# deploy.sh - Master 6-Stage Phased Orchestrator for ACME Modern Data Architecture
#
# Resolves circular dependencies, enforces deployment gates, and guarantees
# zero race conditions between Cloud SQL, Datastream, BigQuery, and Dataform.
# ==============================================================================
set -euo pipefail
export PATH="${HOME}/.local/share/mise/shims:${HOME}/.local/bin:${PATH}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="${SCRIPT_DIR}/00_terraform"
OLTP_DIR="${SCRIPT_DIR}/01_source_oltp"
DATAFORM_DIR="${SCRIPT_DIR}/02_dataform_medallion"

DRY_RUN=false
SKIP_INFRA=false
PROJECT_ID="${PROJECT_ID:-$(gcloud config get-value project 2>/dev/null || echo "example-project-id")}"

for arg in "$@"; do
  case $arg in
    --dry-run)
      DRY_RUN=true
      shift
      ;;
    --skip-infra)
      SKIP_INFRA=true
      shift
      ;;
    --project-id=*)
      PROJECT_ID="${arg#*=}"
      shift
      ;;
  esac
done

export PROJECT_ID
export TF_VAR_project_id="${PROJECT_ID}"

echo "================================================================="
echo "🚀 ACME Modern Data Architecture Boilerplate: Automated Deployer"
echo "Target Project: ${PROJECT_ID}"
echo "================================================================="

# Preflight Toolchain Checks
echo "--> Checking toolchain prerequisites..."
command -v gcloud >/dev/null 2>&1 || { echo "ERROR: gcloud CLI is required." >&2; exit 1; }
command -v bq >/dev/null 2>&1 || { echo "ERROR: bq CLI is required." >&2; exit 1; }
command -v python3 >/dev/null 2>&1 || { echo "ERROR: python3 is required." >&2; exit 1; }

# Synchronize Dataform configuration to target project
echo "--> Configuring Dataform medallion architecture for ${PROJECT_ID}..."
cat <<EOF > "${DATAFORM_DIR}/.df-credentials.json"
{
  "projectId": "${PROJECT_ID}",
  "location": "us-central1"
}
EOF

sed -i "s/^defaultProject:.*/defaultProject: ${PROJECT_ID}/" "${DATAFORM_DIR}/workflow_settings.yaml"
sed -i "s/const PROJECT_ID = .*/const PROJECT_ID = \"${PROJECT_ID}\";/" "${DATAFORM_DIR}/includes/constants.js"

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
DATAFORM_CMD=$(resolve_dataform_bin)

if [ "${DRY_RUN}" = true ]; then
  echo "================================================================="
  echo "🧪 DRY RUN: Verifying components without cloud mutation..."
  echo "================================================================="
  python3 "${OLTP_DIR}/seed_data.py" --verify
  python3 "${OLTP_DIR}/seed_mobile_data.py" --verify
  python3 "${OLTP_DIR}/cdc_mutator.py" --verify
  python3 "${SCRIPT_DIR}/03_streaming_alerts/sandbox_alert_publisher.py" --verify
  python3 "${SCRIPT_DIR}/03_streaming_alerts/alert_subscriber.py" --verify
  ${DATAFORM_CMD} compile "${DATAFORM_DIR}"
  echo "================================================================="
  echo "✓ DRY RUN SUCCESSFUL: All components, schemas & models compiled cleanly!"
  echo "================================================================="
  exit 0
fi

if [ "${SKIP_INFRA}" = false ]; then
  # ----------------------------------------------------------------------------
  # Stage 1: Provision Cloud SQL PostgreSQL Instance
  # ----------------------------------------------------------------------------
  echo "--> [Stage 1/6] Provisioning Cloud SQL PostgreSQL (Logical Decoding ON)..."
  terraform -chdir="${TF_DIR}" init
  if [ "${TF_USE_DEFAULT_WORKSPACE:-0}" = "1" ]; then
    terraform -chdir="${TF_DIR}" workspace select default || true
  else
    terraform -chdir="${TF_DIR}" workspace select "${PROJECT_ID}" 2>/dev/null || terraform -chdir="${TF_DIR}" workspace new "${PROJECT_ID}"
  fi
  terraform -chdir="${TF_DIR}" apply -auto-approve \
    -target=google_sql_database_instance.booking_oltp \
    -target=google_sql_database.booking_oltp \
    -target=google_sql_user.postgres \
    -target=google_sql_user.datastream_user

  DB_HOST=$(terraform -chdir="${TF_DIR}" output -raw cloudsql_public_ip)
  export PGPASSWORD=$(terraform -chdir="${TF_DIR}" output -raw postgres_password)
  export DB_HOST

  # ----------------------------------------------------------------------------
  # Stage 2: Bootstrap Schemas, Synthetic Maritime Seed, and Replication Slot
  # ----------------------------------------------------------------------------
  echo "--> [Stage 2/6] Bootstrapping OLTP Schemas, Seeding Data & Creating Replication Slot..."
  "${OLTP_DIR}/bootstrap_db.sh"

  # ----------------------------------------------------------------------------
  # Stage 3: Provision Datastream CDC Stream, BigQuery Datasets & Pub/Sub
  # ----------------------------------------------------------------------------
  echo "--> [Stage 3/6] Starting Datastream Append-Only CDC Stream & Target Datasets..."
  terraform -chdir="${TF_DIR}" apply -auto-approve

  # ----------------------------------------------------------------------------
  # Stage 4: Empirical Datastream Backfill Sentinel
  # ----------------------------------------------------------------------------
  echo "--> [Stage 4/6] Polling BigQuery until Bronze CDC backfill is complete..."
  "${SCRIPT_DIR}/wait_for_bronze.sh"
fi

# ------------------------------------------------------------------------------
# Stage 5: Compile and Execute Dataform Medallion Architecture
# ------------------------------------------------------------------------------
echo "--> [Stage 5/6] Executing Dataform Medallion Pipeline (Staging -> Silver -> Gold)..."
${DATAFORM_CMD} run "${DATAFORM_DIR}"

# ------------------------------------------------------------------------------
# Stage 6: Smoke Testing & Performance Verification
# ------------------------------------------------------------------------------
echo "--> [Stage 6/6] Running end-to-end verification and BI performance smoke tests..."
"${SCRIPT_DIR}/verify_all.sh"

echo "================================================================="
echo "🎉 DEPLOYMENT COMPLETE: ACME Modern Lakehouse Boilerplate is LIVE!"
echo "================================================================="
