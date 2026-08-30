# SigDigger MSVC-ABI Windows build (clang-cl + vcpkg + PothosSDR)
#
# Fill in GitHub URLs for your patched forks (see MODIFIED_LIBRARIES.md), then:
#   powershell -ExecutionPolicy Bypass -File Scripts\windows\build-windows-msvc.ps1
#
# Prerequisites:
#   - VS 2022 with C++ workload
#   - LLVM clang-cl (winget install LLVM.LLVM)
#   - CMake + Ninja (VS ships Ninja under CommonExtensions)
#   - PothosSDR (SoapySDR MSVC) e.g. C:\Program Files\PothosSDR
#   - Qt 6 MSVC (qtbase) on PATH as qmake / qmake6 — needed for SuWidgets + SigDigger
#   - Internet on first run (vcpkg bootstrap + package restore)

[CmdletBinding()]
param(
  [string]$Root = "",
  [switch]$SkipVcpkg,
  [switch]$SkipSuWidgets,
  [switch]$SkipSigDigger,
  [switch]$CoreOnly
)

$ErrorActionPreference = "Stop"

# =============================================================================
# PASTE YOUR FORK URLS HERE (required for a clean machine build)
# =============================================================================
$SigutilsUrl   = "https://github.com/maks86-drones/sigutils.git"   # e.g. https://github.com/you/sigutils.git
$SuscanUrl     = "https://github.com/maks86-drones/suscan.git"     # e.g. https://github.com/you/suscan.git
$MsvcCompatUrl = "https://github.com/maks86-drones/msvc-compat.git"   # optional; empty = use Scripts/windows/msvc-compat from this repo
$SuWidgetsUrl  = "https://github.com/maks86-drones/SuWidgets.git"
$SigDiggerUrl  = ""   # empty = this checkout (script parent of Scripts/)

# Optional pins (branch or tag). Leave empty for default branch / current checkout.
$SigutilsRef   = "windows-build"
$SuscanRef     = "windows-build"
$MsvcCompatRef = "master"
$SuWidgetsRef  = "windows-build"

# =============================================================================

function Require-Command([string]$Name) {
  if (-not (Get-Command $Name -ErrorAction SilentlyContinue)) {
    throw "Required command not found: $Name"
  }
}

function Enter-VsDevShellX64 {
  $vswhere = "${env:ProgramFiles(x86)}\Microsoft Visual Studio\Installer\vswhere.exe"
  if (-not (Test-Path $vswhere)) { throw "vswhere.exe not found (install VS 2022)." }
  $vs = & $vswhere -latest -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath
  if (-not $vs) { throw "Visual Studio with MSVC tools not found." }
  $dll = Join-Path $vs "Common7\Tools\Microsoft.VisualStudio.DevShell.dll"
  Import-Module $dll
  Enter-VsDevShell -VsInstallPath $vs -SkipAutomaticLocation -DevCmdArguments "-arch=x64 -host_arch=x64" | Out-Null
  return $vs
}

function Ensure-GitClone([string]$Url, [string]$Dest, [string]$Ref) {
  if ($Url -match "^REPLACE_WITH_") {
    throw "Set fork URL for $Dest in build-windows-msvc.ps1 (see MODIFIED_LIBRARIES.md)."
  }
  if (-not (Test-Path (Join-Path $Dest ".git"))) {
    Write-Host "Cloning $Url -> $Dest"
    git clone --recursive $Url $Dest
  } else {
    Write-Host "Using existing clone: $Dest"
  }
  if ($Ref) {
    Push-Location $Dest
    git fetch --tags origin
    git checkout $Ref
    Pop-Location
  }
}

function Find-Ninja([string]$VsRoot) {
  $candidates = @(
    (Get-Command ninja -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source),
    (Join-Path $VsRoot "Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja\ninja.exe")
  ) | Where-Object { $_ -and (Test-Path $_) }
  if (-not $candidates) { throw "ninja.exe not found." }
  return $candidates[0]
}

