# =============================================================================
# TinyCPU - tests/p6c_completion.ps1
# -----------------------------------------------------------------------------
# P6-C acceptance suite: deep report, TXT/CSV export, TUI Topology page.
#
# EVIDENCE KINDS (labelled per check)
#   RUN     executed against the built binary
#   STATIC  source / artefact inspection
#
# Export checks drive the real CLI switches and inspect the produced files.
# Overwrite protection, bad paths, missing arguments and byte-level file
# preservation are all asserted, because a silent overwrite is a FAIL condition.
#
# Output: reports/P6-C/P6C-TEST-WINDOWS.txt
# =============================================================================

[CmdletBinding()]
param(
    [string]$Exe = '',
    [string]$OutFile = ''
)

$ErrorActionPreference = 'Continue'
$root = 'E:\AI-Apps\TinyCPU'
if (-not $Exe)     { $Exe = Join-Path $root 'dist\p6d\windows-x86_64\tinycpu.exe' }
if (-not $OutFile) { $OutFile = Join-Path $root 'reports\P6-C\P6C-TEST-WINDOWS.txt' }

$log = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
function L($t) { Write-Host $t; $log.Add($t) }
function Ck($id, $kind, $name, [bool]$ok, $detail) {
    L ("[{0}] {1,-6} {2,-4} {3}" -f $(if($ok){'PASS'}else{'FAIL'}), $kind, $id, $name)
    if ($detail) { L ("                  {0}" -f ($detail -replace "`r?`n", ' / ')) }
    $results.Add([pscustomobject]@{ Id=$id; Pass=$ok; Kind=$kind; Name=$name })
}
function RunOut([string]$exe, [string]$sw) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    if ($sw) { $psi.Arguments = $sw }
    $psi.RedirectStandardOutput = $true
    $psi.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit(20000) | Out-Null
    return @{ Raw = $out; Code = $p.ExitCode }
}
function Send([string]$exe, [string]$sw) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = $sw
    $psi.RedirectStandardOutput = $true
    $psi.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($psi)
    $null = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit(20000) | Out-Null
    return $p.ExitCode
}
function ValueAfter([string[]]$linesArr, [string]$label) {
    $ln = $linesArr | Where-Object { $_ -match [regex]::Escape($label) } | Select-Object -First 1
    if (-not $ln) { return '' }
    $i = $ln.IndexOf($label)
    return $ln.Substring($i + $label.Length).Trim()
}

