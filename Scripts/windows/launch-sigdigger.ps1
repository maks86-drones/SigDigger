# Launch SigDigger with DLL search paths for a local MSVC-ABI build.
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File Scripts\windows\launch-sigdigger.ps1
#   ... launch-sigdigger.ps1 -ExePath D:\Utils\SigDigger\release\SigDigger.exe

[CmdletBinding()]
param(
  [string]$Root = "",
  [string]$ExePath = "",
  [string]$PothosRoot = "",
  [Parameter(ValueFromRemainingArguments = $true)]
  [string[]]$AppArgs
)

$ErrorActionPreference = "Stop"

$ScriptDir = $PSScriptRoot
$SigDiggerSrc = Split-Path (Split-Path $ScriptDir -Parent) -Parent
if (-not (Test-Path (Join-Path $SigDiggerSrc "SigDigger.pro"))) {
  throw "Cannot locate SigDigger.pro above $ScriptDir"
}
if (-not $Root) {
  $Root = Split-Path $SigDiggerSrc -Parent
  if (-not (Test-Path (Join-Path $Root "sigdigger-prefix"))) { $Root = "D:\Utils" }
}
if (-not $PothosRoot) {
  $PothosRoot = if ($env:POTHOS_ROOT) { $env:POTHOS_ROOT } else { "C:\Program Files\PothosSDR" }
}

$Prefix = Join-Path $Root "sigdigger-prefix"
$VcpkgBin = Join-Path $Root "vcpkg\installed\x64-windows\bin"
$DistExe = Join-Path $SigDiggerSrc "dist\SigDigger\SigDigger.exe"

$candidates = @(
  $ExePath,
  $DistExe,
  (Join-Path $SigDiggerSrc "build\release\SigDigger.exe"),
  (Join-Path $SigDiggerSrc "build\debug\SigDigger.exe"),
  (Join-Path $SigDiggerSrc "release\SigDigger.exe"),
  (Join-Path $SigDiggerSrc "debug\SigDigger.exe"),
  (Join-Path $Prefix "bin\SigDigger.exe")
) | Where-Object { $_ -and (Test-Path $_) }

if (-not $candidates) {
  throw "SigDigger.exe not found. Build first (task: Rebuild SigDigger Windows) or pass -ExePath."
}
$exe = $candidates[0]
$exeDir = Split-Path $exe -Parent

$pathAdd = @(
  $exeDir,
  (Join-Path $Prefix "bin"),
  $VcpkgBin,
  (Join-Path $PothosRoot "bin")
) | Where-Object { Test-Path $_ }

$env:PATH = ($pathAdd -join ";") + ";" + $env:PATH

$mod = Get-ChildItem (Join-Path $PothosRoot "lib\SoapySDR") -Directory -ErrorAction SilentlyContinue |
  Select-Object -First 1 -ExpandProperty FullName
if (-not $mod) {
  $mod = Get-ChildItem (Join-Path $exeDir "lib\SoapySDR") -Directory -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty FullName
}
if ($mod) { $env:SOAPY_SDR_PLUGIN_PATH = $mod }

$share = Join-Path $Prefix "share\suscan"
if (Test-Path $share) {
  # Some builds resolve config relative to install prefix / PKGDATADIR
  $env:SUSCAN_CONFIG_PATH = $share
}

Write-Host "Starting $exe"
Set-Location $exeDir
& $exe @AppArgs