function Find-ClangCl {
  $c = @(
    (Get-Command clang-cl -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Source),
    "C:\Program Files\LLVM\bin\clang-cl.exe"
  ) | Where-Object { $_ -and (Test-Path $_) }
  if (-not $c) { throw "clang-cl.exe not found. Install LLVM (winget install LLVM.LLVM)." }
  return $c[0]
}

function Find-QMake {
  foreach ($n in @("qmake6", "qmake")) {
    $c = Get-Command $n -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
  }
  $guess = Get-ChildItem "C:\Qt\*\msvc*\bin\qmake.exe","D:\Qt\*\msvc*\bin\qmake.exe" -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty FullName
  if ($guess) { return $guess }
  return $null
}

$ScriptDir = $PSScriptRoot
# Scripts/windows -> Scripts -> SigDigger
$SigDiggerSrcDefault = Split-Path (Split-Path $ScriptDir -Parent) -Parent
if (-not (Test-Path (Join-Path $SigDiggerSrcDefault "SigDigger.pro"))) {
  $SigDiggerSrcDefault = Split-Path $ScriptDir -Parent
  if (-not (Test-Path (Join-Path $SigDiggerSrcDefault "SigDigger.pro"))) {
    $SigDiggerSrcDefault = Join-Path "D:\Utils" "SigDigger"
  }
}

if (-not $Root) {
  $Root = Split-Path $SigDiggerSrcDefault -Parent
  if (-not (Test-Path (Join-Path $Root "vcpkg")) -and (Test-Path "D:\Utils\vcpkg")) {
    $Root = "D:\Utils"
  }
}

$SigDiggerSrc = if ($SigDiggerUrl) { Join-Path $Root "SigDigger" } else { $SigDiggerSrcDefault }

$Prefix      = Join-Path $Root "sigdigger-prefix"
$VcpkgRoot   = Join-Path $Root "vcpkg"
$Work        = Join-Path $Root "sigdigger-src"
$PothosRoot  = if ($env:POTHOS_ROOT) { $env:POTHOS_ROOT } else { "C:\Program Files\PothosSDR" }
$PcDir       = Join-Path $ScriptDir "pc"
$CompatDir   = Join-Path $ScriptDir "msvc-compat"

Write-Host "Root=$Root"
Write-Host "Prefix=$Prefix"
Write-Host "SigDiggerSrc=$SigDiggerSrc"

Require-Command git
Require-Command cmake
$vsRoot = Enter-VsDevShellX64
$Ninja = Find-Ninja $vsRoot
$ClangCl = Find-ClangCl

New-Item -ItemType Directory -Force -Path $Prefix, $Work | Out-Null

# --- msvc-compat ---
if ($MsvcCompatUrl) {
  $CompatDir = Join-Path $Work "msvc-compat"
  Ensure-GitClone $MsvcCompatUrl $CompatDir $MsvcCompatRef
} elseif (-not (Test-Path (Join-Path $CompatDir "unistd.h"))) {
  throw "msvc-compat headers missing at $CompatDir (or set `$MsvcCompatUrl)."
}

# --- vcpkg ---
if (-not $SkipVcpkg) {
  if (-not (Test-Path (Join-Path $VcpkgRoot "vcpkg.exe"))) {
    Write-Host "Bootstrapping vcpkg..."
    git clone https://github.com/microsoft/vcpkg.git $VcpkgRoot
    & (Join-Path $VcpkgRoot "bootstrap-vcpkg.bat") -disableMetrics
  }
  $bt = "C:\vcpkg-build\buildtrees"
  $dl = "C:\vcpkg-build\downloads"
  New-Item -ItemType Directory -Force -Path $bt, $dl | Out-Null
  & (Join-Path $VcpkgRoot "vcpkg.exe") install --triplet x64-windows `
    "fftw3[threads]" libsndfile libxml2 zlib portaudio pkgconf `
    --x-buildtrees-root=$bt --downloads-root=$dl
}

