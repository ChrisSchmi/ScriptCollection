# Prompt: load immediately so it is there from the very first line
# https://www.hanselman.com/blog/my-ultimate-powershell-prompt-with-oh-my-posh-and-the-windows-terminal
# temporatily disabled because too many colors :-D
# oh-my-posh init pwsh | Invoke-Expression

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