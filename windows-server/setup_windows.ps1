param(
    [int]$Port = 8765,
    [switch]$SkipAutostart,
    [switch]$SkipFirewall
)

$ErrorActionPreference = "Stop"
$ScriptDir = Split-Path -Parent $MyInvocation.MyCommand.Path
Set-Location $ScriptDir

Write-Host "=== Thiet lap RemoteMouse Windows 11 Server ===" -ForegroundColor Cyan

# 1. Kiem tra Python
$PythonCmd = Get-Command python -ErrorAction SilentlyContinue
if (-not $PythonCmd) {
    Write-Error "Khong tim thay Python. Vui long cai Python 3.10+ tu https://www.python.org/downloads/ (nho tick 'Add Python to PATH')."
}
Write-Host "[1/4] Da tim thay Python: $($PythonCmd.Source)" -ForegroundColor Green

# 2. Cai thu vien can thiet
Write-Host "[2/4] Dang cai dat cac thu vien trong requirements.txt..." -ForegroundColor Yellow
python -m pip install --upgrade pip
python -m pip install -r (Join-Path $ScriptDir "requirements.txt")

# 3. Khoi tao config.json + Token bao mat
Write-Host "[3/4] Dang tao config.json va ma Token bao mat..." -ForegroundColor Yellow
python (Join-Path $ScriptDir "server.py") --port $Port --show-token

# 4. Mo cong Windows Firewall (can quyen Administrator)
if (-not $SkipFirewall) {
    $IsAdmin = ([Security.Principal.WindowsPrincipal] [Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
    if ($IsAdmin) {
        Write-Host "[4/4] Dang cau hinh Windows Firewall cho cong TCP $Port va UDP 5353 (mDNS)..." -ForegroundColor Yellow
        Remove-NetFirewallRule -DisplayName "RemoteMouse Server (TCP $Port)" -ErrorAction SilentlyContinue | Out-Null
        New-NetFirewallRule -DisplayName "RemoteMouse Server (TCP $Port)" `
            -Direction Inbound -Action Allow -Protocol TCP -LocalPort $Port `
            -Profile Private,Domain,Public | Out-Null
        Remove-NetFirewallRule -DisplayName "RemoteMouse mDNS (UDP 5353)" -ErrorAction SilentlyContinue | Out-Null
        New-NetFirewallRule -DisplayName "RemoteMouse mDNS (UDP 5353)" `
            -Direction Inbound -Action Allow -Protocol UDP -LocalPort 5353 `
            -Profile Private | Out-Null
        Write-Host "Da mo Windows Firewall thanh cong." -ForegroundColor Green
    } else {
        Write-Host "[4/4] Bo qua mo Firewall (khong chay bang quyen Administrator)." -ForegroundColor DarkYellow
        Write-Host "      Hay chay PowerShell (Run as Administrator) neu iPhone khong ket noi duoc." -ForegroundColor DarkYellow
    }
}

# 5. Dang ky tu chay cung Windows
if (-not $SkipAutostart) {
    & (Join-Path $ScriptDir "install_autostart.ps1") -Port $Port
}

Write-Host ""
Write-Host "Hoan tat! Ban co the chay ngay bang file run_server.bat hoac khoi dong lai Windows." -ForegroundColor Cyan