$env:POTHOS_ROOT = $PothosRoot
$env:MSVC_COMPAT_DIR = $CompatDir
$PkgConf = Join-Path $VcpkgRoot "installed\x64-windows\tools\pkgconf\pkgconf.exe"
if (-not (Test-Path $PkgConf)) {
  $PkgConf = (Get-Command pkgconf -ErrorAction SilentlyContinue).Source
}
$env:PKG_CONFIG = $PkgConf
$env:PKG_CONFIG_PATH = @(
  (Join-Path $Prefix "lib\pkgconfig"),
  (Join-Path $VcpkgRoot "installed\x64-windows\lib\pkgconfig"),
  $PcDir
) -join ";"

# Fix SoapySDR.pc prefix for this machine
$soapyPc = Join-Path $PcDir "SoapySDR.pc"
$pothosUnix = ($PothosRoot -replace '\\', '/')
@"
prefix=$pothosUnix
exec_prefix=`${prefix}
libdir=`${exec_prefix}/lib
includedir=`${prefix}/include

Name: Soapy SDR
Description: Vendor and platform neutral SDR interface library.
Version: 0.8.1
Cflags: -I`${includedir}
Libs: -L`${libdir} -lSoapySDR
"@ | Set-Content -Encoding ascii $soapyPc

$llvmBin = Split-Path $ClangCl -Parent
$env:PATH = "$llvmBin;$(Join-Path $VcpkgRoot 'installed\x64-windows\tools\pkgconf');$(Join-Path $Prefix 'bin');$(Join-Path $PothosRoot 'bin');$(Join-Path $VcpkgRoot 'installed\x64-windows\bin');$env:PATH"

$CompatUnix = ($CompatDir -replace '\\', '/')
$PrefixUnix = ($Prefix -replace '\\', '/')
$CFlags = "/I$CompatUnix /I$PrefixUnix/include /FI$CompatUnix/strings.h /FI$CompatUnix/libgen.h /FI$CompatUnix/sys/time.h /FI$CompatUnix/time_extras.h -Wno-deprecated-non-prototype -D_WINSOCK_DEPRECATED_NO_WARNINGS -D_CRT_NONSTDC_NO_DEPRECATE -D_CRT_SECURE_NO_WARNINGS"

# --- sigutils ---
$SigutilsDir = Join-Path $Work "sigutils"
Ensure-GitClone $SigutilsUrl $SigutilsDir $SigutilsRef
$SigutilsBuild = Join-Path $SigutilsDir "build-clangcl"
cmake -S $SigutilsDir -B $SigutilsBuild `
  -G Ninja "-DCMAKE_MAKE_PROGRAM=$Ninja" -DCMAKE_BUILD_TYPE=Release `
  "-DCMAKE_C_COMPILER=$ClangCl" `
  "-DCMAKE_TOOLCHAIN_FILE=$($VcpkgRoot -replace '\\','/')/scripts/buildsystems/vcpkg.cmake" `
  "-DCMAKE_INSTALL_PREFIX=$PrefixUnix" `
  "-DPOTHOS_ROOT=$($PothosRoot -replace '\\','/')" `
  "-DCMAKE_C_FLAGS=$CFlags" `
  "-DPKG_CONFIG_EXECUTABLE=$PkgConf"
cmake --build $SigutilsBuild --target install -j 8

