#!/bin/bash
# ==============================================================================
# check_env.sh - tools, credentials and a clean slate before apply
#
# Logs in to Azure with the service principal in ARM_*, then refuses to
# build over a crd-rg that the Terraform state doesn't know about.
# ==============================================================================

set -euo pipefail
cd "$(dirname "$0")"

# ==============================================================================
# TOOLS
# ==============================================================================

missing=0
for cmd in az terraform packer jq; do
  if ! command -v "${cmd}" > /dev/null 2>&1; then
    echo "ERROR: ${cmd} is not in PATH."
    missing=1
  fi
done
[ "${missing}" -eq 0 ] || exit 1
echo "NOTE: az, terraform, packer and jq are in PATH."

# ==============================================================================
# CREDENTIALS
# ==============================================================================

for var in ARM_CLIENT_ID ARM_CLIENT_SECRET ARM_SUBSCRIPTION_ID ARM_TENANT_ID
do
  if [ -z "${!var:-}" ]; then
    echo "ERROR: ${var} is not set."
    exit 1
  fi
done

# Output is discarded: it would echo account details into logs and casts.
if ! az login --service-principal --username "${ARM_CLIENT_ID}" \
  --password "${ARM_CLIENT_SECRET}" --tenant "${ARM_TENANT_ID}" \
  > /dev/null 2>&1; then
  echo "ERROR: Azure login with the service principal failed."
  exit 1
fi
az account set --subscription "${ARM_SUBSCRIPTION_ID}"
echo "NOTE: Logged in to Azure."

# ==============================================================================
# CLEAN SLATE
# ==============================================================================
# With no state, an existing crd-rg is someone else's build (or a lost
# state file): applying would collide with it, so stop instead.

state=$(terraform -chdir=01-network state list 2>/dev/null | wc -l || true)
if [ "${state}" -eq 0 ] && [ "$(az group exists --name crd-rg)" = "true" ]
then
  echo "ERROR: crd-rg exists but the Terraform state is empty."
  echo "       Delete it, or restore the state, before applying."
  exit 1
fi
