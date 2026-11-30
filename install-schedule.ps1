# Registers a Windows scheduled task that runs collect.ps1 every day.
# Usage: powershell -ExecutionPolicy Bypass -File install-schedule.ps1 [-Time 10:00]
# Remove: Unregister-ScheduledTask -TaskName BestsellerCollector -Confirm:$false
param([string]$Time = '10:00')

$Root   = Split-Path -Parent $MyInvocation.MyCommand.Path
$Script = Join-Path $Root 'collect.ps1'

$action   = New-ScheduledTaskAction -Execute 'powershell.exe' `
            -Argument "-NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File `"$Script`"" `
            -WorkingDirectory $Root
$trigger  = New-ScheduledTaskTrigger -Daily -At $Time
# StartWhenAvailable: if the PC was off at the scheduled time, run as soon as it is on.
$settings = New-ScheduledTaskSettingsSet -StartWhenAvailable -RestartCount 2 `
            -RestartInterval (New-TimeSpan -Minutes 15) -ExecutionTimeLimit (New-TimeSpan -Minutes 20)

Register-ScheduledTask -TaskName 'BestsellerCollector' -Action $action -Trigger $trigger `
    -Settings $settings -Description 'Daily Kyobo/Yes24/Aladin bestseller collection' -Force | Out-Null
Write-Host "Registered 'BestsellerCollector' (daily at $Time) -> $Script"
