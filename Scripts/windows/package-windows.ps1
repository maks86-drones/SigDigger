# Build a portable SigDigger folder (+ ZIP) for another Windows x64 PC.
#
# Prerequisites on the BUILD machine:
#   - SigDigger already built (build\release\SigDigger.exe)
#   - Qt MSVC (windeployqt)
#   - PothosSDR installed (SoapySDR + modules) if you want SDR devices
#
# Target PC needs:
#   - Visual C++ Redistributable x64 (script can bundle the installer)
#   - USB drivers for your SDR hardware
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File Scripts\windows\package-windows.ps1
#   Scripts\windows\package-windows.bat
#   ... -SkipSoapy   # app-only package without SDR modules
#   ... -NoZip

[CmdletBinding()]
param(
  [string]$Root = "",
  [string]$ExePath = "",
  [string]$OutDir = "",
  [string]$PothosRoot = "",
  [switch]$SkipSoapy,
  [switch]$NoZip,
  [switch]$IncludeVcRedist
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
$BuildRelease = Join-Path $SigDiggerSrc "build\release"

function Find-SigDiggerExe {
  $candidates = @(
    $ExePath,
    (Join-Path $BuildRelease "SigDigger.exe"),
    (Join-Path $SigDiggerSrc "build\debug\SigDigger.exe"),
    (Join-Path $Prefix "bin\SigDigger.exe")
  ) | Where-Object { $_ -and (Test-Path $_) }
  $list = @($candidates)
  if ($list.Count -lt 1) {
    throw "SigDigger.exe not found. Build first (task: Rebuild SigDigger GUI), or pass -ExePath."
  }
  return (Resolve-Path -LiteralPath $list[0]).Path
}

function Find-WinDeployQt {
  foreach ($n in @("windeployqt6", "windeployqt")) {
    $c = Get-Command $n -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
  }
  return Get-ChildItem "D:\Qt\*\msvc*\bin\windeployqt*.exe", "C:\Qt\*\msvc*\bin\windeployqt*.exe" -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty FullName
}

function Find-Dumpbin {
  $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
  if (Test-Path $vswhere) {
    $vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
    if ($vs) {
      $d = Get-ChildItem "$vs\VC\Tools\MSVC\*\bin\Hostx64\x64\dumpbin.exe" -ErrorAction SilentlyContinue |
        Select-Object -First 1 -ExpandProperty FullName
      if ($d) { return $d }
    }
  }
  return $null
}

function Copy-IfExists([string]$Src, [string]$DstDir) {
  if (-not (Test-Path $Src)) { return $false }
  New-Item -ItemType Directory -Force -Path $DstDir | Out-Null
  Copy-Item -Force $Src (Join-Path $DstDir (Split-Path $Src -Leaf))
  return $true
}

function Get-PeDependents([string]$PePath, [string]$Dumpbin) {
  if (-not $Dumpbin -or -not (Test-Path $PePath)) { return @() }
  $out = & $Dumpbin /dependents $PePath 2>$null | Out-String
  $names = [regex]::Matches($out, '(?im)^\s{4}(\S+\.dll)\s*$') | ForEach-Object { $_.Groups[1].Value }
  return $names
}

function Test-SystemDll([string]$Name) {
  $n = $Name.ToLowerInvariant()
  if ($n -match '^api-ms-win-') { return $true }
  $system = @(
    'kernel32.dll','user32.dll','gdi32.dll','advapi32.dll','shell32.dll','ws2_32.dll','wsock32.dll',
    'opengl32.dll','imm32.dll','ole32.dll','oleaut32.dll','comdlg32.dll','comctl32.dll','winmm.dll',
    'nsi.dll','setupapi.dll','version.dll','crypt32.dll','bcrypt.dll','sechost.dll','rpcrt4.dll',
    'shlwapi.dll','dwmapi.dll','uxtheme.dll','msvcp140.dll','vcruntime140.dll','vcruntime140_1.dll',
    'concrt140.dll','msvcp140_1.dll','msvcp140_2.dll','iphlpapi.dll','dnsapi.dll','mswsock.dll',
    'ucrtbase.dll','ntdll.dll','normaliz.dll'
  )
  return $system -contains $n
}

function Copy-PeClosure {
  param(
    [string[]]$Seeds,
    [string[]]$SearchDirs,
    [string]$DstDir,
    [string]$Dumpbin
  )
  $queue = New-Object System.Collections.Generic.Queue[string]
  $seen = New-Object 'System.Collections.Generic.HashSet[string]' ([StringComparer]::OrdinalIgnoreCase)
  foreach ($s in $Seeds) {
    if ($s) { $queue.Enqueue($s) }
  }
  while ($queue.Count -gt 0) {
    $name = $queue.Dequeue()
    if (-not $seen.Add($name)) { continue }
    if (Test-SystemDll $name) { continue }

    $dstPath = Join-Path $DstDir $name
    if (-not (Test-Path $dstPath)) {
      $copied = $false
      foreach ($dir in $SearchDirs) {
        $src = Join-Path $dir $name
        if (Copy-IfExists $src $DstDir) {
          Write-Host "  + $name"
          $copied = $true
          break
        }
      }
      if (-not $copied) { continue }
    }

    if (-not $Dumpbin) { continue }
    foreach ($dep in (Get-PeDependents (Join-Path $DstDir $name) $Dumpbin)) {
      if (-not (Test-SystemDll $dep)) { $queue.Enqueue($dep) }
    }
  }
}

$exe = Find-SigDiggerExe
if (-not $OutDir) {
  $OutDir = Join-Path $SigDiggerSrc "dist\SigDigger"
}

Write-Host "Packaging:"
Write-Host "  EXE: $exe"
Write-Host "  OUT: $OutDir"

if (Test-Path $OutDir) { Remove-Item -Recurse -Force $OutDir }
New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
Copy-Item -Force $exe (Join-Path $OutDir "SigDigger.exe")

# Qt runtime + plugins
$windeploy = Find-WinDeployQt
if ($windeploy) {
  Write-Host "Running windeployqt ($windeploy)..."
  & $windeploy --no-translations --release (Join-Path $OutDir "SigDigger.exe") | Out-Host
} else {
  Write-Warning "windeployqt not found - copying Qt DLLs already next to the build exe (if any)."
  Get-ChildItem $BuildRelease -Filter "Qt6*.dll" -ErrorAction SilentlyContinue | ForEach-Object {
    Copy-Item -Force $_.FullName $OutDir
  }
  foreach ($plug in @("platforms", "imageformats", "styles", "tls", "generic", "networkinformation")) {
    $src = Join-Path $BuildRelease $plug
    if (Test-Path $src) {
      Copy-Item -Recurse -Force $src (Join-Path $OutDir $plug)
    }
  }
}

# Core app / vcpkg runtime
$dllNames = @(
  "sigutils.dll", "suscan.dll", "fftw3f.dll",
  "sndfile.dll", "libxml2.dll", "z.dll", "portaudio.dll",
  "ogg.dll", "FLAC.dll", "vorbis.dll", "vorbisenc.dll", "opus.dll",
  "iconv-2.dll", "charset-1.dll", "mpg123.dll", "libmp3lame.dll",
  "getopt.dll",
  "pthreadVC2.dll"
)

$searchDirs = @(
  $BuildRelease,
  (Join-Path $Prefix "bin"),
  (Join-Path $Prefix "lib"),
  $VcpkgBin,
  (Join-Path $PothosRoot "bin")
) | Where-Object { $_ -and (Test-Path $_) }

$dumpbin = Find-Dumpbin
Write-Host "Copying core runtime DLLs..."
Copy-PeClosure -Seeds $dllNames -SearchDirs $searchDirs -DstDir $OutDir -Dumpbin $dumpbin

if (-not $SkipSoapy) {
  $pothosBin = Join-Path $PothosRoot "bin"
  Write-Host "Copying SoapySDR + all device modules (PlutoSDR, RTL-SDR, HackRF, ...)..."

  if (-not (Copy-IfExists (Join-Path $pothosBin "SoapySDR.dll") $OutDir)) {
    Write-Warning "Missing SoapySDR.dll from PothosSDR ($PothosRoot). Use -SkipSoapy to silence."
  } else {
    Write-Host "  + SoapySDR.dll"
  }

  # Explicit SDR support libs (Pluto needs libiio/libad9361/libusb; others as listed)
  $sdrLibs = @(
    "pthreadVC2.dll",
    "libusb-1.0.dll",
    "libiio.dll", "libad9361.dll",          # PlutoSDR
    "rtlsdr.dll",                            # RTL-SDR
    "hackrf.dll",                            # HackRF
    "airspy.dll", "airspyhf.dll",            # Airspy
    "bladeRF.dll",                           # bladeRF
    "LimeSuite.dll",                         # LimeSDR (LMS7)
    "mirisdr.dll", "osmosdr.dll", "SoapyOsmoSDR.dll",
    "sdrplay_api.dll",                       # SDRplay
    "uhd.dll",                               # USRP
    "volk.dll",
    "boost_thread-vc142-mt-x64-1_75.dll",
    "boost_filesystem-vc142-mt-x64-1_75.dll",
    "boost_serialization-vc142-mt-x64-1_75.dll",
    "boost_chrono-vc142-mt-x64-1_75.dll",
    "boost_date_time-vc142-mt-x64-1_75.dll",
    "boost_system-vc142-mt-x64-1_75.dll"
  )

  $modRoot = Join-Path $PothosRoot "lib\SoapySDR"
  $modDirs = @(Get-ChildItem $modRoot -Directory -ErrorAction SilentlyContinue)
  if ($modDirs.Count -lt 1) {
    Write-Warning "No SoapySDR modules under $modRoot"
  } else {
    # Official Windows layout (suscan win32-bundle): <exe_dir>\modules0.8
    # NOT lib\SoapySDR\modules0.8 — suscan setenv(SOAPY_SDR_PLUGIN_PATH) to that path.
    foreach ($modSrc in $modDirs) {
      $modDst = Join-Path $OutDir $modSrc.Name
      if (Test-Path $modDst) { Remove-Item -Recurse -Force $modDst }
      New-Item -ItemType Directory -Force -Path $modDst | Out-Null
      Copy-Item -Recurse -Force "$($modSrc.FullName)\*" $modDst
      $modCount = @(Get-ChildItem $modDst -Filter "*.dll" -ErrorAction SilentlyContinue).Count
      Write-Host "  + $($modSrc.Name)\ ($modCount plugins next to SigDigger.exe)"
    }

    # Seed closure with Soapy + known SDR libs + first-level deps of every module DLL
    $seeds = [System.Collections.Generic.List[string]]::new()
    $seeds.Add("SoapySDR.dll") | Out-Null
    foreach ($lib in $sdrLibs) { $seeds.Add($lib) | Out-Null }
    if ($dumpbin) {
      Get-ChildItem $OutDir -Directory -Filter "modules*" -ErrorAction SilentlyContinue |
        ForEach-Object {
          Get-ChildItem $_.FullName -Filter "*.dll" -ErrorAction SilentlyContinue | ForEach-Object {
            foreach ($dep in (Get-PeDependents $_.FullName $dumpbin)) {
              if (-not (Test-SystemDll $dep)) { $seeds.Add($dep) | Out-Null }
            }
          }
        }
    }

    $soapySearch = @($pothosBin, $VcpkgBin, (Join-Path $Prefix "bin")) | Where-Object { Test-Path $_ }
    Copy-PeClosure -Seeds @($seeds) -SearchDirs $soapySearch -DstDir $OutDir -Dumpbin $dumpbin

    # Helper for checking plugins on the target PC
    if (Test-Path (Join-Path $pothosBin "SoapySDRUtil.exe")) {
      Copy-Item -Force (Join-Path $pothosBin "SoapySDRUtil.exe") $OutDir
      Write-Host "  + SoapySDRUtil.exe"
    }

    $pluto = Join-Path $OutDir "modules0.8\PlutoSDRSupport.dll"
    if (Test-Path $pluto) {
      Write-Host "  OK PlutoSDRSupport.dll at modules0.8\"
      foreach ($need in @("libiio.dll", "libad9361.dll", "libusb-1.0.dll")) {
        if (Test-Path (Join-Path $OutDir $need)) {
          Write-Host "  OK $need (Pluto dependency)"
        } else {
          Write-Warning "PlutoSDR may fail: missing $need"
        }
      }
    } else {
      Write-Warning "PlutoSDRSupport.dll not found under modules0.8\"
    }
  }
}

# Suscan config YAML — Windows bundle path is <exe_dir>\config (win32-bundle.imp.h)
$cfgCopied = $false
foreach ($cfg in @(
  (Join-Path $Prefix "share\suscan\config"),
  (Join-Path $Prefix "share\suscan"),
  (Join-Path $Root "suscan\rsrc")
)) {
  if (Test-Path $cfg) {
    $dst = Join-Path $OutDir "config"
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    if (Test-Path (Join-Path $cfg "config")) {
      Copy-Item -Recurse -Force (Join-Path $cfg "config\*") $dst
    } elseif ((Get-ChildItem $cfg -Filter "*.yaml" -ErrorAction SilentlyContinue | Measure-Object).Count -gt 0) {
      Copy-Item -Recurse -Force "$cfg\*" $dst
    } else {
      continue
    }
    Write-Host "  + suscan config -> config\"
    $cfgCopied = $true
    break
  }
}
if (-not $cfgCopied) { Write-Warning "Suscan config YAML not found (palettes/locations may be missing)." }

# Optional VC++ redist installer (target PC must run it once if missing)
if ($IncludeVcRedist) {
  $redistCandidates = @(
    (Join-Path $BuildRelease "vc_redist.x64.exe"),
    (Join-Path $OutDir "vc_redist.x64.exe")
  ) + @(Get-ChildItem "C:\Program Files\Microsoft Visual Studio\2022\*\VC\Redist\MSVC\*\vc_redist.x64.exe" -ErrorAction SilentlyContinue | Select-Object -ExpandProperty FullName)
  foreach ($r in $redistCandidates) {
    if ($r -and (Test-Path $r)) {
      Copy-Item -Force $r (Join-Path $OutDir "vc_redist.x64.exe")
      Write-Host "  + vc_redist.x64.exe"
      break
    }
  }
}

# Launcher - sets PATH; suscan itself points SOAPY at <exe>\modules0.8
$launchBat = Join-Path $OutDir "SigDigger.bat"
@"
@echo off
setlocal EnableExtensions
set "HERE=%~dp0"
set "PATH=%HERE%;%HERE%bin;%PATH%"
set "SOAPY_SDR_ROOT=%HERE%"
set "SOAPY_SDR_PLUGIN_PATH=%HERE%modules0.8"
set "SUSCAN_PKGDATADIR=%HERE%"
cd /d "%HERE%"
start "" "%HERE%SigDigger.exe" %*
"@ | Set-Content -Encoding ascii $launchBat

$soapyCheckBat = Join-Path $OutDir "check-soapy.bat"
@"
@echo off
setlocal EnableExtensions
set "HERE=%~dp0"
set "PATH=%HERE%;%PATH%"
set "SOAPY_SDR_ROOT=%HERE%"
set "SOAPY_SDR_PLUGIN_PATH=%HERE%modules0.8"
echo SOAPY_SDR_PLUGIN_PATH=%SOAPY_SDR_PLUGIN_PATH%
echo Expected by SigDigger/suscan: %HERE%modules0.8
dir /b "%HERE%modules0.8\*.dll" 2>nul
echo.
if exist "%HERE%SoapySDRUtil.exe" (
  "%HERE%SoapySDRUtil.exe" --info
  echo.
  "%HERE%SoapySDRUtil.exe" --find
) else (
  echo SoapySDRUtil.exe not bundled.
)
pause
"@ | Set-Content -Encoding ascii $soapyCheckBat

$readme = Join-Path $OutDir "README-PORTABLE.txt"
@"
SigDigger - portable Windows x64 package
========================================

Quick start
-----------
1. Unzip this folder anywhere (keep the directory layout intact).
2. Double-click SigDigger.bat  (preferred) or SigDigger.exe
3. If Windows reports missing VCRUNTIME140.dll / MSVCP140.dll:
   install Visual C++ Redistributable x64, or run vc_redist.x64.exe
   if it was included in this package:
   https://learn.microsoft.com/en-us/cpp/windows/latest-supported-vc-redist

SDR devices (SoapySDR)
----------------------
SigDigger/suscan on Windows looks for plugins next to the EXE:

  modules0.8\     SoapySDR device modules (PlutoSDR, RTL-SDR, HackRF, ...)
  config\         palettes, locations, frequency tables

PlutoSDR also needs libiio.dll + libad9361.dll + libusb-1.0.dll (bundled).

Run check-soapy.bat to list loaded modules / devices.
Install the vendor USB driver for your SDR on the target PC.

Layout
------
SigDigger.exe          application
SigDigger.bat          launcher
check-soapy.bat        SoapySDRUtil --info / --find
modules0.8\            Soapy device modules (required location)
config\                suscan YAML config (required location)
*.dll                  runtime libraries
"@ | Set-Content -Encoding ascii $readme

# Sanity: required files
$required = @("SigDigger.exe", "SigDigger.bat", "suscan.dll", "sigutils.dll", "platforms\qwindows.dll")
foreach ($rel in $required) {
  $p = Join-Path $OutDir $rel
  if (-not (Test-Path $p)) { Write-Warning "Package incomplete: missing $rel" }
}

if (-not $NoZip) {
  $stamp = Get-Date -Format "yyyyMMdd"
  $zip = Join-Path (Split-Path $OutDir -Parent) "SigDigger-windows-x64-$stamp.zip"
  if (Test-Path $zip) { Remove-Item -Force $zip }
  Write-Host "Creating ZIP..."
  Compress-Archive -Path $OutDir -DestinationPath $zip -CompressionLevel Optimal
  Write-Host "ZIP: $zip"
  Write-Host ("ZIP size: {0:N1} MB" -f ((Get-Item $zip).Length / 1MB))
}

Write-Host ""
Write-Host "Portable folder: $OutDir"
Write-Host "On the other PC: unzip and run SigDigger.bat"
