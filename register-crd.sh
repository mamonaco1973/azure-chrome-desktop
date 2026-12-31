#!/bin/bash
# ==============================================================================
# register-crd.sh - Link the lab hosts to your Google account
# ------------------------------------------------------------------------------
# Chrome Remote Desktop registers a host with a one-time authorization code
# from https://remotedesktop.google.com/headless. The code:
#   - works for ONE host, so each host needs its own,
#   - expires within minutes, so it can't be supplied before the build,
#   - needs an interactive Google sign-in, so it can't be scripted.
#
# For each host this script:
#   1. waits until the VM is running and its first-boot setup has finished,
#   2. asks you to paste a code (or the whole command the page shows),
#   3. runs the host's registration command over Azure Run Command. The
#      host reads the PIN (crd-pin) from Key Vault with its managed identity.
#
# Nothing logs into the hosts: you open the page in YOUR browser, and the
# code reaches the host through Run Command.
#
# Usage:
#   ./register-crd.sh            # both hosts (Xubuntu, then Windows)
#   ./register-crd.sh linux      # just the Xubuntu host
#   ./register-crd.sh windows    # just the Windows host
#
# Re-running registers the host again; the old entry shows as offline in
# your device list until you delete it.
# ==============================================================================

set -euo pipefail
cd "$(dirname "$0")"

RG="crd-rg"
HEADLESS_URL="https://remotedesktop.google.com/headless"
REDIRECT_URL="https://remotedesktop.google.com/_/oauthredirect"
CRD_USER="crduser"

# Names shown in your Chrome Remote Desktop device list.
LINUX_CRD_NAME="Azure - Xubuntu 26.04"
WINDOWS_CRD_NAME="Azure - Windows 2025"

vault=$(terraform -chdir=01-network output -raw vault_name 2>/dev/null || true)
if [[ "${vault}" != crd-kv-* ]]; then
  echo "ERROR: No Key Vault in the 01-network state. Run ./apply.sh first."
  exit 1
fi


# ------------------------------------------------------------------------------
# Registration commands (run on the host by Run Command)
# ------------------------------------------------------------------------------
# __CODE__, __VAULT__, __REDIRECT__ and __NAME__ are substituted before
# sending. The code is validated to [A-Za-z0-9/_.-] first, so it can't break
# out of the quoting. Each script prints CRD-OK only if every step worked.
# ------------------------------------------------------------------------------

# Runs as root under RunShellScript. start-host refuses to configure a host
# for root, so it runs as the desktop user; it then enables the
# chrome-remote-desktop@<user> unit through passwordless sudo.
# Kept POSIX: Run Command may hand the script to sh.
read -r -d '' LINUX_REGISTER <<EOF || true
set -eu
token=\$(curl -sf -H Metadata:true \\
  'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://vault.azure.net' \\
  | jq -r .access_token)
pin=\$(curl -sf -H "Authorization: Bearer \$token" \\
  'https://__VAULT__.vault.azure.net/secrets/crd-pin?api-version=7.4' \\
  | jq -r .value | jq -r .pin)
case "\$pin" in
  ''|*[!0-9]*) echo 'Could not read crd-pin from Key Vault'; exit 1 ;;
esac
runuser -l ${CRD_USER} -c "DISPLAY= /opt/google/chrome-remote-desktop/start-host \\
  --code='__CODE__' --redirect-url='__REDIRECT__' --name='__NAME__' --pin='\$pin'"
systemctl is-active chrome-remote-desktop@${CRD_USER}
echo CRD-OK
EOF

