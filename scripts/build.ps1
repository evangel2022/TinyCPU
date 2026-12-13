# =============================================================================
# TinyCPU - scripts/build.ps1
# -----------------------------------------------------------------------------
# One-click Windows x64 build.
#
#   NASM (win64 COFF)  ->  Microsoft link.exe (or LLVM lld-link fallback)
#                      ->  dist\tinycpu.exe  (PE32+ x64, no C Runtime)
#
# This script only WRITES INSIDE the project directory (build\, dist\,
# reports\P1\). It does not touch PATH, the registry, or any external file.
#
# Usage:
#   pwsh -File scripts\build.ps1
#   pwsh -File scripts\build.ps1 -Linker lld
#   pwsh -File scripts\build.ps1 -Clean
#
# Exit codes: 0 = success, non-zero = failure (see messages).
# =============================================================================

[CmdletBinding()]
param(
    [ValidateSet('auto', 'msvc', 'lld')]
    [string]$Linker = 'auto',

    [switch]$Clean,

    [switch]$KeepIntermediate
)

$ErrorActionPreference = 'Stop'

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
$ProjectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $ProjectRoot 'scripts\peinfo.ps1')
$SrcDir      = Join-Path $ProjectRoot 'src'
$BuildDir    = Join-Path $ProjectRoot 'build'
$DistDir     = Join-Path $ProjectRoot 'dist'
$ReportDir   = Join-Path $ProjectRoot 'reports\P1'

$NasmExe     = 'C:\Users\evangel\Tools\nasm-3.02\nasm-3.02\nasm.exe'
$VswhereExe  = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'

# Modules for the Windows link.
#   shared detection core : cpuid, cpu_info, features
#   shared formatter      : report            (P3 refactor)
#   Windows platform layer: win_output, main  (main.asm = PE entry point)
# linux_output.asm / linux_main.asm are Linux-only and are NOT built here.
$ObjNames    = @('cpuid', 'cpu_info', 'features', 'report', 'win_output', 'main')
$OutName     = 'tinycpu.exe'
$EntrySymbol = 'tc_entry'
$LogFile     = Join-Path $ReportDir 'BUILD-LOG.txt'

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
$script:LogLines = New-Object System.Collections.Generic.List[string]

function Log {
    param([string]$Message)
    $line = $Message
    Write-Host $line
    $script:LogLines.Add($line)
}

function Assert-Path {
    param([string]$Path, [string]$What)
    if (-not (Test-Path -LiteralPath $Path)) {
        throw "$What not found: $Path"
    }
}

