param(
    [int]$Port = 8765,
    [string]$TaskName = "RemoteMouseServer",
    [switch]$RemoveFirewall
)

$ErrorActionPreference = "SilentlyContinue"

Stop-ScheduledTask -TaskName $TaskName | Out-Null
Unregister-ScheduledTask -TaskName $TaskName -Confirm:$false | Out-Null
Write-Host "Da go bo Task Scheduler '$TaskName'." -ForegroundColor Green

if ($RemoveFirewall) {
    Remove-NetFirewallRule -DisplayName "RemoteMouse Server (TCP $Port)" | Out-Null
    Remove-NetFirewallRule -DisplayName "RemoteMouse mDNS (UDP 5353)" | Out-Null
    Write-Host "Da go bo rule Windows Firewall." -ForegroundColor Green
}