# Runs as SYSTEM under RunPowerShellScript. The host binary has lived under
# both Program Files folders across releases, so search both.
read -r -d '' WINDOWS_REGISTER <<'EOF' || true
$ErrorActionPreference = 'Stop'
$token = (Invoke-RestMethod -Headers @{Metadata = 'true'} -Uri `
  'http://169.254.169.254/metadata/identity/oauth2/token?api-version=2018-02-01&resource=https://vault.azure.net').access_token
$secret = Invoke-RestMethod -Headers @{Authorization = "Bearer $token"} -Uri `
  'https://__VAULT__.vault.azure.net/secrets/crd-pin?api-version=7.4'
$pin = ($secret.value | ConvertFrom-Json).pin
if ($pin -notmatch '^[0-9]{6,}$') { throw 'Could not read crd-pin from Key Vault' }
$roots = @("$env:ProgramFiles\Google\Chrome Remote Desktop",
           "${env:ProgramFiles(x86)}\Google\Chrome Remote Desktop")
$exe = Get-ChildItem -Path $roots -Recurse -Filter remoting_start_host.exe `
  -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $exe) { throw 'remoting_start_host.exe not found' }
& $exe.FullName --code="__CODE__" --redirect-url="__REDIRECT__" `
  --name="__NAME__" --pin="$pin"
if ($LASTEXITCODE -ne 0) { throw "remoting_start_host.exe exited $LASTEXITCODE" }
Get-Service chromoting | Format-Table -AutoSize Name, Status
Write-Output 'CRD-OK'
EOF

LINUX_READY='test -f /var/lib/crd/ready && echo CRD-READY || echo WAITING'
WINDOWS_READY="if (Test-Path 'C:\\ProgramData\\crd\\ready.txt') { 'CRD-READY' } else { 'WAITING' }"


# ------------------------------------------------------------------------------
# Helpers
# ------------------------------------------------------------------------------

# run_cmd <vm> <command-id> <script> [timeout-seconds]
# Prints the script's stdout and stderr as Run Command reports them.
run_cmd() {
  local vm="$1" cmd_id="$2" script="$3" timeout="${4:-600}" file rc=0
  file=$(mktemp)
  printf '%s\n' "${script}" > "${file}"
  timeout "${timeout}" az vm run-command invoke -g "${RG}" -n "${vm}" \
    --command-id "${cmd_id}" --scripts @"${file}" \
    --query "value[].message" -o tsv 2>&1 || rc=$?
  rm -f "${file}"
  return "${rc}"
}

# wait_ready <label> <vm> <command-id> <ready-check>
# Waits for the VM to run, then for its first-boot setup's ready marker.
wait_ready() {
  local label="$1" vm="$2" cmd_id="$3" check="$4" state out

  printf "NOTE: Waiting for %s to finish its first-boot setup" "${label}"
  for _ in $(seq 1 60); do
    state=$(az vm get-instance-view -g "${RG}" -n "${vm}" \
      --query "instanceView.statuses[?starts_with(code,'PowerState/')].code | [0]" \
      -o tsv 2>/dev/null || true)
    if [ "${state}" = "PowerState/running" ]; then
      out=$(run_cmd "${vm}" "${cmd_id}" "${check}" 300 || true)
      if [[ "${out}" == *CRD-READY* ]]; then
        echo
        return 0
      fi
    fi
    printf "."
    sleep 20
  done
  echo
  echo "ERROR: ${label} did not finish its setup in time."
  return 1
}

# Accepts a bare code or any of the commands the headless page shows
# (Debian, Windows, Mac), and prints just the code.
extract_code() {
  local line="$1"
  if [[ "${line}" =~ --code=\"?([^\"[:space:]]+) ]]; then
    line="${BASH_REMATCH[1]}"
  fi
  line="${line//[[:space:]]/}"
  if [[ "${line}" =~ ^[A-Za-z0-9/_.-]{10,}$ ]]; then
    printf "%s" "${line}"
  fi
}

# register <label> <vm> <command-id> <ready-check> <script-template> <crd-name> <arg>
register() {
  local label="$1" vm="$2" cmd_id="$3" check="$4" template="$5"
  local crd_name="$6" arg="$7" line code script out

  if ! az vm show -g "${RG}" -n "${vm}" --query id -o tsv > /dev/null 2>&1; then
    echo "ERROR: No VM ${vm} in ${RG}. Run ./apply.sh first."
    return 1
  fi

  echo
  echo "============================================================"
  echo "${label} (${vm})"
  echo "============================================================"

  wait_ready "${label}" "${vm}" "${cmd_id}" "${check}"

  while true; do
    echo
    echo "In your browser, open: ${HEADLESS_URL}"
    echo "Sign in, click Begin > Next > Authorize, and copy the command shown"
    echo "(any OS tab) or just the code. It expires in a few minutes."
    # printf, not read -p: read only shows its prompt when stdin is a
    # terminal, and the prompt should show when a code is piped in too.
    printf "Paste for %s (Enter to skip): " "${label}"
    line=""
    read -r line || true
    [ -t 0 ] || echo
    if [ -z "${line}" ]; then
      echo "NOTE: Skipped ${label}. Run ./register-crd.sh ${arg} later."
      return 0
    fi

    code=$(extract_code "${line}")
    if [ -z "${code}" ]; then
      echo "ERROR: That doesn't look like a code or a start-host command. Try again."
      continue
    fi

    script="${template//__CODE__/${code}}"
    script="${script//__VAULT__/${vault}}"
    script="${script//__REDIRECT__/${REDIRECT_URL}}"
    script="${script//__NAME__/${crd_name}}"

    echo "NOTE: Registering ${label}..."
    out=$(run_cmd "${vm}" "${cmd_id}" "${script}" 300 || true)
    echo "${out}"
    if [[ "${out}" == *CRD-OK* ]]; then
      echo "NOTE: ${label} registered. It appears as '${crd_name}' at"
      echo "      https://remotedesktop.google.com/access"
      return 0
    fi
    echo "ERROR: Registration failed (output above). An expired or reused code"
    echo "       is the usual cause: get a fresh one and paste it."
  done
}


# ------------------------------------------------------------------------------
# Main
# ------------------------------------------------------------------------------

target="${1:-all}"

case "${target}" in
  linux|windows|all) ;;
  *) echo "Usage: $0 [linux|windows|all]"; exit 1 ;;
esac

if [ "${target}" = "linux" ] || [ "${target}" = "all" ]; then
  register "Xubuntu desktop" "crd-xubuntu" "RunShellScript" \
    "${LINUX_READY}" "${LINUX_REGISTER}" "${LINUX_CRD_NAME}" linux
fi

if [ "${target}" = "windows" ] || [ "${target}" = "all" ]; then
  register "Windows Server 2025" "crd-windows" "RunPowerShellScript" \
    "${WINDOWS_READY}" "${WINDOWS_REGISTER}" "${WINDOWS_CRD_NAME}" windows
fi

echo
echo "NOTE: Connect at https://remotedesktop.google.com/access with the PIN"
echo "      from ./validate.sh."
