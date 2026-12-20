param(
    [int]$Port = 8765,
    [string]$TaskName = "RemoteMouseServer"
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$ServerScript = Join-Path $ScriptDir "server.py"

$Pythonw = (Get-Command pythonw -ErrorAction SilentlyContinue).Source
if (-not $Pythonw) {
    $Pythonw = (Get-Command python -ErrorAction Stop).Source
}

$Arguments = "`"$ServerScript`" --port $Port"
$Action = New-ScheduledTaskAction -Execute $Pythonw -Argument $Arguments -WorkingDirectory $ScriptDir
$Trigger = New-ScheduledTaskTrigger -AtLogOn -User $env:USERNAME
$Settings = New-ScheduledTaskSettingsSet `
    -AllowStartIfOnBatteries `
    -DontStopIfGoingOnBatteries `
    -StartWhenAvailable `
    -RestartCount 3 `
    -RestartInterval (New-TimeSpan -Minutes 1) `
    -ExecutionTimeLimit (New-TimeSpan -Days 0)

Register-ScheduledTask -TaskName $TaskName `
    -Action $Action `
    -Trigger $Trigger `
    -Settings $Settings `
    -Description "Tu dong chay RemoteMouse Server khi dang nhap Windows 11" `
    -Force | Out-Null

Write-Host "Da dang ky Task Scheduler '$TaskName' tu chay cung Windows 11." -ForegroundColor Green
Write-Host "  Lenh: $Pythonw $Arguments"
Write-Host "  Khoi chay ngay: Start-ScheduledTask -TaskName $TaskName"
Write-Host "  Dung server   : Stop-ScheduledTask -TaskName $TaskName"
