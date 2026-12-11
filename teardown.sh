#!/usr/bin/env bash
# ==============================================================================
# teardown.sh - Safe Tear Down for ACME Boilerplate Sandbox Resources
# ==============================================================================
set -euo pipefail
export PATH="${HOME}/.local/share/mise/shims:${HOME}/.local/bin:${PATH}"

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
TF_DIR="${SCRIPT_DIR}/00_terraform"

echo "================================================================="
echo "⚠️  Destroying ACME Modern Data Architecture Sandbox Resources..."
echo "================================================================="

if [ -d "${TF_DIR}/.terraform" ]; then
  echo "--> Running Terraform Destroy..."
  terraform -chdir="${TF_DIR}" destroy -auto-approve
  echo "✓ Terraform-managed cloud resources destroyed."
else
  echo "ℹ No active terraform state found in ${TF_DIR}."
fi

echo "✓ Teardown complete."