L "TINYCPU P6-C - deep report / TXT+CSV export / TUI Topology"
L ("Timestamp : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
L ("Exe       : {0}" -f $Exe)
if (Test-Path $Exe) { L ("SHA256    : {0}" -f (Get-FileHash $Exe -Algorithm SHA256).Hash) }
L "========================================================================"
L ""

$rep = RunOut $Exe '--report'
$rl  = $rep.Raw -split "`r?`n"

# ===========================================================================
L "-- A. Deep report sections (C1) --"
# ===========================================================================
foreach ($sec in @('# IDENTITY','# THREE-LAYER CAPABILITY MATRIX','# RAW EVIDENCE',
                  '# XSAVE / AVX STATE EVIDENCE','# RULE INTEGRITY','# CPU TOPOLOGY',
                  '# CACHE HIERARCHY','# HYPERVISOR','# DATA PROVENANCE','# DETECTION LIMITS')) {
    $id = 'A' + (($sec -replace '[^A-Z0-9]','').Substring(0,[Math]::Min(4,($sec -replace '[^A-Z0-9]','').Length)))
    Ck ('A{0}' -f [array]::IndexOf(@('# IDENTITY','# THREE-LAYER CAPABILITY MATRIX','# RAW EVIDENCE','# XSAVE / AVX STATE EVIDENCE','# RULE INTEGRITY','# CPU TOPOLOGY','# CACHE HIERARCHY','# HYPERVISOR','# DATA PROVENANCE','# DETECTION LIMITS'), $sec)) `
       'RUN' ("section present: {0}" -f $sec) ($rep.Raw -match [regex]::Escape($sec)) ''
}

# ===========================================================================
L ""
L "-- B. Rule integrity is surfaced (C1 requirement) --"
# ===========================================================================
$unsetLine = ValueAfter $rl 'Capabilities with unassigned L2_REASON :'
$ruleLine  = ValueAfter $rl 'Unrecognised rule dispatch errors     :'
Ck 'B1' 'RUN' 'g_cap_unset_count is printed' ($unsetLine -ne '') ("value='{0}'" -f $unsetLine)
Ck 'B2' 'RUN' 'g_cap_rule_errors is printed' ($ruleLine -ne '') ("value='{0}'" -f $ruleLine)
Ck 'B3' 'RUN' 'the reported unset count is 0 (every capability got a rule)' `
   ($unsetLine -match '^0\b') $unsetLine
Ck 'B4' 'RUN' 'the reported rule-error count is 0 (every rule id understood)' `
   ($ruleLine -match '^0\b') $ruleLine
Ck 'B5' 'RUN' 'integrity verdict states consistent' `
   ($rep.Raw -match 'Integrity verdict\s*:\s*consistent') ''
Ck 'B6' 'STATIC' 'the integrity fields are real globals, not constants' `
   ((Select-String -Path (Join-Path $root 'src\capability.asm') -Pattern '^g_cap_unset_count:|^g_cap_rule_errors:' | Measure-Object).Count -eq 2) ''

# ===========================================================================
L ""
L "-- C. Data provenance legend (C1 requirement) --"
# ===========================================================================
foreach ($tag in @('MEASURED','DERIVED','UNKNOWN','UNOBSERVABLE','NOT_VERIFIED')) {
    Ck ('C{0}' -f [array]::IndexOf(@('MEASURED','DERIVED','UNKNOWN','UNOBSERVABLE','NOT_VERIFIED'), $tag)) `
       'RUN' ("provenance legend defines {0}" -f $tag) ($rep.Raw -match [regex]::Escape($tag)) ''
}
Ck 'C6' 'RUN' 'report states CR0/CR4 are privileged and unreadable' `
   ($rep.Raw -match 'PRIVILEGED') ''
Ck 'C7' 'RUN' 'report does not call a guest topology the physical one' `
   ($rep.Raw -match 'GUEST' -and -not ($rep.Raw -match 'Physical host')) ''

# ===========================================================================
L ""
L "-- D. L2_REASON shown for every capability --"
# ===========================================================================
$reasonRows = @($rl | Where-Object { $_ -match '^(MMX|SSE|SSE2|SSE3|SSSE3|SSE4\.1|SSE4\.2|AES-NI|POPCNT|AVX|AVX2|FMA|BMI1|BMI2)\s{2,}\S+\s{2,}\S+\s{2,}\S+\s{2,}[A-Z_]+\s*$' })
Ck 'D1' 'RUN' 'all 14 capabilities carry an L2 reason' ($reasonRows.Count -eq 14) ("{0} rows" -f $reasonRows.Count)
Ck 'D2' 'RUN' 'no capability reports UNSET' (-not ($rep.Raw -match '\bUNSET\b')) ''

# ===========================================================================
L ""
L "-- E. TXT export (C2) --"
# ===========================================================================
$tmp = Join-Path $root 'build\p6c\export'
# Wipe everything from any previous run BEFORE creating, so leftovers can never
# turn an export-refusal into a false failure. Order matters: remove, then create.
if (Test-Path $tmp) { Remove-Item $tmp -Recurse -Force }
New-Item -ItemType Directory -Path $tmp -Force | Out-Null

$txtPath = Join-Path $tmp 'report.txt'
$e1 = Send $Exe ("--export-txt `"{0}`"" -f $txtPath)
Ck 'E1' 'RUN' 'TXT export exits 0 and creates the file' ($e1 -eq 0 -and (Test-Path $txtPath)) ("exit={0}" -f $e1)
$txtBody = if (Test-Path $txtPath) { Get-Content $txtPath -Raw } else { '' }
Ck 'E2' 'RUN' 'TXT export is non-empty' ($txtBody.Length -gt 2000) ("{0} bytes" -f $txtBody.Length)
$missingInTxt = @('# IDENTITY','# RULE INTEGRITY','# CPU TOPOLOGY','# CACHE HIERARCHY','# HYPERVISOR','# DETECTION LIMITS') | Where-Object { $txtBody -notmatch [regex]::Escape($_) }
Ck 'E3' 'RUN' 'TXT export contains every deep-report section' ($missingInTxt.Count -eq 0) ("missing={0}" -f $missingInTxt.Count)
$txtHash1 = (Get-FileHash $txtPath -Algorithm SHA256).Hash
$e2 = Send $Exe ("--export-txt `"{0}`"" -f $txtPath)
$txtHash2 = (Get-FileHash $txtPath -Algorithm SHA256).Hash
Ck 'E4' 'RUN' 'second TXT export is REFUSED (exit 1)' ($e2 -eq 1) ("exit={0}" -f $e2)
Ck 'E5' 'RUN' 'refused TXT export left the file byte-identical' ($txtHash1 -eq $txtHash2) ''

# ===========================================================================
L ""
L "-- F. CSV export (C2) --"
# ===========================================================================
$csvPath = Join-Path $tmp 'report.csv'
$f1 = Send $Exe ("--export-csv `"{0}`"" -f $csvPath)
Ck 'F1' 'RUN' 'CSV export exits 0 and creates the file' ($f1 -eq 0 -and (Test-Path $csvPath)) ("exit={0}" -f $f1)
$csvBody = if (Test-Path $csvPath) { Get-Content $csvPath -Raw } else { '' }
$csvLines = $csvBody -split "`r?`n"
Ck 'F2' 'RUN' 'CSV is non-empty' ($csvBody.Length -gt 500) ("{0} bytes" -f $csvBody.Length)
foreach ($sec in @('environment','capabilities','topology','cache','hypervisor','integrity','limitations')) {
    Ck ('FS{0}' -f [array]::IndexOf(@('environment','capabilities','topology','cache','hypervisor','integrity','limitations'),$sec)) `
       'RUN' ("CSV section present: {0}" -f $sec) ($csvBody -match ("# SECTION," + $sec)) ''
}
Ck 'F3' 'RUN' 'CSV capability header declares stable column names' `
   ($csvBody -match 'capability,source,raw,L1_status,L2_status,L3_status,L2_reason,os_requirement') ''
Ck 'F4' 'RUN' 'CSV cache header carries an explicit size_status column' `
   ($csvBody -match 'status,level,type,size_bytes,ways,line_size,shared_by,size_status') ''
Ck 'F5' 'RUN' 'CSV cache rows report MEASURED for computed sizes' `
   ($csvBody -match ',MEASURED') ''
Ck 'F6' 'RUN' 'CSV emits one row per capability (14)' `
   (@($csvLines | Where-Object { $_ -match '^(MMX|SSE|SSE2|SSE3|SSSE3|SSE4\.1|SSE4\.2|AES-NI|POPCNT|AVX|AVX2|FMA|BMI1|BMI2),' }).Count -eq 14) `
   ("{0} rows" -f @($csvLines | Where-Object { $_ -match '^(MMX|SSE|SSE2|SSE3|SSSE3|SSE4\.1|SSE4\.2|AES-NI|POPCNT|AVX|AVX2|FMA|BMI1|BMI2),' }).Count)
$csvHash1 = (Get-FileHash $csvPath -Algorithm SHA256).Hash
$f2 = Send $Exe ("--export-csv `"{0}`"" -f $csvPath)
Ck 'F7' 'RUN' 'second CSV export is REFUSED (exit 1)' ($f2 -eq 1) ("exit={0}" -f $f2)
Ck 'F8' 'RUN' 'refused CSV export left the file byte-identical' `
   ($csvHash1 -eq (Get-FileHash $csvPath -Algorithm SHA256).Hash) ''

# ===========================================================================
L ""
L "-- G. Export path and failure handling (C2) --"
# ===========================================================================
$badP = Send $Exe '--export-txt "Z:\no\such\dir\x.txt"'
Ck 'G1' 'RUN' 'unwritable path reports bad path (exit 2)' ($badP -eq 2) ("exit={0}" -f $badP)
$empty = Send $Exe '--export-txt ""'
Ck 'G2' 'RUN' 'empty path reports bad path (exit 2)' ($empty -eq 2) ("exit={0}" -f $empty)
$missing = Send $Exe '--export-txt'
Ck 'G3' 'RUN' 'missing path argument reports bad path (exit 2)' ($missing -eq 2) ("exit={0}" -f $missing)
$sub = Join-Path $tmp 'sub'
New-Item -ItemType Directory -Path $sub -Force | Out-Null
$subP = Join-Path $sub 'nested.csv'
$g4 = Send $Exe ("--export-csv `"{0}`"" -f $subP)
Ck 'G4' 'RUN' 'user-specified nested path is honoured' ($g4 -eq 0 -and (Test-Path $subP)) ("exit={0}" -f $g4)
$srcTxt = Get-Content (Join-Path $root 'src\win_term.asm') -Raw
Ck 'G5' 'STATIC' 'Windows export uses CREATE_NEW (never overwrites)' ($srcTxt -match 'CREATE_NEW') ''
$srcLin = Get-Content (Join-Path $root 'src\linux_term.asm') -Raw
Ck 'G6' 'STATIC' 'Linux export uses O_EXCL (never overwrites)' ($srcLin -match 'O_EXCL') ''

# ===========================================================================
L ""
L "-- H. TUI Topology page (C3) --"
# ===========================================================================
$tuiSrc = Get-Content (Join-Path $root 'src\tui_pages.asm') -Raw
Ck 'H1' 'STATIC' 'Topology page function exists' ($tuiSrc -match 'tc_tui_page_topology:') ''
$tuiInc = Get-Content (Join-Path $root 'src\tui.inc') -Raw
Ck 'H2' 'STATIC' 'TUI_PAGE_TOPOLOGY is registered' ($tuiInc -match 'TUI_PAGE_TOPOLOGY') ''
Ck 'H3' 'STATIC' 'page count grew to 6' ($tuiInc -match 'TUI_PAGE_COUNT\s+6') ''
$tuiMain = Get-Content (Join-Path $root 'src\tui.asm') -Raw
Ck 'H4' 'STATIC' 'render dispatch includes the Topology page' ($tuiMain -match 'call    tc_tui_page_topology') ''
Ck 'H5' 'STATIC' 'tab bar names include Topology' ($tuiMain -match 'pn_topology') ''
Ck 'H6' 'STATIC' 'digit jump range covers page 6' ($tuiMain -match 'cmp     ebx, TUI_KEY_6') ''
Ck 'H7' 'STATIC' 'Topology page performs no CPUID (read-only view)' `
   (-not ($tuiSrc.Substring($tuiSrc.IndexOf('tc_tui_page_topology:'), 6000) -match 'call\s+tc_prov_cpuid|call\s+tc_cpuid')) ''

# ===========================================================================
L ""
L "-- I. Legacy surfaces unchanged (C compatibility) --"
# ===========================================================================
$classic = RunOut $Exe ''
$classicLines = @(($classic.Raw -split "`n") | Where-Object { $_ -ne '' })
Ck 'I1' 'RUN' 'classic CLI still prints 32 newline-terminated lines' `
   ((($classic.Raw -split "`n").Count) -eq 33) ("{0} lines, {1} bytes" -f $classicLines.Count, $classic.Raw.Length)
$p52 = Join-Path $root 'dist\p5.2\windows-x86_64\tinycpu.exe'
if (Test-Path $p52) {
    $ref = RunOut $p52 ''
    Ck 'I2' 'RUN' 'classic CLI is byte-identical to the P5.2 baseline' ($ref.Raw -eq $classic.Raw) ''
} else {
    Ck 'I2' 'NOT_VERIFIED' 'classic CLI vs P5.2' $false 'baseline binary missing'
}
foreach ($sw in @('--cpuid','--features','--topology')) {
    $o = RunOut $Exe $sw
    Ck ('I{0}' -f [array]::IndexOf(@('--cpuid','--features','--topology'),$sw)) `
       'RUN' ("{0} still produces output" -f $sw) ($o.Code -eq 0 -and $o.Raw.Length -gt 100) ("{0} bytes" -f $o.Raw.Length)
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
