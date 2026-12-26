# Install-PowerShellSetup.ps1
# Installs everything needed for this PowerShell setup and writes the profile.
# Run with: powershell -ExecutionPolicy Bypass -File .\Install-PowerShellSetup.ps1

$ErrorActionPreference = 'Stop'

function Update-SessionPath {
    # Pick up PATH changes made by installers without restarting the terminal
    $env:Path = [Environment]::GetEnvironmentVariable('Path', 'Machine') + ';' +
                [Environment]::GetEnvironmentVariable('Path', 'User')
}

function Install-WingetPackage([string]$Id) {
    winget list --id $Id -e --accept-source-agreements | Out-Null
    if ($LASTEXITCODE -eq 0) {
        Write-Host "$Id is already installed."
        return
    }
    Write-Host "Installing $Id ..."
    winget install --id $Id -e --source winget --accept-source-agreements --accept-package-agreements
    if ($LASTEXITCODE -ne 0) { throw "Installation of $Id failed (exit code $LASTEXITCODE)." }
}

if (-not (Get-Command winget -ErrorAction SilentlyContinue)) {
    throw "winget not found. Install 'App Installer' from the Microsoft Store first."
}

# 1. Programs
Install-WingetPackage 'Microsoft.PowerShell'
Install-WingetPackage 'Microsoft.WindowsTerminal'
Install-WingetPackage 'Git.Git'
Install-WingetPackage 'JanDeDobbeleer.OhMyPosh'
Update-SessionPath

# Continue in PowerShell 7 so that modules and $PROFILE use the right paths
if ($PSVersionTable.PSVersion.Major -lt 7) {
    pwsh -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath
    exit $LASTEXITCODE
}

# 2. Modules
foreach ($module in 'Terminal-Icons', 'posh-git') {
    if (Get-Module -ListAvailable -Name $module) {
        Write-Host "Module $module is already installed."
    } else {
        Write-Host "Installing module $module ..."
        Install-PSResource -Name $module -Scope CurrentUser -TrustRepository
    }
}

# 3. Font (CaskaydiaCove Nerd Font is the patched Cascadia Code)
Write-Host 'Installing CaskaydiaCove Nerd Font ...'
oh-my-posh font install CascadiaCode
if ($LASTEXITCODE -ne 0) { Write-Warning 'Font installation failed. Run: oh-my-posh font install CascadiaCode' }

# 4. Profile (an existing one is backed up first)
$profileContent = @'
# Prompt: load immediately so it is there from the very first line
# https://www.hanselman.com/blog/my-ultimate-powershell-prompt-with-oh-my-posh-and-the-windows-terminal
oh-my-posh init pwsh | Invoke-Expression

# PSReadLine (loaded automatically by PowerShell)
# https://www.hanselman.com/blog/adding-predictive-intellisense-to-my-windows-terminal-powershell-prompt-with-psreadline
Set-PSReadLineOption -EditMode Windows
Set-PSReadLineOption -PredictionSource History
Set-PSReadLineOption -PredictionViewStyle ListView

# Load modules only once the shell is idle for the first time
# Terminal-Icons and posh-git (posh-git only if Git is available)
$null = Register-EngineEvent -SourceIdentifier PowerShell.OnIdle -MaxTriggerCount 1 -Action {
    Import-Module Terminal-Icons -Global
    if (Get-Command git -ErrorAction Ignore) {
        Import-Module posh-git -Global
    }
}
'@

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
New-Item -ItemType Directory -Path (Split-Path $PROFILE) -Force | Out-Null
if (Test-Path $PROFILE) {
    Copy-Item $PROFILE "$PROFILE.$stamp.bak"
    Write-Host "Old profile saved as $PROFILE.$stamp.bak"
}
Set-Content -Path $PROFILE -Value $profileContent -Encoding utf8

# 5. Set the font in Windows Terminal (note: comments in settings.json are lost, a backup is kept)
$settingsPath = "$env:LOCALAPPDATA\Packages\Microsoft.WindowsTerminal_8wekyb3d8bbwe\LocalState\settings.json"
if (Test-Path $settingsPath) {
    Copy-Item $settingsPath "$settingsPath.$stamp.bak"
    $settings = Get-Content $settingsPath -Raw | ConvertFrom-Json -AsHashtable
    if ($settings['profiles'] -isnot [System.Collections.IDictionary]) {
        Write-Warning 'Unexpected settings format. Please set the font manually.'
    } else {
        if (-not $settings['profiles']['defaults']) { $settings['profiles']['defaults'] = @{} }
        if (-not $settings['profiles']['defaults']['font']) { $settings['profiles']['defaults']['font'] = @{} }
        $settings['profiles']['defaults']['font']['face'] = 'CaskaydiaCove Nerd Font'
        $settings | ConvertTo-Json -Depth 32 | Set-Content $settingsPath -Encoding utf8
        Write-Host 'Windows Terminal font set.'
    }
} else {
    Write-Warning "Windows Terminal settings not found. Start it once, then set the font to 'CaskaydiaCove Nerd Font'."
}

Write-Host "`nDone. Close all terminal windows and open a new one." -ForegroundColor Green