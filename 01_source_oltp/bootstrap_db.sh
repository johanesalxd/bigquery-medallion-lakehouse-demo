#!/usr/bin/env bash
# ==============================================================================
# bootstrap_db.sh - Stage 2: Cloud SQL PostgreSQL Schema, Seed & Replication Setup
# ==============================================================================
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

DB_HOST="${DB_HOST:-127.0.0.1}"
DB_PORT="${DB_PORT:-5432}"
DB_NAME="${DB_NAME:-booking_oltp}"
DB_USER="${DB_USER:-postgres}"
DATASTREAM_USER="${DATASTREAM_USER:-datastream_user}"

echo "================================================================="
echo "🐘 ACME TIDE Simulation: Cloud SQL PostgreSQL Bootstrapper"
echo "================================================================="
echo "Host:     ${DB_HOST}:${DB_PORT}"
echo "Database: ${DB_NAME}"
echo "User:     ${DB_USER}"
echo "================================================================="

run_sql_file() {
  local file="$1"
  if command -v psql >/dev/null 2>&1; then
    psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f "${file}"
  else
    python3 "${SCRIPT_DIR}/exec_sql.py" "${file}" "${DB_HOST}" "${DB_PORT}" "${DB_NAME}" "${DB_USER}" "${PGPASSWORD:-}"
  fi
}

run_sql_stdin() {
  if command -v psql >/dev/null 2>&1; then
    psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1
  else
    python3 "${SCRIPT_DIR}/exec_sql.py" "-" "${DB_HOST}" "${DB_PORT}" "${DB_NAME}" "${DB_USER}" "${PGPASSWORD:-}"
  fi
}

# 1. Apply DDL Schemas
echo "--> 1/4 Applying DDL schemas..."
run_sql_file "${SCRIPT_DIR}/schemas/01_bookings.sql"
run_sql_file "${SCRIPT_DIR}/schemas/02_demurrage.sql"
run_sql_file "${SCRIPT_DIR}/schemas/03_ar_and_users.sql"
run_sql_file "${SCRIPT_DIR}/schemas/04_mobile_app.sql"
echo "✓ Schemas successfully created."

# 2. Generate and Insert Synthetic Seed Data
echo "--> 2/4 Seeding synthetic maritime and mobile telemetry data..."
SEED_SQL=$(mktemp /tmp/tide_seed_XXXXXX.sql)
python3 "${SCRIPT_DIR}/seed_data.py" --num-bookings 150 --output-sql "${SEED_SQL}"
run_sql_file "${SEED_SQL}"
rm -f "${SEED_SQL}"

SEED_MOBILE_SQL=$(mktemp /tmp/tide_mobile_seed_XXXXXX.sql)
python3 "${SCRIPT_DIR}/seed_mobile_data.py" --output-sql "${SEED_MOBILE_SQL}"
run_sql_file "${SEED_MOBILE_SQL}"
rm -f "${SEED_MOBILE_SQL}"
echo "✓ Synthetic data successfully seeded."

# 3. Configure Datastream User Permissions
echo "--> 3/4 Granting replication roles & permissions to ${DATASTREAM_USER} and ${DB_USER}..."
run_sql_stdin <<EOSQL
DO \$\$
BEGIN
  -- Grant replication to DB_USER so it can manage replication slots
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = '${DB_USER}') THEN
    ALTER USER ${DB_USER} WITH REPLICATION;
    GRANT cloudsqllogical TO ${DB_USER};
  END IF;

  -- Grant replication and read access to datastream user
  IF EXISTS (SELECT FROM pg_roles WHERE rolname = '${DATASTREAM_USER}') THEN
    ALTER USER ${DATASTREAM_USER} WITH REPLICATION;
    GRANT cloudsqllogical TO ${DATASTREAM_USER};
    GRANT USAGE ON SCHEMA public TO ${DATASTREAM_USER};
    GRANT SELECT ON ALL TABLES IN SCHEMA public TO ${DATASTREAM_USER};
    ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT ON TABLES TO ${DATASTREAM_USER};
  END IF;
END
\$\$;
EOSQL
echo "✓ Permissions configured."

# 4. Create Publication & Logical Replication Slot
echo "--> 4/4 Setting up Datastream publication & replication slot..."
run_sql_stdin <<EOSQL
-- Drop and recreate publication for all 14 simulated tables (8 maritime + 6 mobile telemetry)
DROP PUBLICATION IF EXISTS datastream_publication;
CREATE PUBLICATION datastream_publication FOR TABLE 
    tide_bkg_master,
    tide_ecm_bkg_master,
    tide_bkg_cntr,
    tide_dmt_pck,
    tide_dmt_chg,
    tide_dmt_mnu,
    tide_ar_his,
    tide_user_lm,
    master_countries,
    master_features,
    user_profiles,
    mob_user_actions,
    mob_app_downloads,
    dmc_period;
EOSQL

run_sql_stdin <<EOSQL
-- Create replication slot using pgoutput plugin if it doesn't already exist
DO \$\$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_replication_slots WHERE slot_name = 'datastream_slot') THEN
    PERFORM pg_create_logical_replication_slot('datastream_slot', 'pgoutput');
  END IF;
END
\$\$;
EOSQL

echo "================================================================="
echo "✓ Stage 2 Complete: Database ready for Datastream CDC Ingestion!"
echo "================================================================="
