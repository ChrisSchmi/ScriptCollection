#Requires -RunAsAdministrator
<#
    Initial setup after a fresh Windows installation.
    Usage (elevated PowerShell):
      powershell -ExecutionPolicy Bypass -File .\Initial-Setup.ps1
      powershell -ExecutionPolicy Bypass -File .\Initial-Setup.ps1 -AdminUser "PCNAME\OtherAdmin"
#>
param(
    # Optional: additional account that may connect via Remote Desktop
    [string]$AdminUser
)

$ErrorActionPreference = 'Stop'
$failed = @()

function Write-Ok([string]$Text) {
    # Built from the code point so the script file stays pure ASCII
    Write-Host "  $([char]0x221A) $Text" -ForegroundColor Green
}

function Invoke-Step([string]$Name, [scriptblock]$Action) {
    Write-Host "`n=== $Name ===" -ForegroundColor Cyan
    try { & $Action }
    catch {
        Write-Warning "$Name failed: $($_.Exception.Message)"
        $script:failed += $Name
    }
}

function Install-WingetPackage([string]$Name, [string]$Id, [string]$Source = 'winget') {
    winget list --id $Id -e --accept-source-agreements | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Ok "$Name is already installed."
        return
    }
    winget install --id $Id -e --source $Source --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) { throw "winget exit code $LASTEXITCODE for $Id" }
    Write-Ok "$Name has been installed."
}

# ---------------------------------------------------------------
Invoke-Step 'Microsoft Defender' {
    $service = Get-Service -Name WinDefend -ErrorAction SilentlyContinue
    if (-not $service -or $service.Status -ne 'Running') {
        Write-Warning 'Defender service is not running (normal in Windows Sandbox or with third-party antivirus). Skipped.'
        return
    }
    Set-Service -Name wuauserv -StartupType Manual
    Set-MpPreference -DisableRealtimeMonitoring $false `
                     -DisableBehaviorMonitoring $false `
                     -DisableIOAVProtection $false `
                     -SignatureScheduleDay Everyday `
                     -SignatureUpdateInterval 4 `
                     -CheckForSignaturesBeforeRunningScan $true `
                     -ErrorAction Stop
    Update-MpSignature -ErrorAction Stop
    $status = Get-MpComputerStatus
    if (-not $status.RealTimeProtectionEnabled) {
        throw 'Real-time protection is still off (third-party antivirus or policy?).'
    }
    Write-Ok "Defender active, signatures from $($status.AntivirusSignatureLastUpdated)."
}

# ---------------------------------------------------------------
Invoke-Step 'winget' {
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        # Fresh installations and Windows Sandbox: bootstrap winget with Microsoft's module
        [Net.ServicePointManager]::SecurityProtocol = [Net.ServicePointManager]::SecurityProtocol -bor [Net.SecurityProtocolType]::Tls12
        $ProgressPreference = 'SilentlyContinue'
        Install-PackageProvider -Name NuGet -Force | Out-Null
        Install-Module -Name Microsoft.WinGet.Client -Repository PSGallery -Force
        Repair-WinGetPackageManager -AllUsers
    }
    if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
        throw "winget missing. Update 'App Installer' in the Microsoft Store and run the script again."
    }
    Write-Ok "winget $(winget --version) is available."
}

Invoke-Step 'Google Chrome'    { Install-WingetPackage 'Google Chrome' 'Google.Chrome' }
Invoke-Step 'PowerShell 7'     { Install-WingetPackage 'PowerShell 7' 'Microsoft.PowerShell' }
Invoke-Step 'Windows Terminal' { Install-WingetPackage 'Windows Terminal' 'Microsoft.WindowsTerminal' }
Invoke-Step 'PowerToys'        { Install-WingetPackage 'PowerToys' 'Microsoft.PowerToys' }
Invoke-Step 'Paint.NET'        { Install-WingetPackage 'Paint.NET' 'dotPDN.PaintDotNet' }

Invoke-Step 'Quick Assist' {
    if (Get-AppxPackage -Name MicrosoftCorporationII.QuickAssist) {
        Write-Ok 'Quick Assist is already installed.'
    } else {
        Install-WingetPackage 'Quick Assist' '9P7BP5VNWKX5' 'msstore'
    }
}

# ---------------------------------------------------------------
Invoke-Step 'Remote Desktop' {
    $edition = (Get-ItemProperty 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion').EditionID
    if ($edition -like 'Core*') {
        throw 'Windows Home cannot accept Remote Desktop connections (Pro or higher required).'
    }

    $ts = 'HKLM:\SYSTEM\CurrentControlSet\Control\Terminal Server'
    Set-ItemProperty -Path $ts -Name fDenyTSConnections -Value 0
    # Require Network Level Authentication
    Set-ItemProperty -Path "$ts\WinStations\RDP-Tcp" -Name UserAuthentication -Value 1

    # Language independent firewall group "Remote Desktop", not opened for public networks
    Set-NetFirewallRule -Group '@FirewallAPI.dll,-28752' -Enabled True -Profile Domain, Private

    # Signed-in user (may differ from the account used for elevation)
    $currentUser = (Get-CimInstance Win32_ComputerSystem).UserName
    if (-not $currentUser) { $currentUser = [Security.Principal.WindowsIdentity]::GetCurrent().Name }

    # Members of the Administrators group are allowed to connect by default.
    # S-1-5-32-555 = "Remote Desktop Users" (independent of the Windows language)
    foreach ($user in @($currentUser, $AdminUser) | Where-Object { $_ } | Select-Object -Unique) {
        try {
            Add-LocalGroupMember -SID 'S-1-5-32-555' -Member $user
            Write-Ok "$user added to Remote Desktop Users."
        } catch {
            if ($_.FullyQualifiedErrorId -like 'MemberExists*') {
                Write-Ok "$user is already a member of Remote Desktop Users."
            } else { throw }
        }
    }
    Write-Ok "Remote Desktop enabled. Connect to: $env:COMPUTERNAME"
}

# ---------------------------------------------------------------
if ($failed.Count) {
    Write-Host "`nFinished with errors in: $($failed -join ', ')" -ForegroundColor Yellow
    exit 1
}
Write-Host "`nSetup completed. A restart is recommended." -ForegroundColor Green