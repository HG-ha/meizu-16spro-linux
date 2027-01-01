param(
    [string]$BootImg = "$PSScriptRoot\..\out\boot-meizu-m1973-linux.img",
    [string]$Fastboot = "fastboot"
)
$ErrorActionPreference = "Stop"

Write-Host "=== Meizu 16s Pro (m1973) Mainline Linux 7.4 Installer ===" -ForegroundColor Cyan
if (-not (Test-Path $BootImg)) {
    throw "Boot image not found: $BootImg"
}

$bytes = [System.IO.File]::ReadAllBytes($BootImg)
if ($bytes.Length -lt 4096 -or $bytes.Length -gt 67108864) {
    throw "Invalid image size: $($bytes.Length) bytes (must be <= 64 MiB)"
}
$magic = [System.Text.Encoding]::ASCII.GetString($bytes, 0, 8)
if ($magic -ne "ANDROID!") {
    throw "Invalid boot image magic: '$magic' (expected 'ANDROID!')"
}
$sha = (Get-FileHash -Algorithm SHA256 $BootImg).Hash.ToLower()
Write-Host "[OK] Image validated: $($bytes.Length) bytes, SHA-256=$sha" -ForegroundColor Green

Write-Host "[1/3] Checking Fastboot device..."
$devs = & $Fastboot devices
if (-not $devs) {
    throw "No Fastboot device detected. Power off, hold Volume Down + Power to enter Fastboot, then re-run."
}
Write-Host $devs

$prod = (& $Fastboot getvar product 2>&1) -join " "
Write-Host "[info] $prod"
$unlocked = (& $Fastboot getvar unlocked 2>&1) -join " "
Write-Host "[info] $unlocked"
if ($unlocked -match "unlocked:\s*no") {
    throw "Bootloader is LOCKED. This installer does not bypass bootloader locks; unlock the device before continuing."
}

Write-Host "[2/3] Flashing mainline kernel to recovery partition..."
& $Fastboot flash recovery $BootImg
if ($LASTEXITCODE -ne 0) {
    throw "fastboot flash recovery failed"
}

Write-Host ""
Write-Host "[3/3] DONE!" -ForegroundColor Green
Write-Host "Next step (Meizu ABL ignores 'fastboot reboot recovery'):" -ForegroundColor Yellow
Write-Host "  1. Hold Volume Up FIRST."
Write-Host "  2. Hold Power until the phone vibrates/reboots, then release Power."
Write-Host "  3. Keep holding Volume Up until penguins / Linux logs appear."
Write-Host "Tip: If you have Root on Flyme, install LinuxBoot.apk to prevent Flyme flash_recovery from restoring stock recovery."
