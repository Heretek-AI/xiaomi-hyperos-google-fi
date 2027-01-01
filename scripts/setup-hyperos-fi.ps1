<#
.SYNOPSIS
    Configure Xiaomi HyperOS (China ROM) for Google Fi via ADB.

.DESCRIPTION
    Applies HyperOS exemptions for Google Messages and Google Carrier Services,
    disables the unactivated Google Fi app (com.google.android.apps.tycho) so its
    CarrierMessagingService stops intercepting SMS/MMS, and verifies 5G/LTE data,
    IMS, APNs, and SIM defaults.

.PARAMETER Serial
    Optional ADB device serial (use when multiple Android devices are connected).

.PARAMETER VerifyOnly
    Run read-only diagnostic checks without modifying any device state.

.PARAMETER RestoreFiApp
    Re-enable com.google.android.apps.tycho (reverses pm disable-user).

.EXAMPLE
    .\scripts\setup-hyperos-fi.ps1
.EXAMPLE
    .\scripts\setup-hyperos-fi.ps1 -VerifyOnly
.EXAMPLE
    .\scripts\setup-hyperos-fi.ps1 -RestoreFiApp
#>
[CmdletBinding()]
param(
    [string]$Serial,
    [switch]$VerifyOnly,
    [switch]$RestoreFiApp
)

$ErrorActionPreference = 'Stop'

function Invoke-Adb {
    param([string[]]$Arguments)
    $fullArgs = @()
    if ($Serial) {
        $fullArgs += @('-s', $Serial)
    }
    $fullArgs += $Arguments
    & adb @fullArgs
}

# Verify adb is available and a device is connected
if (-not (Get-Command adb -ErrorAction SilentlyContinue)) {
    Write-Error "adb not found in PATH. Install Android Platform Tools first."
    exit 1
}

$devices = @(Invoke-Adb @('devices') | Select-String -Pattern '\tdevice$')
if ($devices.Count -eq 0) {
    Write-Error "No authorized ADB device detected. Enable USB debugging and accept the prompt on your phone."
    exit 1
}
if ($devices.Count -gt 1 -and -not $Serial) {
    Write-Error "Multiple ADB devices detected. Re-run with -Serial <device-id> (check 'adb devices')."
    exit 1
}

Write-Host "=== Device Info ===" -ForegroundColor Cyan
$model = (Invoke-Adb @('shell', 'getprop', 'ro.product.model')).Trim()
$osVer = (Invoke-Adb @('shell', 'getprop', 'ro.mi.os.version.name')).Trim()
$androidVer = (Invoke-Adb @('shell', 'getprop', 'ro.build.version.release')).Trim()
$simOps = (Invoke-Adb @('shell', 'getprop', 'gsm.operator.alpha')).Trim()
$netTypes = (Invoke-Adb @('shell', 'getprop', 'gsm.network.type')).Trim()
Write-Host "Model: $model | HyperOS: $osVer | Android: $androidVer"
Write-Host "Operators: $simOps | Network: $netTypes"

if ($RestoreFiApp) {
    Write-Host "`n=== Re-enabling Google Fi App ===" -ForegroundColor Yellow
    Invoke-Adb @('shell', 'pm', 'enable', 'com.google.android.apps.tycho')
    Write-Host "Done. com.google.android.apps.tycho is re-enabled." -ForegroundColor Green
    exit 0
}

