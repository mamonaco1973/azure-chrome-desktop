#!/bin/bash
# ==============================================================================
# apply.sh - build the Chrome Remote Desktop lab on Azure
# ------------------------------------------------------------------------------
#   1. 01-network: resource group, VNet + NSG, Key Vault (crduser password
#      and CRD PIN), and the hosts' managed identity.
#   2. 02-packer: the Xubuntu + Chrome Remote Desktop image.
#   3. 03-servers: the Xubuntu and Windows Server 2025 hosts.
#   4. validate.sh.
#
# Registering the hosts with Chrome Remote Desktop is a separate step:
# run ./register-crd.sh afterwards.
# ==============================================================================

set -euo pipefail
cd "$(dirname "$0")"

./check_env.sh

# ------------------------------------------------------------------------------
# Phase 1: network, Key Vault, identity
# ------------------------------------------------------------------------------
echo "NOTE: Building network, Key Vault and identity..."
terraform -chdir=01-network init -input=false
terraform -chdir=01-network apply -auto-approve -input=false

vault=$(terraform -chdir=01-network output -raw vault_name)

# ------------------------------------------------------------------------------
# Phase 2: Xubuntu + Chrome Remote Desktop image
# ------------------------------------------------------------------------------
echo "NOTE: Building the Chrome Desktop image with Packer..."
packer init 02-packer
(
  cd 02-packer
  packer build \
    -var "client_id=${ARM_CLIENT_ID}" \
    -var "client_secret=${ARM_CLIENT_SECRET}" \
    -var "subscription_id=${ARM_SUBSCRIPTION_ID}" \
    -var "tenant_id=${ARM_TENANT_ID}" \
    chrome_desktop_image.pkr.hcl
)

# ------------------------------------------------------------------------------
# Phase 3: the two hosts
# ------------------------------------------------------------------------------
echo "NOTE: Building the Xubuntu and Windows hosts..."
terraform -chdir=03-servers init -input=false
terraform -chdir=03-servers apply -auto-approve -input=false \
  -var "vault_name=${vault}"

./validate.sh
