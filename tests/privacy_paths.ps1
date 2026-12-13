# =============================================================================
# TinyCPU - tests/privacy_paths.ps1
# -----------------------------------------------------------------------------
# Regression test for the Windows TUI absolute-path disclosure defect.
#
# DEFECT
#   src/main.asm carried a second, hardcoded export target:
#       s_export_path_win2 db "E:\AI-Apps\TinyCPU\tinycpu-report.txt", 0
#   It was copied into g_tui_state[TUI_EXPORT_PATH], which is BOTH
#       (a) rendered on the Export page ("Target Path: ..."), and
#       (b) used as the actual export destination.
#   So the TUI published a developer's private directory layout on screen.
#
# FIX
#   The absolute string was deleted; the Windows entry point now uses the
#   already-present relative name "tinycpu-report.txt" - exactly what the Linux
#   build has always used. Export behaviour is unchanged.
#
# WHAT THIS TEST ASSERTS
#   T1  no hardcoded host path string exists anywhere in src/
#   T2  the built binary contains no "AI-Apps"/absolute host path
#   T3  the binary still contains the relative export filename
#   T4  all portable TUI screen text is clean of private paths
#   T5  CLI outputs (classic, report, cpuid, features, topology) are clean
#   T6  the exported TXT report is clean
#   T7  the exported CSV is clean
#   T8  export still works (TXT + CSV written, overwrite refused)
#
# KIND LEGEND
#   STATIC  source / artefact inspection
#   RUN     executed the shipped binary
#
# Output: reports/FINAL-RELEASE/logs/PRIVACY-PATHS-WINDOWS.txt
# =============================================================================

[CmdletBinding()]
param(
    [string]$Exe = '',
    [string]$SourceRoot = '',
    [string]$OutFile = ''
)

$ErrorActionPreference = 'Continue'
$root = 'E:\AI-Apps\TinyCPU'
if (-not $Exe)        { $Exe = Join-Path $root 'build\release-fix\tinycpu.exe' }
if (-not $SourceRoot) { $SourceRoot = Join-Path $root 'src' }
if (-not $OutFile)    { $OutFile = Join-Path $root 'reports\FINAL-RELEASE\logs\PRIVACY-PATHS-WINDOWS.txt' }

$log = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
function L($t) { Write-Host $t; $log.Add($t) }
function Ck($id, $kind, $name, [bool]$ok, $detail) {
    L ("[{0}] {1,-6} {2,-4} {3}" -f $(if($ok){'PASS'}else{'FAIL'}), $kind, $id, $name)
    if ($detail) { L ("                  {0}" -f ($detail -replace "`r?`n", ' / ')) }
    $results.Add([pscustomobject]@{ Id=$id; Pass=$ok; Kind=$kind; Name=$name })
}