if (-not $VerifyOnly) {
    Write-Host "`n=== Applying HyperOS Google Fi Configuration ===" -ForegroundColor Cyan

    # 1. Disable unactivated Google Fi app if installed (preserves APNs, stops CarrierMessagingService blocks)
    $tychoInstalled = Invoke-Adb @('shell', 'pm', 'list', 'packages', 'com.google.android.apps.tycho')
    if ($tychoInstalled -match 'package:com\.google\.android\.apps\.tycho') {
        Write-Host "[1/3] Disabling unactivated com.google.android.apps.tycho (reversible)..."
        Invoke-Adb @('shell', 'pm', 'disable-user', '--user', '0', 'com.google.android.apps.tycho')
    } else {
        Write-Host "[1/3] com.google.android.apps.tycho is not installed (skipping disable)."
    }

    # 2. Exempt Google Carrier Services if installed
    $imsInstalled = Invoke-Adb @('shell', 'pm', 'list', 'packages', 'com.google.android.ims')
    if ($imsInstalled -match 'package:com\.google\.android\.ims') {
        Write-Host "[2/3] Exempting Google Carrier Services (com.google.android.ims)..."
        Invoke-Adb @('shell', 'cmd', 'appops', 'set', 'com.google.android.ims', '10008', 'allow')
        Invoke-Adb @('shell', 'cmd', 'appops', 'set', 'com.google.android.ims', 'READ_DEVICE_IDENTIFIERS', 'allow')
        Invoke-Adb @('shell', 'dumpsys', 'deviceidle', 'whitelist', '+com.google.android.ims')
    } else {
        Write-Warning "[2/3] com.google.android.ims (Google Carrier Services) is not installed. Install it from the Play Store for best RCS/IMS support."
    }

    # 3. Exempt Google Messages if installed
    $msgInstalled = Invoke-Adb @('shell', 'pm', 'list', 'packages', 'com.google.android.apps.messaging')
    if ($msgInstalled -match 'package:com\.google\.android\.apps\.messaging') {
        Write-Host "[3/3] Exempting Google Messages (com.google.android.apps.messaging)..."
        Invoke-Adb @('shell', 'cmd', 'appops', 'set', 'com.google.android.apps.messaging', 'WRITE_SMS', 'allow')
        Invoke-Adb @('shell', 'cmd', 'appops', 'set', 'com.google.android.apps.messaging', '10008', 'allow')
        Invoke-Adb @('shell', 'cmd', 'appops', 'set', 'com.google.android.apps.messaging', '10021', 'allow')
        Invoke-Adb @('shell', 'dumpsys', 'deviceidle', 'whitelist', '+com.google.android.apps.messaging')
    } else {
        Write-Warning "[3/3] com.google.android.apps.messaging (Google Messages) is not installed."
    }
}

Write-Host "`n=== Verification ===" -ForegroundColor Cyan

Write-Host "`n-- Default SIM Subscriptions --"
Invoke-Adb @('shell', 'dumpsys', 'isub') | Select-String -Pattern 'defaultVoiceSubId|defaultDataSubId|activeDataSubId|defaultSmsSubId'

Write-Host "`n-- Default SMS App --"
Invoke-Adb @('shell', 'cmd', 'role', 'get-role-holders', 'android.app.role.SMS')

Write-Host "`n-- Google Fi APNs in Telephony DB --"
$apns = Invoke-Adb @('shell', 'content', 'query', '--uri', 'content://telephony/carriers', '--projection', 'name:apn:mmsc:mcc:mnc:type') | Select-String -Pattern 'h2g2|Google Fi - Tm' | Select-Object -First 6
if ($apns) {
    $apns
} else {
    Write-Warning "No h2g2 APNs found! Add them manually per docs/manual-apn-settings.md."
}

Write-Host "`n-- Active Cellular & IMS Networks --"
Invoke-Adb @('shell', 'dumpsys', 'connectivity') | Select-String -Pattern 'ni\{MOBILE\[.*extra: (h2g2|ims)\}'

Write-Host "`n-- Doze Whitelist (Google Messaging / IMS / GMS) --"
Invoke-Adb @('shell', 'dumpsys', 'deviceidle', 'whitelist') | Select-String -Pattern 'messaging|com\.google\.android\.ims|com\.google\.android\.gms'

Write-Host "`n-- Google Fi Running Services (should be empty when disabled) --"
$fiServices = Invoke-Adb @('shell', 'dumpsys', 'activity', 'services', 'com.google.android.apps.tycho') | Select-String -Pattern 'ServiceRecord'
if ($fiServices) {
    $fiServices
} else {
    Write-Host "None (clean — no unactivated CarrierMessagingService running)." -ForegroundColor Green
}
