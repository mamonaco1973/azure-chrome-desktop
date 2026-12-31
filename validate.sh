#!/bin/bash
# ==============================================================================
# validate.sh - print what you need to connect
# ------------------------------------------------------------------------------
# The two hosts, the Chrome Remote Desktop PIN and crduser's password (the
# same on both hosts), read from Key Vault, plus the command to reach either
# host without an open port.
# ==============================================================================

set -euo pipefail
cd "$(dirname "$0")"

RG="crd-rg"

vault=$(terraform -chdir=01-network output -raw vault_name 2>/dev/null || true)

# secret_field <secret-name> <field>
secret_field() {
  [ -n "${vault}" ] || return 0
  az keyvault secret show --vault-name "${vault}" --name "$1" \
    --query value -o tsv 2>/dev/null | jq -r ".$2" 2>/dev/null || true
}

# vm_state <vm-name>: "VM running", "VM deallocated" or empty
vm_state() {
  az vm get-instance-view -g "${RG}" -n "$1" \
    --query "instanceView.statuses[?starts_with(code,'PowerState/')].displayStatus | [0]" \
    -o tsv 2>/dev/null || true
}

or_missing() {
  if [ -z "$1" ]; then echo "NOT FOUND ($2)"; else echo "$1"; fi
}

print_kv() {
  printf "%-22s %s\n" "$1:" "$2"
}

pin=$(secret_field crd-pin pin)
password=$(secret_field crduser-credentials password)
xubuntu=$(vm_state crd-xubuntu)
windows=$(vm_state crd-windows)

echo "============================================================"
echo "BUILD VALIDATION RESULTS"
echo "============================================================"
echo
print_kv "Chrome Remote Desktop" "https://remotedesktop.google.com/access"
print_kv "PIN (both hosts)" "$(or_missing "${pin}" "secret crd-pin")"
print_kv "Sign-in (both hosts)" "crduser / $(or_missing "${password}" "secret crduser-credentials")"
echo
print_kv "Windows VM" "crd-windows: $(or_missing "${windows}" "crd-windows")"
print_kv "Xubuntu VM" "crd-xubuntu: $(or_missing "${xubuntu}" "crd-xubuntu")"
echo
echo "Run a command on a host (no open ports):"
echo "  az vm run-command invoke -g ${RG} -n crd-windows \\"
echo "    --command-id RunPowerShellScript --scripts 'hostname'"
echo "  az vm run-command invoke -g ${RG} -n crd-xubuntu \\"
echo "    --command-id RunShellScript --scripts 'hostname'"
echo
echo "Next: link the hosts to Google with ./register-crd.sh"
echo "============================================================"
