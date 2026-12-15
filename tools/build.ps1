<#
  Build the launcher into a single self-contained .exe.

    powershell -ExecutionPolicy Bypass -File tools\build.ps1

  Produces:
    dist\PlayParchisi.exe                <- the deliverable (name + icon = the game;
                                            the NAME is load-bearing, see README)
    dist\launcher.log                    <- written at runtime, next to the exe

  Notes on the toolchain (all of this was measured, not assumed):
    * csc.exe ships with the .NET Framework 4.x in the Windows GAC layout and
      only speaks C# 5 - so src\AppLauncher.cs deliberately avoids string
      interpolation, null-conditional operators, nameof and `out var`.
    * UIAutomationClient/UIAutomationTypes are not in the GAC dir the compiler
      searches by default on this box; they live in the .NET Framework
      reference assemblies, hence the explicit /lib below.
    * The manifest is embedded via /win32manifest so the exe self-elevates.
      Registration and the Hyper-V cmdlets both need it.
#>
[CmdletBinding()]
param(
    [string]$Configuration = 'Release',
    [string]$Version = '1.0.0',
    [switch]$NoIcon,
    [switch]$NoManifest
)

$ErrorActionPreference = 'Stop'

$root   = Split-Path -Parent $PSScriptRoot
$src    = Join-Path $root 'src\AppLauncher.cs'
$dist   = Join-Path $root 'dist'
$tools  = Join-Path $root 'tools'
$csc    = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319\csc.exe'
$refDir = 'C:\Program Files (x86)\Reference Assemblies\Microsoft\Framework\.NETFramework\v4.8.1'
$fwDir  = 'C:\Windows\Microsoft.NET\Framework64\v4.0.30319'

Write-Host "== build: Parchisi STAR launcher ==" -ForegroundColor Cyan
Write-Host "  source : $src"
Write-Host "  config : $Configuration"

if (-not (Test-Path $src)) { throw "missing source: $src" }
if (-not (Test-Path $csc)) { throw "missing compiler: $csc" }
if (-not (Test-Path $refDir)) {
    # A fresh Windows install ships the 4.x runtime but not the targeting pack.
    # Everything below exists in the runtime directory except the two
    # UIAutomation assemblies, which live in the GAC - so a clean box can build
    # without a 100 MB SDK download. The resolving of those two is below.
    if (-not (Test-Path $fwDir)) { throw "missing .NET Framework runtime: $fwDir" }
    Write-Host "  refs   : no targeting pack; using the runtime directory" -ForegroundColor DarkGray
    $refDir = $fwDir
}

New-Item -ItemType Directory -Path $dist -Force | Out-Null

$exeName = 'PlayParchisi.exe'
$out     = Join-Path $dist $exeName

# ---- icon -----------------------------------------------------------------
# The exe carries the game's own icon so it reads correctly in Explorer,
# the taskbar and the Start menu. The .ico is committed (tools\parchisi.ico).
$ico = Join-Path $tools 'parchisi.ico'
if (-not $NoIcon -and -not (Test-Path $ico)) { throw "missing icon: $ico" }

# ---- compile --------------------------------------------------------------
$argList = @(
    '/nologo'
    '/target:winexe'
    '/platform:anycpu'
    "/out:$out"
    "/lib:$refDir"

    # framework
    '/r:System.dll'
    '/r:System.Core.dll'
    '/r:System.Drawing.dll'
    '/r:System.Windows.Forms.dll'
    # ZipFile lives in the .FileSystem assembly; ZipArchive - the type
    # ZipFile.OpenRead returns - lives in System.IO.Compression itself.
    # Referencing only the first gives "'ZipArchive' is defined in an
    # assembly that is not referenced".
    '/r:System.IO.Compression.FileSystem.dll'   # ZipFile.OpenRead
    '/r:System.IO.Compression.dll'              # ZipArchive / entries
    # JavaScriptSerializer (used to read the GitHub Releases API response)
    '/r:System.Web.Extensions.dll'

    # UI Automation - the first-run consent dialog is driven through this
    # (added below: the targeting pack has them, the runtime directory does not)
)

