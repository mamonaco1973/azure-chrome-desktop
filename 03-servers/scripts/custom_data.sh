#!/bin/bash
set -euo pipefail

# Xubuntu + Chrome Remote Desktop first boot (custom data, runs as root).
# Azure has already created crduser, the VM's admin account, from /etc/skel.
# - Gives crduser passwordless sudo: CRD's start-host enables its systemd unit
#   with "sudo -k -- systemctl ...", and register-crd.sh runs it unattended.
# - Turns off SSH password login (no port is open anyway).
# - Writes the ready marker register-crd.sh waits for.
#
# The host is NOT registered with Google here: that needs a one-time code
# from https://remotedesktop.google.com/headless, which register-crd.sh
# sends over Azure Run Command.

LOG=/root/custom_data.log
exec > >(tee -a "$LOG") 2>&1
echo "custom-data start: $(date -Is)"

echo "crduser ALL=(ALL) NOPASSWD:ALL" > /etc/sudoers.d/10-crd-user
chmod 440 /etc/sudoers.d/10-crd-user

# sshd keeps the first value it reads; 00- sorts before cloud-init's 50-.
echo "PasswordAuthentication no" > /etc/ssh/sshd_config.d/00-no-password.conf
systemctl reload ssh || true

mkdir -p /var/lib/crd
date -Is > /var/lib/crd/ready
echo "custom-data complete: $(date -Is)"
