#Requires -Version 5.1
<#
.SYNOPSIS
  Foolproof Guided Installer for Arch Linux ARM (Mainline) on Xiaomi Poco F1 (beryllium) — Windows 10/11
.DESCRIPTION
  Automatically downloads official Google Android platform-tools (adb/fastboot) and verified
  GitHub Release files for bashar5764/Test, checks device codename == beryllium and unlocked
  bootloader, guides microSD flashing, supports zero-risk test booting, and flashes recovery safely.
  NEVER modifies Android's boot, system, vendor, or userdata partitions.
#>

param(
  [ValidateSet("interactive", "full", "test-boot", "recovery-only", "restore")]
  [string]$Mode = "interactive",
  [ValidateSet("", "tianma", "ebbg")]
  [string]$Panel = "",
  [string]$RestoreImage = "",
  [string]$Repo = "bashar5764/Test",
  [string]$Ui = "phosh"
)

$ErrorActionPreference = "Stop"
[Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12

$ReleaseBaseUrl = "https://github.com/$Repo/releases/latest/download"
$CacheDir       = Join-Path $env:LOCALAPPDATA "BerylliumArchInstaller"
$ToolsDir       = Join-Path $CacheDir "platform-tools"
$DownloadDir    = Join-Path $CacheDir "downloads"
$RepoRoot       = Split-Path -Parent $PSScriptRoot
$LocalRelDir    = Join-Path $RepoRoot "out\release"

New-Item -ItemType Directory -Force -Path $CacheDir, $DownloadDir | Out-Null

function Write-Info($Msg)  { Write-Host "`n[INFO] $Msg" -ForegroundColor Green }
function Write-Warn($Msg)  { Write-Host "`n[WARN] $Msg" -ForegroundColor Yellow }
function Write-Err($Msg)   { Write-Host "`n[ERROR] $Msg" -ForegroundColor Red }

function Ensure-PlatformTools {
  $fastboot = Join-Path $ToolsDir "fastboot.exe"
  $adb      = Join-Path $ToolsDir "adb.exe"
  if ((Test-Path $fastboot) -and (Test-Path $adb)) {
    Write-Info "Using cached Google Android platform-tools: $fastboot"
    return @{ Fastboot = $fastboot; Adb = $adb }
  }

  $zipUrl  = "https://dl.google.com/android/repository/platform-tools-latest-windows.zip"
  $zipPath = Join-Path $CacheDir "platform-tools-windows.zip"
  Write-Info "Downloading official Google Android platform-tools for Windows..."
  Invoke-WebRequest -Uri $zipUrl -OutFile $zipPath -UseBasicParsing
  if (Test-Path $ToolsDir) { Remove-Item -Recurse -Force $ToolsDir }
  Expand-Archive -Path $zipPath -DestinationPath $CacheDir -Force
  Remove-Item -Force $zipPath

  if (-not (Test-Path $fastboot)) {
    throw "Failed to extract fastboot.exe from Google platform-tools."
  }
  Write-Info "Google Android platform-tools ready."
  return @{ Fastboot = $fastboot; Adb = $adb }
}

function Get-ReleaseAsset([string]$FileName) {
  $localCandidate = Join-Path $LocalRelDir $FileName
  if (Test-Path $localCandidate) { return $localCandidate }

  $dest = Join-Path $DownloadDir $FileName
  if (-not (Test-Path $dest)) {
    Write-Info "Downloading $FileName from GitHub Releases ($Repo)..."
    Invoke-WebRequest -Uri "$ReleaseBaseUrl/$FileName" -OutFile "$dest.part" -UseBasicParsing
    Move-Item -Force "$dest.part" $dest
  } else {
    Write-Info "Using cached download: $dest"
  }
  return $dest
}

function Verify-AssetChecksum([string]$FilePath) {
  $fileName = Split-Path -Leaf $FilePath
  $sumsPath = Get-ReleaseAsset "SHA256SUMS"
  $lines    = Get-Content $sumsPath
  $expected = $null
  foreach ($line in $lines) {
    if ($line -match "^([0-9a-fA-F]{64})\s+\*?$([regex]::Escape($fileName))$") {
      $expected = $Matches[1].ToLower()
      break
    }
  }
  if (-not $expected) {
    Write-Warn "No checksum entry found for $fileName in SHA256SUMS; skipping check."
    return
  }
  $actual = (Get-FileHash -Algorithm SHA256 -Path $FilePath).Hash.ToLower()
  if ($actual -ne $expected) {
    Remove-Item -Force -ErrorAction SilentlyContinue $FilePath
    throw "SHA-256 mismatch for $fileName! Expected $expected, got $actual. Corrupted file removed; please re-run."
  }
  Write-Info "SHA-256 verified for $fileName."
}

function Select-Panel([string]$AdbBin) {
  if ($Panel -eq "tianma" -or $Panel -eq "ebbg") {
    Write-Info "Using requested display panel: $Panel"
    return $Panel
  }

  try {
    $state = & $AdbBin get-state 2>$null
    if ($LASTEXITCODE -eq 0 -and $state -match "device|recovery") {
      $cmdline = (& $AdbBin shell cat /proc/cmdline 2>$null) -join " "
      if ($cmdline -match "ft8719|ebbg")     { Write-Info "Auto-detected panel: EBBG (FT8719)"; return "ebbg" }
      if ($cmdline -match "nt36672a|tianma") { Write-Info "Auto-detected panel: Tianma (NT36672A)"; return "tianma" }
    }
  } catch {}

  Write-Host "`n================================================================"
  Write-Host " Step: Identify your Poco F1 Display Panel (Tianma vs EBBG)"
  Write-Host "================================================================"
  Write-Host "On Android, dial *#*#6484#*#* -> '1. Check version info' -> 'LCM information':"
  Write-Host "  - 'nt36672a' or 'tianma' -> Choose 1 (Tianma)"
  Write-Host "  - 'ft8719' or 'ebbg'     -> Choose 2 (EBBG)"
  Write-Host "(Choosing the wrong one cannot brick your phone; you can flash the other anytime.)`n"

  while ($true) {
    $choice = Read-Host "Enter 1 for Tianma, or 2 for EBBG"
    if ($choice -eq "1") { return "tianma" }
    if ($choice -eq "2") { return "ebbg" }
    Write-Host "Please enter 1 or 2."
  }
}

function Wait-ForBerylliumFastboot([string]$FastbootBin) {
  Write-Host "`n================================================================"
  Write-Host " Connect your Poco F1 in FASTBOOT mode:"
  Write-Host "   1. Power off your phone completely."
  Write-Host "   2. Hold VOLUME DOWN + POWER until the FASTBOOT screen appears."
  Write-Host "   3. Connect to a USB 2.0 port (Xiaomi fastboot is picky with USB 3.0!)."
  Write-Host "   4. If not detected, install Google USB Driver in Device Manager."
  Write-Host "================================================================"

  while ($true) {
    $devs = (& $FastbootBin devices 2>&1) -join "`n"
    if ($devs -match "fastboot") { break }
    Read-Host "Waiting for Fastboot device... Press ENTER once connected (or Ctrl+C to quit)"
  }

  $prodOut = (& $FastbootBin getvar product 2>&1) -join "`n"
  if ($prodOut -notmatch "product:\s*beryllium") {
    throw "SAFETY ABORT: Connected device is NOT 'beryllium' (Xiaomi Poco F1)! Output: $prodOut"
  }
  Write-Info "Verified connected device: Xiaomi Poco F1 (beryllium)"

  $unlockOut = (& $FastbootBin getvar unlocked 2>&1) -join "`n"
  if ($unlockOut -notmatch "unlocked:\s*yes") {
    throw "Bootloader appears LOCKED ($unlockOut). Unlock it via Xiaomi Mi Unlock first."
  }
  Write-Info "Verified bootloader status: UNLOCKED"
}

function Guide-MicroSdFlash {
  $rootfsFile = "archlinuxarm-beryllium-$Ui.img.xz"
  $rootfsPath = Get-ReleaseAsset $rootfsFile
  Verify-AssetChecksum $rootfsPath

  Write-Host "`n================================================================"
  Write-Host " Step: Flash Arch Linux ARM onto your microSD Card (8 GB+)"
  Write-Host "================================================================"
  Write-Host "Your verified rootfs image is ready at:"
  Write-Host "  $rootfsPath" -ForegroundColor Cyan
  Write-Host "`nTo prevent accidental erasure of Windows drives, flash this file to your"
  Write-Host "microSD card using BalenaEtcher (https://etcher.balena.io/) or Raspberry Pi Imager:"
  Write-Host "  1. Open BalenaEtcher -> 'Flash from file' -> pick: $rootfsFile"
  Write-Host "     (No need to extract the .xz file — BalenaEtcher flashes .img.xz directly!)"
  Write-Host "  2. Select your microSD card -> Click 'Flash!'"
  Write-Host "  3. Insert the flashed microSD card into your Poco F1."

  try { Start-Process explorer.exe "/select,`"$rootfsPath`"" } catch {}
  Read-Host "`nPress ENTER once your microSD card is flashed and inserted into your Poco F1"
}

try {
  Write-Host "==================================================================" -ForegroundColor Cyan
  Write-Host "   Arch Linux ARM (Mainline) — Xiaomi Poco F1 (beryllium)"         -ForegroundColor Cyan
  Write-Host "   Foolproof Dual-Boot Installer for Windows 10/11"               -ForegroundColor Cyan
  Write-Host "==================================================================" -ForegroundColor Cyan

  $tools = Ensure-PlatformTools

  if ($Mode -eq "interactive") {
    Write-Host "`nChoose what you want to do:"
    Write-Host "  1) Full Dual-Boot Install (Download Rootfs for microSD + Flash Dual-Boot Recovery) [Recommended]"
    Write-Host "  2) Zero-Risk Test Boot (Try Arch Linux via USB without flashing anything)"
    Write-Host "  3) Flash Dual-Boot Boot Image Only (I already flashed my microSD card)"
    Write-Host "  4) Uninstall Arch Linux (Restore my stock/TWRP recovery image)`n"
    switch (Read-Host "Enter choice [1-4]") {
      "1" { $Mode = "full" }
      "2" { $Mode = "test-boot" }
      "3" { $Mode = "recovery-only" }
      "4" { $Mode = "restore" }
      default { throw "Invalid choice." }
    }
  }

  switch ($Mode) {
    "full" {
      Guide-MicroSdFlash
      $chosenPanel = Select-Panel $tools.Adb
      $bootPath    = Get-ReleaseAsset "boot-$chosenPanel.img"
      Verify-AssetChecksum $bootPath
      Wait-ForBerylliumFastboot $tools.Fastboot
      $confirm = Read-Host "`nType YES to flash dual-boot recovery (Android boot is untouched)"
      if ($confirm -ne "YES") { throw "Aborted safely by user." }
      & $tools.Fastboot flash recovery $bootPath
      if ($LASTEXITCODE -ne 0) { throw "fastboot flash recovery failed." }
      Write-Info "SUCCESS! Hold VOLUME UP + POWER to boot Arch Linux ARM (default PIN: 123456). Normal Power boots Android."
    }
    "test-boot" {
      $chosenPanel = Select-Panel $tools.Adb
      $bootPath    = Get-ReleaseAsset "boot-$chosenPanel.img"
      Verify-AssetChecksum $bootPath
      Wait-ForBerylliumFastboot $tools.Fastboot
      Write-Info "Sending temporary test boot (nothing flashed to phone)..."
      & $tools.Fastboot boot $bootPath
      if ($LASTEXITCODE -ne 0) { throw "fastboot boot failed." }
      Write-Info "Test boot launched!"
    }
    "recovery-only" {
      $chosenPanel = Select-Panel $tools.Adb
      $bootPath    = Get-ReleaseAsset "boot-$chosenPanel.img"
      Verify-AssetChecksum $bootPath
      Wait-ForBerylliumFastboot $tools.Fastboot
      $confirm = Read-Host "`nType YES to flash boot-$chosenPanel.img to 'recovery' (Android untouched)"
      if ($confirm -ne "YES") { throw "Aborted safely by user." }
      & $tools.Fastboot flash recovery $bootPath
      if ($LASTEXITCODE -ne 0) { throw "fastboot flash recovery failed." }
      Write-Info "SUCCESS! Hold VOLUME UP + POWER for Arch Linux ARM; normal Power for Android."
    }
    "restore" {
      if (-not $RestoreImage) { $RestoreImage = Read-Host "Enter full path to your original recovery .img file" }
      if (-not (Test-Path $RestoreImage)) { throw "File not found: $RestoreImage" }
      Wait-ForBerylliumFastboot $tools.Fastboot
      $confirm = Read-Host "`nType YES to restore $RestoreImage to 'recovery'"
      if ($confirm -ne "YES") { throw "Aborted safely by user." }
      & $tools.Fastboot flash recovery $RestoreImage
      if ($LASTEXITCODE -ne 0) { throw "fastboot flash recovery failed." }
      Write-Info "Original recovery restored cleanly!"
    }
  }
} catch {
  Write-Err $_.Exception.Message
  exit 1
}
