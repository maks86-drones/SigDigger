# Configure + build SigDigger GUI into build/ (out of source tree).
#
# Usage:
#   powershell -ExecutionPolicy Bypass -File Scripts\windows\build-sigdigger-gui.ps1

[CmdletBinding()]
param(
  [string]$Root = "",
  [string]$Config = "release",
  [switch]$Clean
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

$Prefix = Join-Path $Root "sigdigger-prefix"
$BuildDir = Join-Path $SigDiggerSrc "build"
$PrefixUnix = ($Prefix -replace '\\', '/')
$Compat = Join-Path $Root "msvc-compat"
if (-not (Test-Path $Compat)) {
  $Compat = Join-Path $ScriptDir "msvc-compat"
}
$VcpkgInc = Join-Path $Root "vcpkg\installed\x64-windows\include"
$VcpkgLib = Join-Path $Root "vcpkg\installed\x64-windows\lib"

function Find-QMake {
  foreach ($n in @("qmake6", "qmake")) {
    $c = Get-Command $n -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
  }
  $guess = Get-ChildItem "D:\Qt\*\msvc*\bin\qmake.exe","C:\Qt\*\msvc*\bin\qmake.exe" -ErrorAction SilentlyContinue |
    Select-Object -First 1 -ExpandProperty FullName
  if (-not $guess) { throw "qmake not found (install Qt MSVC)." }
  return $guess
}

$env:PATH = [System.Environment]::GetEnvironmentVariable("Path", "Machine") + ";" +
  [System.Environment]::GetEnvironmentVariable("Path", "User")

$qmake = Find-QMake
$qtBin = Split-Path $qmake -Parent

$bat = @"
@echo off
set "PATH=C:\Windows\System32;C:\Windows;C:\Windows\System32\Wbem"
call "C:\Program Files\Microsoft Visual Studio\2022\Community\VC\Auxiliary\Build\vcvars64.bat" || exit /b 1
set "PATH=$qtBin;$(Join-Path $Root 'vcpkg\installed\x64-windows\tools\pkgconf');$(Join-Path $Prefix 'bin');C:\Program Files\PothosSDR\bin;$(Join-Path $Root 'vcpkg\installed\x64-windows\bin');%PATH%"
set "PKG_CONFIG=$(Join-Path $Root 'vcpkg\installed\x64-windows\tools\pkgconf\pkgconf.exe')"
set "PKG_CONFIG_PATH=$(Join-Path $Prefix 'lib\pkgconfig');$(Join-Path $Root 'vcpkg\installed\x64-windows\lib\pkgconfig');$(Join-Path $Root 'pc-msvc')"
set "INCLUDE=$Compat;$VcpkgInc;%INCLUDE%"
set "LIB=$VcpkgLib;%LIB%"
if not exist "$BuildDir" mkdir "$BuildDir"
cd /d "$BuildDir"
if "$Clean"=="True" if exist Makefile nmake /nologo distclean
"$qmake" "$($SigDiggerSrc -replace '\\','/')/SigDigger.pro" "PREFIX=$PrefixUnix" "SUWIDGETS_PREFIX=$PrefixUnix" "INCLUDEPATH+=$($Compat -replace '\\','/')" "INCLUDEPATH+=$($VcpkgInc -replace '\\','/')" "LIBS+=-L$($VcpkgLib -replace '\\','/')" "DEFINES+=NOMINMAX" "DEFINES+=WIN32_LEAN_AND_MEAN" "DISABLE_ALSA=1" "QMAKE_CXXFLAGS+=/Zc:preprocessor" "QMAKE_CXXFLAGS+=/FIwinsock2.h"
if errorlevel 1 exit /b 1
nmake /nologo $Config
if errorlevel 1 exit /b 1
echo SIGDIGGER_GUI_OK
dir /b "$BuildDir\$Config\SigDigger.exe"
"@

$batPath = Join-Path $env:TEMP "build-sigdigger-gui.bat"
# Expand Clean switch into bat-friendly flag
$bat = $bat.Replace('if "$Clean"=="True"', $(if ($Clean) { 'if "1"=="1"' } else { 'if "0"=="1"' }))
Set-Content -Encoding ascii $batPath -Value $bat
cmd /c $batPath
if ($LASTEXITCODE -ne 0) { throw "SigDigger GUI build failed (exit $LASTEXITCODE)" }

$exe = Join-Path $BuildDir "$Config\SigDigger.exe"
Write-Host "Built: $exe"
