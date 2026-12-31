$ErrorActionPreference = 'Stop'
$ProgressPreference   = 'SilentlyContinue'

# Windows Server 2025 + Chrome Remote Desktop bootstrap.
# Azure delivers this file as custom data (C:\AzureData\CustomData.bin) and
# the Custom Script Extension runs it once, as SYSTEM.
# - crduser already exists: Azure created it as the VM's admin account.
# - Installs the Chrome Remote Desktop host and Google Chrome.
# - Turns on CRD curtain mode and turns off the Ctrl+Alt+Del logon prompt,
#   which needs a reboot.
# - Reboots once; a one-time startup task then writes the ready marker that
#   register-crd.sh waits for, so registration never races the reboot.
#
# The host is NOT registered with Google here: that needs a one-time code
# from https://remotedesktop.google.com/headless, which register-crd.sh
# sends over Azure Run Command once this script has finished.

$Log = 'C:\ProgramData\bootstrap.log'
Start-Transcript -Path $Log -Append -Force

function Install-Msi([string]$Url, [string]$Name) {
    $msi = Join-Path $env:TEMP $Name
    Write-Output "Downloading $Url"
    Invoke-WebRequest -Uri $Url -OutFile $msi -UseBasicParsing
    Write-Output "Installing $Name"
    $p = Start-Process msiexec.exe -ArgumentList "/i `"$msi`" /qn /norestart" `
        -Wait -PassThru -NoNewWindow
    # 3010 = success, reboot required.
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) {
        throw "msiexec $Name failed with exit code $($p.ExitCode)"
    }
    Remove-Item $msi -Force
    Write-Output "$Name installed"
}

try {
    Write-Output "Starting bootstrap at $(Get-Date -Format o)"

    # --------------------------------------------------------------------------
    # No Ctrl+Alt+Del at the lock screen
    # --------------------------------------------------------------------------
    # Chrome Remote Desktop can't pass a real Ctrl+Alt+Del from the client
    # keyboard (only through its side-panel menu), so skip the prompt and go
    # straight to the password box. Lab convenience, not a hardening choice.
    # The logon screen reads this only when it starts, so it takes effect
    # after the reboot at the end of this script.
    #
    # SoftwareSASGeneration = 3 lets services (and apps) simulate
    # Ctrl+Alt+Del, so the CRD side-panel "Press Ctrl+Alt+Del" also works.
    $policy = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Policies\System'
    New-ItemProperty -Path $policy -Name 'DisableCAD' -Value 1 `
        -PropertyType DWord -Force | Out-Null
    New-ItemProperty -Path $policy -Name 'SoftwareSASGeneration' -Value 3 `
        -PropertyType DWord -Force | Out-Null
    Write-Output "Disabled the Ctrl+Alt+Del logon requirement"

    # --------------------------------------------------------------------------
    # Chrome Remote Desktop host and Google Chrome
    # --------------------------------------------------------------------------
    Install-Msi 'https://dl.google.com/edgedl/chrome-remote-desktop/chromeremotedesktophost.msi' `
        'chromeremotedesktophost.msi'
    Install-Msi 'https://dl.google.com/dl/chrome/install/googlechromestandaloneenterprise64.msi' `
        'googlechromestandaloneenterprise64.msi'

    # --------------------------------------------------------------------------
    # Chrome Remote Desktop curtain mode
    # --------------------------------------------------------------------------
    # CRD normally mirrors the VM's console, which is stuck at one small
    # resolution. In curtain mode CRD connects through a local RDP session
    # instead, so the desktop resizes to the browser window and the console
    # stays blank. CRD's curtain mode requires RDP enabled without Network
    # Level Authentication (Google's documented settings). crd-nsg has no
    # inbound rules, so 3389 is reachable only inside the VM.
    $crdPolicy = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
    New-Item -Path $crdPolicy -Force | Out-Null
    New-ItemProperty -Path $crdPolicy -Name 'RemoteAccessHostRequireCurtain' -Value 1 `
        -PropertyType DWord -Force | Out-Null

    $ts = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
    Set-ItemProperty -Path $ts -Name 'fDenyTSConnections' -Value 0
    Set-ItemProperty -Path "$ts\WinStations\RDP-Tcp" -Name 'UserAuthentication' -Value 0
    Set-ItemProperty -Path "$ts\WinStations\RDP-Tcp" -Name 'SecurityLayer' -Value 1
    Write-Output "Enabled Chrome Remote Desktop curtain mode"

    # --------------------------------------------------------------------------
    # Signal readiness to register-crd.sh after one reboot
    # --------------------------------------------------------------------------
    # A one-time startup task (SYSTEM) writes the marker on the next boot and
    # deletes itself. Single quotes keep $false literal for the task.
    $taskCmd = '-NoProfile -Command "New-Item -Path C:\ProgramData\crd -ItemType Directory -Force | Out-Null; ' +
               'Set-Content -Path C:\ProgramData\crd\ready.txt -Value (Get-Date -Format o); ' +
               'Unregister-ScheduledTask -TaskName crd-ready -Confirm:$false"'
    Register-ScheduledTask -TaskName 'crd-ready' `
        -Action (New-ScheduledTaskAction -Execute 'powershell.exe' -Argument $taskCmd) `
        -Trigger (New-ScheduledTaskTrigger -AtStartup) `
        -Principal (New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest) `
        -Force | Out-Null
    Write-Output "Registered one-time crd-ready startup task"

    # The delay lets the Custom Script Extension report success first.
    Write-Output "Rebooting in 60 seconds so the logon-screen settings take effect"
    shutdown /r /t 60 /c "Apply Chrome Remote Desktop logon settings" /f /d p:4:1
}
finally {
    Write-Output "Bootstrap finishing at $(Get-Date -Format o)"
    Stop-Transcript | Out-Null
}