# --- suscan ---
$SuscanDir = Join-Path $Work "suscan"
Ensure-GitClone $SuscanUrl $SuscanDir $SuscanRef
$SuscanBuild = Join-Path $SuscanDir "build-clangcl"
cmake -S $SuscanDir -B $SuscanBuild `
  -G Ninja "-DCMAKE_MAKE_PROGRAM=$Ninja" -DCMAKE_BUILD_TYPE=Release `
  "-DCMAKE_C_COMPILER=$ClangCl" `
  "-DCMAKE_TOOLCHAIN_FILE=$($VcpkgRoot -replace '\\','/')/scripts/buildsystems/vcpkg.cmake" `
  "-DCMAKE_INSTALL_PREFIX=$PrefixUnix" `
  "-DSUSCAN_PKGDIR=$PrefixUnix" `
  -DENABLE_ALSA=OFF `
  "-DPOTHOS_ROOT=$($PothosRoot -replace '\\','/')" `
  "-DMSVC_COMPAT_DIR=$CompatUnix" `
  "-DCMAKE_C_FLAGS=$CFlags" `
  "-DPKG_CONFIG_EXECUTABLE=$PkgConf"

# Prefer full install; fall back to library target if thin-client fails
$installOk = $true
try {
  cmake --build $SuscanBuild --target install -j 8
} catch {
  $installOk = $false
}
if (-not $installOk -or -not (Test-Path (Join-Path $Prefix "bin\suscan.dll"))) {
  Write-Host "Full install failed or incomplete; building suscan shared lib only..."
  cmake --build $SuscanBuild --target suscan -j 8
  Copy-Item -Force (Join-Path $SuscanBuild "suscan.dll") (Join-Path $Prefix "bin\suscan.dll")
  $lib = Get-ChildItem $SuscanBuild -Recurse -Filter "suscan.lib" | Select-Object -First 1
  if ($lib) { Copy-Item -Force $lib.FullName (Join-Path $Prefix "lib\suscan.lib") }
  $cfgSrc = Join-Path $SuscanDir "rsrc"
  if (Test-Path $cfgSrc) {
    $cfgDst = Join-Path $Prefix "share\suscan"
    New-Item -ItemType Directory -Force -Path $cfgDst | Out-Null
    Copy-Item -Recurse -Force "$cfgSrc\*" $cfgDst
  }
}

if ($CoreOnly) {
  Write-Host "Core-only done. Prefix: $Prefix"
  exit 0
}

# --- SuWidgets + SigDigger (Qt) ---
$qmake = Find-QMake
if (-not $qmake) {
  Write-Warning "qmake not found. Core libs are in $Prefix. Install Qt 6 MSVC and re-run without -CoreOnly."
  exit 0
}

if (-not $SkipSuWidgets) {
  $SuWidgetsDir = Join-Path $Work "SuWidgets"
  Ensure-GitClone $SuWidgetsUrl $SuWidgetsDir $SuWidgetsRef
  Push-Location $SuWidgetsDir
  & $qmake "SuWidgetsLib.pro" "PREFIX=$PrefixUnix" "SUWIDGETS_PREFIX=$PrefixUnix"
  nmake /nologo
  nmake /nologo install
  Pop-Location
}

if (-not $SkipSigDigger) {
  if ($SigDiggerUrl) {
    Ensure-GitClone $SigDiggerUrl $SigDiggerSrc ""
  }
  $guiScript = Join-Path $SigDiggerSrc "Scripts\windows\build-sigdigger-gui.ps1"
  if (Test-Path $guiScript) {
    & $guiScript -Root $Root
  } else {
    $BuildDir = Join-Path $SigDiggerSrc "build"
    New-Item -ItemType Directory -Force -Path $BuildDir | Out-Null
    Push-Location $BuildDir
    & $qmake "../SigDigger.pro" "PREFIX=$PrefixUnix" "SUWIDGETS_PREFIX=$PrefixUnix"
    nmake /nologo release
    Pop-Location
  }
  Write-Host "SigDigger built under $(Join-Path $SigDiggerSrc 'build\release')"
}

Write-Host "Done. Use Scripts\windows\package-windows.ps1 to make a portable folder/ZIP."
Write-Host "Launch: Scripts\windows\launch-sigdigger.ps1"
