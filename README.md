# Chrome Remote Desktop on Azure: Windows Server 2025 + Xubuntu

Two cloud desktops you reach from any browser with **Chrome Remote Desktop**
(CRD): a **Windows Server 2025** VM and an **Xubuntu** (Xfce) desktop on
**Ubuntu 26.04 LTS**. Neither VM accepts a single inbound connection. Each
host connects out to Google, and your browser meets it there with a PIN.

This is the Azure port of
[aws-chrome-desktop](https://github.com/mamonaco1973/aws-chrome-desktop).
The goal is as few manual steps as possible. `./apply.sh` builds everything.
The only manual part is pasting one Google code per host, because CRD
deliberately won't let a script do that. No Active Directory is involved;
each host has one local account.

| Piece | Where | Role |
|---|---|---|
| **Xubuntu desktop** | `crd-subnet` | Packer-built image (Xfce, CRD host, Chrome); no inbound ports |
| **Windows Server 2025** | `crd-subnet` | CRD host (curtain mode) and Chrome installed at first boot; no inbound ports |
| **Key Vault** | `crd-rg` | crduser's password (the same on both hosts) and the CRD PIN |
| **Managed identity** | `crd-rg` | `crd-hosts`: lets both VMs read the PIN, nothing else |
| **Azure Run Command** | Azure | carries each one-time code to its host |
| **Chrome Remote Desktop** | Google | sign-in, device list, session relay |

## Architecture

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="architecture-dark.svg">
  <img alt="Packer builds a Chrome Desktop image (Xfce, Chrome and the Chrome Remote Desktop host) from Canonical's Ubuntu 26.04 LTS image, and the Xubuntu desktop VM is created from it. A Windows Server 2025 VM runs beside it. Both make outbound HTTPS connections to Google's Chrome Remote Desktop service, where your browser gets a one-time code and later connects with the PIN. register-crd.sh on your workstation sends each code to its host through Azure Run Command, which runs start-host on Xubuntu and remoting_start_host on Windows; each host reads the CRD PIN from Key Vault with its managed identity. Neither host accepts inbound connections." src="architecture-light.svg">
</picture>

Regenerate with `python3 make_diagram.py`.

- **`01-network/`**: the resource group `crd-rg`, the VNet (`crd-vnet`,
  10.0.0.0/24) with one subnet and `crd-nsg`, the Key Vault with the
  `crduser-credentials` and `crd-pin` secrets, and the `crd-hosts` identity.
- **`02-packer/`**: builds a deliberately light Xubuntu image from Canonical's
  Ubuntu 26.04 image: `xubuntu-desktop-minimal`, the CRD host (`crd.sh`) and
  Google Chrome. It's a CRD demo, not a development machine.
- **`03-servers/`**: the two VMs, their public IPs (outbound only) and the
  Windows bootstrap.
- **`register-crd.sh`**: links each host to your Google account.

## Why one manual step remains

A CRD host joins your account with a one-time code from
[remotedesktop.google.com/headless](https://remotedesktop.google.com/headless).
The code:

- **works for one host**, so two hosts need two codes,
- **expires within minutes**, so it can't be supplied before a 30-minute build,
- **needs an interactive Google sign-in**, so a script can't fetch it without
  storing your Google credentials.

Everything around it is scripted. You get the code in **your own** browser,
and `register-crd.sh` runs the host's registration command through Azure Run
Command. You never log into either host to set it up.

## Deploy

```bash
git clone https://github.com/mamonaco1973/azure-chrome-desktop.git
cd azure-chrome-desktop
./apply.sh         # 1: network + Key Vault  2: image (Packer)  3: VMs  then validate.sh
./register-crd.sh  # link both hosts to your Google account
```

`apply.sh` builds everything and ends with `validate.sh`. Registration is a
separate step: run `./register-crd.sh` from an interactive terminal once the
build is done. For each host it:

1. waits for the VM to finish its first-boot setup. Windows takes the
   longest: it installs the CRD host and Chrome, then reboots once.
2. prompts:

   ```
   In your browser, open: https://remotedesktop.google.com/headless
   Sign in, click Begin > Next > Authorize, and copy the command shown
   (any OS tab) or just the code. It expires in a few minutes.
   Paste for Xubuntu desktop (Enter to skip):
   ```

   Paste the whole command or just the `4/0A...` code. The script extracts
   the code.
3. runs the registration on the host. The host reads the PIN from Key Vault
   with its managed identity. If a code has expired, the script asks for a
   fresh one.

`validate.sh` (run at the end of `apply.sh`, or any time) prints the PIN
and logins:

```
============================================================
BUILD VALIDATION RESULTS
============================================================

Chrome Remote Desktop: https://remotedesktop.google.com/access
PIN (both hosts):      482915
Sign-in (both hosts):  crduser / orange-481920

Windows VM:            crd-windows: VM running
Xubuntu VM:            crd-xubuntu: VM running

Run a command on a host (no open ports):
  az vm run-command invoke -g crd-rg -n crd-windows \
    --command-id RunPowerShellScript --scripts 'hostname'
  az vm run-command invoke -g crd-rg -n crd-xubuntu \
    --command-id RunShellScript --scripts 'hostname'

Next: link the hosts to Google with ./register-crd.sh
============================================================
```

Run `./register-crd.sh` again if you skipped a host or to register again.
Use `./register-crd.sh linux` or `./register-crd.sh windows` for one host.

## Connect

1. Open [remotedesktop.google.com/access](https://remotedesktop.google.com/access),
   signed in to the same Google account. **Azure - Xubuntu 26.04** and
   **Azure - Windows 2025** are listed as online.
2. **Xubuntu:** enter the PIN. CRD starts an Xfce session as crduser; there is
   no second login.
3. **Windows:** enter the PIN, then sign in as `crduser` at the RDP-style
   sign-in. CRD runs in curtain mode (below), so the desktop resizes to your
   browser window.

## How it works

- **crduser is the admin account.** Terraform reads crduser's password from
  Key Vault and makes it the admin password of both VMs, so Azure creates the
  account. On Xubuntu the home directory comes from `/etc/skel`, which the
  image prepared: `.chrome-remote-desktop-session` starts Xfce through
  `/etc/X11/Xsession`.
- **Xubuntu first boot.** custom data gives crduser passwordless sudo, turns
  off SSH password login and writes a ready marker. Registration runs
  `start-host` as crduser, and `start-host` enables
  `chrome-remote-desktop@crduser` with `sudo -k`, which is why the sudo must
  be passwordless.
- **Windows first boot.** Azure stores custom data on Windows
  (`C:\AzureData\CustomData.bin`) but never runs it, so the Custom Script
  Extension runs it as `bootstrap.ps1`. It installs the CRD host and Chrome
  MSIs, turns on curtain mode, turns off the Ctrl+Alt+Del prompt
  (`DisableCAD`, plus `SoftwareSASGeneration` for the CRD menu) and reboots
  once so the logon settings apply. A one-time startup task then writes the
  ready marker. Registration runs `remoting_start_host.exe` as SYSTEM, which
  configures the `chromoting` service.
- **Windows curtain mode.** CRD normally mirrors the VM's console, which is
  stuck at one small resolution. `RemoteAccessHostRequireCurtain` makes CRD
  connect through a local RDP session instead: any resolution, and the
  console stays blank. Google's curtain-mode setup needs RDP without Network
  Level Authentication, so NLA is off.
- **The PIN.** Each host reads `crd-pin` at registration with the `crd-hosts`
  managed identity (Key Vault Secrets User), through the instance metadata
  endpoint and the Key Vault REST API, so neither host needs the Azure CLI.
  The identity is created in `01-network`, before the Packer build, so its
  role assignment has long propagated when the hosts first use it.
- **One login for both hosts:** `crduser` with a `<word>-<6 digits>` password.
  The PIN is 6 digits, because CRD PINs are digits only.

## Network security

```
internet ──✗──▶ either VM                 (crd-nsg: Azure's default deny)
both VMs ─443 out─▶ Google (CRD), Azure (Key Vault, packages)
```

`crd-nsg` has no rules of its own, so Azure's defaults apply: nothing from the
internet gets in. Each VM has a Standard public IP only for its outbound
traffic (cheaper than a NAT gateway). Everything the lab uses starts from the
VM: CRD's connection to Google, the Azure agent that carries Run Command,
and Key Vault. On Windows, curtain mode's RDP session stays inside the VM.
The only port opened at any point is SSH to Packer's temporary build VM, in
its own temporary resource group, for the length of the image build.

There is no XRDP in this version: with no Bastion and no inbound port, no
RDP client could reach it.

## Cost

About **$0.24/hour** while it runs, in Central US
([Azure Retail Prices](https://prices.azure.com/api/retail/prices), December
2026):

| Item | $/hour |
|---|---|
| Windows VM, Standard_B2ms (license included) | 0.108 |
| Xubuntu VM, Standard_B2ms | 0.100 |
| OS disks, StandardSSD E10 + E6 | ~0.020 |
| Two Standard public IPs | 0.010 |
| Packer image, Key Vault | <0.005 |

The Packer build VM (Standard_D4s_v3) runs for about 20 minutes during
`apply.sh` and is deleted with its resource group.

## Prerequisites

* [An Azure subscription](https://azure.microsoft.com/free/) and a service
  principal in `ARM_CLIENT_ID`, `ARM_CLIENT_SECRET`, `ARM_SUBSCRIPTION_ID`,
  `ARM_TENANT_ID`
* [Install the Azure CLI](https://learn.microsoft.com/cli/azure/install-azure-cli)
* [Install Terraform](https://developer.hashicorp.com/terraform/install)
* [Install Packer](https://developer.hashicorp.com/packer/install)
* [Install jq](https://jqlang.github.io/jq/download/)
* A Google account for Chrome Remote Desktop

If this is your first time watching our content, we recommend starting with
this video: [Azure + Terraform: Easy Setup](https://youtu.be/j4aRjgH5H8Q).

## Troubleshooting

| Symptom | Fix |
|---|---|
| `register-crd.sh` waits a long time on Windows | Expected: Windows installs two MSIs and reboots first. Check `C:\ProgramData\bootstrap.log` with `az vm run-command invoke -g crd-rg -n crd-windows --command-id RunPowerShellScript --scripts 'Get-Content C:\ProgramData\bootstrap.log -Tail 30'`. |
| Registration fails with an OAuth or invalid-grant error | The code expired or was already used. Paste a fresh one; the script asks again. |
| `Could not read crd-pin from Key Vault` | The `crd-hosts` role assignment hasn't reached Key Vault yet, or the identity isn't attached. Wait a minute and paste a fresh code. |
| The host shows **offline** after registering | Xubuntu: `systemctl status chrome-remote-desktop@crduser`. Windows: `Get-Service chromoting`. Run either through Run Command. |
| A Run Command call fails with a conflict | Run Command runs one script per VM at a time. Wait for the earlier one to finish. |
| First-boot setup failed | Xubuntu: `/root/custom_data.log`. Windows: `C:\ProgramData\bootstrap.log`. |
| Key Vault apply times out ("waiting for Key Vault ... to become available") | The vault usually exists anyway. `terraform -chdir=01-network untaint azurerm_key_vault.crd`, then run `./apply.sh` again. |

## Teardown

```bash
./destroy.sh       # destroys the VMs, deletes the Packer images, destroys the network and Key Vault
```

`destroy.sh` then asks Azure whether anything tagged `lab=azure-chrome-desktop`
(or the purged vault) is left.

The hosts stay in your CRD device list as offline. Delete **Azure - Xubuntu
26.04** and **Azure - Windows 2025** at
[remotedesktop.google.com/access](https://remotedesktop.google.com/access).
There is no supported way to script this, so it stays manual.

## Notes

- **Lab only.** Windows RDP runs without NLA (curtain mode needs it),
  reachable only inside the VM, and crduser is an administrator on both
  hosts.
- One PIN serves both hosts. Running `./register-crd.sh` again re-registers a
  host with the current `crd-pin`.