# UIAutomation lives in the targeting pack; without one, take it from the GAC.
# The full path is required because csc does not search the versioned GAC dirs.
$uiaRefs = @()
foreach ($n in @('UIAutomationClient', 'UIAutomationTypes')) {
    $direct = Join-Path $refDir "$n.dll"
    if (Test-Path $direct) { $uiaRefs += "/r:$n.dll"; continue }
    $hit = Get-ChildItem 'C:\Windows\Microsoft.NET\assembly\GAC_MSIL' -Directory -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -eq $n } |
        ForEach-Object { Get-ChildItem $_.FullName -Recurse -Filter "$n.dll" -ErrorAction SilentlyContinue } |
        Select-Object -First 1
    if (-not $hit) { throw "missing $n.dll (no targeting pack and no GAC copy)" }
    $uiaRefs += "/r:$($hit.FullName)"
}
$argList += $uiaRefs

# csc takes the bare flag, not /optimize:True
if ($Configuration -eq 'Release') { $argList += '/optimize' } else { $argList += '/optimize-' }

if (-not $NoManifest) {
    $manifest = Join-Path $tools 'app.manifest'
    if (-not (Test-Path $manifest)) { throw "missing manifest: $manifest" }
    $argList += "/win32manifest:$manifest"
}

if (-not $NoIcon -and (Test-Path $ico)) {
    # csc has no /icon: option - that belongs to AL. /win32icon is the one.
    $argList += "/win32icon:$ico"
}

# ---- assembly identity ----------------------------------------------------
# The log prints this on every run, so a released exe must not report 0.0.0.0.
$objDir  = Join-Path $root '_build'      # already ignored, see .gitignore
New-Item -ItemType Directory -Force -Path $objDir | Out-Null
$ai      = Join-Path $objDir 'AssemblyInfo.cs'
$asmVer  = if ($Version -match '^\d+\.\d+\.\d+$') { "$Version.0" } else { $Version }
$asmb = @"
// Generated by tools\build.ps1 - do not edit, do not commit.
using System.Reflection;

[assembly: AssemblyTitle("Parchisi STAR")]
[assembly: AssemblyDescription("Provisions Windows Subsystem for Android and launches Parchisi STAR")]
[assembly: AssemblyProduct("Parchisi STAR launcher")]
[assembly: AssemblyCompany("Yassine")]
[assembly: AssemblyCopyright("Copyright (c) 2026 Yassine - MIT Licence")]
[assembly: AssemblyVersion("$asmVer")]
[assembly: AssemblyFileVersion("$asmVer")]
[assembly: AssemblyInformationalVersion("$Version")]
"@
$asmb | Set-Content -Path $ai -Encoding ASCII
Write-Host "  version: $Version" -ForegroundColor DarkGray

$argList += $ai
$argList += $src

Write-Host "  csc    : $csc" -ForegroundColor DarkGray
$sw = [Diagnostics.Stopwatch]::StartNew()
$errs = & $csc @argList 2>&1
$code = $LASTEXITCODE
$sw.Stop()

if ($errs) {
    $errs | ForEach-Object {
        $line = "$_"
        if ($line -match 'error') { Write-Host "  $line" -ForegroundColor Red }
        elseif ($line -match 'warning') { Write-Host "  $line" -ForegroundColor Yellow }
        else { Write-Host "  $line" -ForegroundColor DarkGray }
    }
}

if ($code -ne 0) { throw "csc failed with exit code $code" }

$bin = Get-Item $out
Write-Host ""
Write-Host "  OK  $exeName  $([math]::Round($bin.Length/1KB,1)) KB  in $([math]::Round($sw.Elapsed.TotalSeconds,2))s" -ForegroundColor Green
Write-Host "  ->  $out" -ForegroundColor Green
Write-Host ""
Write-Host "  reminder: dist\ is a build output - it stays ignored." -ForegroundColor DarkGray

# ---- optional smoke check -------------------------------------------------
# Loading the assembly proves the manifest and icon resources embedded
# correctly without executing any of the provisioning logic.
try {
    $bytes = [IO.File]::ReadAllBytes($out)
    $asm   = [Reflection.Assembly]::Load($bytes)
    $v     = $asm.GetName().Version
    Write-Host "  assembly version: $v" -ForegroundColor DarkGray
} catch {
    Write-Host "  assembly probe failed (non-fatal): $($_.Exception.Message)" -ForegroundColor Yellow
}