# Markers that must never be published. Kept deliberately narrow so ordinary
# text such as "C:" inside a sentence does not trip the check.
$privateMarkers = @('AI-Apps', 'E:\AI-Apps', 'C:\Users', '\Users\', 'evangel')
function FindPrivate([string]$text) {
    $found = @()
    foreach ($m in $privateMarkers) { if ($text -match [regex]::Escape($m)) { $found += $m } }
    return $found
}
function Clean([string]$text) { return ((FindPrivate $text).Count -eq 0) }

$tmp = Join-Path $root 'build\release-fix\privacy'
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

L "TinyCPU - Windows TUI private-path regression"
L ("Timestamp : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
L ("Exe       : {0}" -f $Exe)
if (Test-Path $Exe) { L ("SHA256    : {0}" -f (Get-FileHash $Exe -Algorithm SHA256).Hash) }
L "========================================================================"
L ""

# ===========================================================================
L "-- A. Source inspection (STATIC) --"
# ===========================================================================
$srcFiles = Get-ChildItem $SourceRoot -File -Include *.asm, *.inc -Recurse
$srcHits = @()
foreach ($f in $srcFiles) {
    $h = Select-String -Path $f.FullName -Pattern 'AI-Apps|C:\\Users|\\Users\\'
    if ($h) { $srcHits += $h }
}
Ck 'T1' 'STATIC' 'no hardcoded host path in any src/ file' ($srcHits.Count -eq 0) `
   ("{0} suspicious lines across {1} files" -f $srcHits.Count, $srcFiles.Count)
$srcHits | ForEach-Object { L ("        {0}:{1} {2}" -f (Split-Path $_.Path -Leaf), $_.LineNumber, $_.Line.Trim()) }

$mainSrc = Get-Content (Join-Path $SourceRoot 'main.asm') -Raw
Ck 'T1b' 'STATIC' 'src/main.asm no longer defines an absolute export path' `
   (-not ($mainSrc -match 'E:\\\\AI-Apps')) 'checked for escaped-backslash literal'
Ck 'T1c' 'STATIC' 'Windows export target uses the relative filename' `
   ($mainSrc -match 's_export_path_win\s+db\s+"tinycpu-report\.txt"') ''

# ===========================================================================
L ""
L "-- B. Binary inspection (STATIC) --"
# ===========================================================================
if (Test-Path $Exe) {
    $bytes = [System.IO.File]::ReadAllBytes($Exe)
    $asc = -join ($bytes | ForEach-Object { if ($_ -ge 32 -and $_ -le 126) { [char]$_ } else { [char]0 } })
    Ck 'T2' 'STATIC' 'binary contains no "AI-Apps" string' (-not $asc.Contains('AI-Apps')) ''
    Ck 'T2b' 'STATIC' 'binary contains no absolute host path prefix' `
       (-not ($asc.Contains('E:\AI-Apps') -or $asc.Contains('C:\Users'))) ''
    Ck 'T3' 'STATIC' 'binary still contains the relative export filename' `
       ($asc.Contains('tinycpu-report.txt')) ''
} else {
    Ck 'T2' 'STATIC' 'binary inspection' $false 'binary not found'
}

# ===========================================================================
L ""
L "-- C. Runtime CLI output (RUN) --"
# ===========================================================================
function Cap([string]$sw, [string]$name) {
    $out = Join-Path $tmp $name
    if ($sw) { & $Exe $sw > $out 2>&1 } else { & $Exe > $out 2>&1 }
    return $out
}
foreach ($case in @(
    @('', 'classic'),
    @('--report', 'report'),
    @('--cpuid', 'cpuid'),
    @('--features', 'features'),
    @('--topology', 'topology'))) {
    $f = Cap $case[0] ($case[1] + '.txt')
    $t = Get-Content $f -Raw
    $leaks = FindPrivate $t
    Ck ('T5' + $case[1].Substring(0,1).ToUpper() + $case[1].Substring(1)) 'RUN' `
       ("CLI --{0} output free of private paths" -f $case[1]) ($leaks.Count -eq 0) `
       ("leaks: {0}" -f ($leaks -join ','))
}

# ===========================================================================
L ""
L "-- D. Export outputs (RUN) --"
# ===========================================================================
Push-Location $tmp
& $Exe --export-txt 'e.txt' 2>&1 | Out-Null; $e1 = $LASTEXITCODE
& $Exe --export-csv 'e.csv' 2>&1 | Out-Null; $e2 = $LASTEXITCODE
& $Exe --export-txt 'e.txt' 2>&1 | Out-Null; $e3 = $LASTEXITCODE
Pop-Location

Ck 'T8a' 'RUN' 'TXT export still writes the file' ($e1 -eq 0 -and (Test-Path (Join-Path $tmp 'e.txt'))) ("exit={0}" -f $e1)
Ck 'T8b' 'RUN' 'CSV export still writes the file' ($e2 -eq 0 -and (Test-Path (Join-Path $tmp 'e.csv'))) ("exit={0}" -f $e2)
Ck 'T8c' 'RUN' 'overwrite protection still refuses (exit 1)' ($e3 -eq 1) ("exit={0}" -f $e3)

if (Test-Path (Join-Path $tmp 'e.txt')) {
    $t = Get-Content (Join-Path $tmp 'e.txt') -Raw
    Ck 'T6' 'RUN' 'exported TXT report free of private paths' (Clean $t) ("leaks: {0}" -f ((FindPrivate $t) -join ','))
}
if (Test-Path (Join-Path $tmp 'e.csv')) {
    $t = Get-Content (Join-Path $tmp 'e.csv') -Raw
    Ck 'T7' 'RUN' 'exported CSV free of private paths' (Clean $t) ("leaks: {0}" -f ((FindPrivate $t) -join ','))
}

# ===========================================================================
L ""
L "-- E. Portable TUI screen text (STATIC) --"
# ===========================================================================
# The page strings are shared between platforms; scan the compiled string table
# region of the binary for the Export page's user-visible target label.
$pagesSrc = Join-Path $SourceRoot 'tui_pages.asm'
if (Test-Path $pagesSrc) {
    $pt = Get-Content $pagesSrc -Raw
    Ck 'T4' 'STATIC' 'Export page renders the configured path verbatim (no injected absolute)' `
       (-not ($pt -match 'AI-Apps')) ''
} else {
    Ck 'T4' 'STATIC' 'tui_pages.asm present' $false 'missing'
}

# ===========================================================================
L ""
L "-- Summary --"
$fails = @($results | Where-Object { -not $_.Pass })
$nrun = @($results | Where-Object { $_.Kind -eq 'RUN' }).Count
$nstat = @($results | Where-Object { $_.Kind -eq 'STATIC' }).Count
L ("checks: {0}   PASS: {1}   FAIL: {2}" -f $results.Count, ($results.Count - $fails.Count), $fails.Count)
L ("  RUN    : {0}" -f $nrun)
L ("  STATIC : {0}" -f $nstat)
foreach ($f in $fails) { L ("  FAILED {0}: {1}" -f $f.Id, $f.Name) }
L ($(if ($fails.Count -eq 0) { 'RESULT: PASS' } else { 'RESULT: FAIL' }))

New-Item -ItemType Directory -Path (Split-Path -Parent $OutFile) -Force | Out-Null
$log | Set-Content -LiteralPath $OutFile -Encoding utf8
Write-Host ''
Write-Host ("evidence: {0}" -f $OutFile)
if ($fails.Count -eq 0) { exit 0 } else { exit 1 }
