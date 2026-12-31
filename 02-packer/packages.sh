#!/bin/bash
set -euo pipefail

# ==========================================================================================
# Base Package Installation
# ==========================================================================================
# Installs the utilities the other provisioning scripts and register-crd.sh use:
#   - jq / curl         : register-crd.sh reads the CRD PIN from Key Vault with them
#   - less / nano / vim : basic utilities
# ==========================================================================================

export DEBIAN_FRONTEND=noninteractive

# Don't race the image's own apt timers for the dpkg lock.
systemctl stop unattended-upgrades || true
systemctl stop apt-daily.service apt-daily-upgrade.service || true

apt-get update -y
apt-get upgrade -y
apt-get install -y less jq curl nano vim