# ---------------------------------------------------------------------------
# Preconditions
# ---------------------------------------------------------------------------
Log '==========================================================================='
Log 'TinyCPU build'
Log ('Started : {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
Log ('Project : {0}' -f $ProjectRoot)
Log '==========================================================================='
Log ''

foreach ($d in @($BuildDir, $DistDir, $ReportDir)) {
    if (-not (Test-Path -LiteralPath $d)) {
        New-Item -ItemType Directory -Path $d | Out-Null
        Log "created: $d"
    }
}

Assert-Path $NasmExe 'NASM'
Assert-Path $SrcDir  'Source directory'

if ($Clean) {
    Log '-- Clean requested --'
    Get-ChildItem -LiteralPath $BuildDir -File -ErrorAction SilentlyContinue |
        Where-Object { $_.Extension -in '.obj', '.pdb' } |
        ForEach-Object { Remove-Item -LiteralPath $_.FullName -Force; Log ("removed: {0}" -f $_.Name) }
    $exe = Join-Path $DistDir $OutName
    if (Test-Path -LiteralPath $exe) { Remove-Item -LiteralPath $exe -Force; Log "removed: $OutName" }
    Log ''
}

# ---------------------------------------------------------------------------
# Toolchain discovery
# ---------------------------------------------------------------------------
Log '-- Toolchain --'

Assert-Path $VswhereExe 'vswhere'
$vsPath = & $VswhereExe -products * -prerelease -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
if (-not $vsPath) { throw 'Visual Studio Build Tools with MSVC x86/x64 tools not found.' }
$vsPath = ($vsPath | Select-Object -First 1).Trim()
Log ("Visual Studio      : {0}" -f $vsPath)

$toolsVersionFile = Join-Path $vsPath 'VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt'
$msvcVersion = (Get-Content -LiteralPath $toolsVersionFile -Raw).Trim()
Log ("MSVC toolset       : {0}" -f $msvcVersion)

$MsvcBin  = Join-Path $vsPath "VC\Tools\MSVC\$msvcVersion\bin\Hostx64\x64"
$MsvcLink = Join-Path $MsvcBin 'link.exe'
$LlvmBin  = Join-Path $vsPath 'VC\Tools\Llvm\x64\bin'
$LldLink  = Join-Path $LlvmBin 'lld-link.exe'

# Windows SDK 10 (pick highest installed)
$sdkRoot = 'C:\Program Files (x86)\Windows Kits\10'
$sdkVersion = Get-ChildItem -LiteralPath (Join-Path $sdkRoot 'Lib') -Directory |
    Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty Name
$SdkLibX64 = Join-Path $sdkRoot "Lib\$sdkVersion\um\x64"
$SdkUcrtX64 = Join-Path $sdkRoot "Lib\$sdkVersion\ucrt\x64"
Log ("Windows SDK        : {0}" -f $sdkVersion)
Log ("SDK lib (um\x64)   : {0}" -f $SdkLibX64)
Log ''

Assert-Path $SdkLibX64 'Windows SDK um\x64 libraries'
Assert-Path (Join-Path $SdkLibX64 'kernel32.Lib') 'kernel32.lib'

# ---------------------------------------------------------------------------
# Linker selection
# ---------------------------------------------------------------------------
function Resolve-Linker {
    param([string]$Choice)
    switch ($Choice) {
        'msvc' {
            Assert-Path $MsvcLink 'MSVC link.exe'
            return @{ Name = 'msvc'; Path = $MsvcLink; Kind = 'link.exe' }
        }
        'lld' {
            Assert-Path $LldLink 'lld-link.exe'
            return @{ Name = 'lld'; Path = $LldLink; Kind = 'lld-link' }
        }
        default {
            if (Test-Path -LiteralPath $MsvcLink) {
                return @{ Name = 'msvc'; Path = $MsvcLink; Kind = 'link.exe' }
            }
            if (Test-Path -LiteralPath $LldLink) {
                return @{ Name = 'lld'; Path = $LldLink; Kind = 'lld-link' }
            }
            throw 'No suitable linker found (tried MSVC link.exe and lld-link.exe).'
        }
    }
}

$LinkerInfo = Resolve-Linker $Linker
Log ("Linker             : {0} ({1})" -f $LinkerInfo.Path, $LinkerInfo.Kind)
Log ''

# ---------------------------------------------------------------------------
# Step 1: assemble
# ---------------------------------------------------------------------------
Log '-- Step 1: NASM assemble (win64 COFF) --'
$nasmerr = $false
foreach ($name in $ObjNames) {
    $src = Join-Path $SrcDir "$name.asm"
    $obj = Join-Path $BuildDir "$name.obj"
    Assert-Path $src "source $name.asm"

    $args = @(
        '-f', 'win64',
        '-g', '-F', 'cv8',
        '-I', ($SrcDir + '\'),
        '-o', $obj,
        $src
    )
    $output = & $NasmExe @args 2>&1
    $code = $LASTEXITCODE
    if ($output) { foreach ($l in $output) { Log ("  nasm: {0}" -f $l) } }
    if ($code -ne 0) {
        Log ("NASM FAILED for {0}.asm (exit {1})" -f $name, $code)
        $nasmerr = $true
    } else {
        $size = (Get-Item -LiteralPath $obj).Length
        Log ("  OK  {0}.obj  ({1} bytes)" -f $name, $size)
    }
}
if ($nasmerr) { throw 'Assembly failed; aborting before link.' }
Log ''

# ---------------------------------------------------------------------------
# Step 2: link
# ---------------------------------------------------------------------------
Log '-- Step 2: link (PE32+, no CRT) --'
$arch = if ([Environment]::Is64BitProcess) { 'x64' } else { 'x86_host_note' }
$exePath = Join-Path $DistDir $OutName
$mapPath = Join-Path $BuildDir 'tinycpu.map'

$objPaths = $ObjNames | ForEach-Object { Join-Path $BuildDir "$_.obj" }

# /nodefaultlib ensures no CRT is pulled in implicitly. We only name
# kernel32.lib, which is all the program imports.
# NOTE: each option that carries a value is emitted as a single string
# ("/entry:tc_entry"), because a PowerShell array element like '/entry:' + $x
# would be split into two separate argv entries by the native-argument binder.
$linkArgs = @(
    '/nologo',
    '/subsystem:console',
    '/machine:x64',
    "/entry:$EntrySymbol",
    '/nodefaultlib',
    "/out:$exePath",
    "/map:$mapPath",
    '/DEBUG:NONE',
    '/OPT:REF',
    '/OPT:ICF'
) + $objPaths + @(
    (Join-Path $SdkLibX64 'kernel32.Lib')
)

# lld-link uses the same MSVC-style arguments.
Log ("  {0} {1}" -f $LinkerInfo.Path, ($linkArgs -join ' '))
$linkOut = & $LinkerInfo.Path @linkArgs 2>&1
$linkCode = $LASTEXITCODE
if ($linkOut) { foreach ($l in $linkOut) { Log ("  link: {0}" -f $l) } }
if ($linkCode -ne 0) {
    throw "Link failed (exit $linkCode)"
}
if (-not (Test-Path -LiteralPath $exePath)) {
    throw "Linker reported success but $exePath is missing."
}

$exeSize = (Get-Item -LiteralPath $exePath).Length
$exeHash = (Get-FileHash -LiteralPath $exePath -Algorithm SHA256).Hash
Log ("  OK  {0}  ({1} bytes)" -f $OutName, $exeSize)
Log ("  SHA256: {0}" -f $exeHash)
Log ''

# ---------------------------------------------------------------------------
# Step 3: optional cleanup + summary
# ---------------------------------------------------------------------------
if (-not $KeepIntermediate) {
    # Keep .obj/.pdb/.map: they are legitimate build artifacts and useful
    # evidence. Nothing is deleted here; this branch exists only to make the
    # intent explicit.
}

$pe = $null
try {
    $pe = Get-PEInfo -Path $exePath
    Log '-- PE summary --'
    Log ("  Machine       : {0}" -f $pe.Machine)
    Log ("  Magic         : {0}" -f $pe.Magic)
    Log ("  Subsystem     : {0}" -f $pe.Subsystem)
    Log ("  ImageBase     : {0}" -f $pe.ImageBase)
    Log ("  EntryPointRVA : 0x{0:x8}" -f $pe.EntryPointRVA)
    Log ''
} catch {
    Log ("  (PE summary unavailable: {0})" -f $_.Exception.Message)
}

Log 'BUILD SUCCESS'
Log ('Finished: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))

$script:LogLines | Set-Content -LiteralPath $LogFile -Encoding utf8
Write-Host ''
Write-Host ("Build log written to: {0}" -f $LogFile)
exit 0
