#!/bin/bash
# ==============================================================================
# destroy.sh - tear the lab down, then ask Azure, not Terraform, whether
# anything is left. Safe to rerun.
#
# The hosts stay listed (offline) in your Chrome Remote Desktop device list.
# Delete them at https://remotedesktop.google.com/access.
# ==============================================================================

set -euo pipefail
cd "$(dirname "$0")"

./check_env.sh > /dev/null || true

# A deleted vault has no tag to search for, only its name: note it first.
vault=$(terraform -chdir=01-network output -raw vault_name 2>/dev/null || true)
[[ "${vault}" == crd-kv-* ]] || vault=""

# ==============================================================================
# PHASE 1: HOSTS
# ==============================================================================

if [ -n "$(terraform -chdir=03-servers state list 2>/dev/null || true)" ]; then
  echo "NOTE: Destroying the hosts..."
  terraform -chdir=03-servers init -input=false > /dev/null
  terraform -chdir=03-servers destroy -auto-approve -input=false \
    -var "vault_name=${vault:-unknown}"
else
  echo "NOTE: No hosts in the Terraform state; skipping."
fi

# ==============================================================================
# PHASE 2: PACKER IMAGES
# ==============================================================================
# Terraform doesn't own them, and they would keep crd-rg from being deleted.

if [ "$(az group exists --name crd-rg)" = "true" ]; then
  for image in $(az image list --resource-group crd-rg \
      --query "[?starts_with(name, 'chrome_desktop_image')].name" -o tsv); do
    echo "NOTE: Deleting image ${image}"
    az image delete --resource-group crd-rg --name "${image}"
  done
fi

# ==============================================================================
# PHASE 3: NETWORK, KEY VAULT, IDENTITY
# ==============================================================================
# The provider purges the vault on destroy (01-network/main.tf).

if [ -n "$(terraform -chdir=01-network state list 2>/dev/null || true)" ]; then
  echo "NOTE: Destroying network, Key Vault and identity..."
  terraform -chdir=01-network init -input=false > /dev/null
  terraform -chdir=01-network destroy -auto-approve -input=false
else
  echo "NOTE: No network in the Terraform state; skipping."
fi

# ==============================================================================
# LEFTOVER CHECK
# ==============================================================================
# A failing call is a failure: "could not look" must not read as "nothing".

echo "NOTE: Checking for leftovers."

leftovers() {
  local out
  out=$(az group exists --name crd-rg) || return 1
  [ "${out}" = "false" ] || echo "resource group crd-rg"
  az resource list --tag lab=azure-chrome-desktop \
    --query "[].id" --output tsv || return 1
  if [ -n "${vault}" ]; then
    az keyvault list-deleted --resource-type vault \
      --query "[?name=='${vault}'].name" --output tsv || return 1
  fi
}

# Azure's resource search can trail a delete by a minute or two, so a hit
# only counts if it is still there after a few retries.
left="could not ask Azure"
for _ in $(seq 1 12); do
  left=$(leftovers) || left="could not ask Azure"
  [ -z "${left}" ] && break
  sleep 15
done

if [ -n "${left}" ]; then
  echo "ERROR: Still present:" >&2
  sed 's/^/  /' <<<"${left}" >&2
  exit 1
fi

echo "NOTE: Nothing left in Azure. Teardown complete."
echo "NOTE: Remove the offline 'Azure - Xubuntu 26.04' and 'Azure - Windows 2025'"
echo "      entries at https://remotedesktop.google.com/access"
