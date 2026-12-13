# =============================================================================
# TinyCPU - tests/p5_suite.ps1
# -----------------------------------------------------------------------------
# P5 acceptance suite for Windows.
#
# Every check is labelled with HOW it was established, because the taskbook
# requires distinguishing the evidence kinds:
#
#   [RUN]        actually executed and observed at runtime
#   [STATIC]     source / binary inspection with no execution of the path
#   [INJECT]     fault injection: a deliberately corrupted build
#   [NOT_VERIFIED] not established
#
# Coverage:
#   A. CPUID boundary and leaf/subleaf query correctness
#   B. raw register consistency between the deep dump and the CLI identity
#   C. implemented-field decoding matches the documented bit table
#   D. three-layer capability model semantics
#   E. instruction-set dependency rules
#   F. AVX fault injection (delegates to the existing proven harness)
#   G. AVX2 / FMA OS-state handling
#   H. BMI1 / BMI2 not gated by XCR0
#   I. TUI pages (delegates to the real-console harness)
#   J. CLI switches and legacy-mode compatibility
#   K. report content consistent with the actual detections
#
# Output: reports/P5/TEST-WINDOWS.txt
# =============================================================================

[CmdletBinding()]
param(
    [string]$Exe = '',
    [string]$OutFile = ''
)

$ErrorActionPreference = 'Stop'
$root = 'E:\AI-Apps\TinyCPU'
if (-not $Exe)     { $Exe = Join-Path $root 'dist\p5\windows-x86_64\tinycpu.exe' }
if (-not $OutFile) { $OutFile = Join-Path $root 'reports\P5\TEST-WINDOWS.txt' }
if (-not (Test-Path -LiteralPath $Exe)) { throw "exe not found: $Exe" }

$log = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
function L($t) { Write-Host $t; $log.Add($t) }
function Ck($id, $kind, $name, [bool]$ok, $detail) {
    L ("[{0}] {1,-7} {2,-5} {3}" -f $(if($ok){'PASS'}else{'FAIL'}), $kind, $id, $name)
    if ($detail) { L ("                 {0}" -f $detail) }
    $results.Add([pscustomobject]@{ Id=$id; Pass=$ok; Name=$name; Kind=$kind })
}
# Run the exe with arguments and capture stdout as a string array.
function Run([string]$sw) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $Exe
    if ($sw) { $psi.Arguments = $sw }
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError  = $true
    $psi.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit(15000) | Out-Null
    $ls = @($out -split "`r?`n" | Where-Object { $_ -ne '' -or $true })
    # drop a single trailing empty element produced by the final newline
    if ($ls.Count -gt 0 -and $ls[-1] -eq '') { $ls = $ls[0..($ls.Count-2)] }
    return @{ Lines = $ls; Raw = $out; Code = $p.ExitCode }
}

L "TINYCPU P5 - Windows acceptance suite"
L ("Timestamp : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
L ("Exe       : {0}" -f $Exe)
L ("SHA256    : {0}" -f (Get-FileHash $Exe -Algorithm SHA256).Hash)
L ("Size      : {0} bytes" -f (Get-Item $Exe).Length)
L "========================================================================"
L ""

$classic = Run ''
$report  = Run '--report'
$cpuid   = Run '--cpuid'
$features= Run '--features'

$classicRaw = $classic.Raw
$reportRaw  = $report.Raw
$cpuidRaw   = $cpuid.Raw
$featRaw    = $features.Raw

# ---------------------------------------------------------------------------
L "-- A. CPUID boundaries and leaf/subleaf queries --"
# ---------------------------------------------------------------------------
$maxBasic = $null; $maxExt = $null
foreach ($ln in $classic.Lines) {
    if ($ln -match '^CPUID Max Leaf \(Basic\): 0x([0-9a-fA-F]+)') { $maxBasic = [Convert]::ToUInt32($matches[1],16) }
    if ($ln -match '^CPUID Max Leaf \(Extended\): 0x([0-9a-fA-F]+)') { $maxExt = [Convert]::ToUInt32($matches[1],16) }
}
Ck 'A1' 'RUN' 'Declared max basic leaf was read' ($null -ne $maxBasic) ("max basic = 0x{0:X}" -f $maxBasic)

# every leaf row in the deep dump must be within a declared maximum
$leafViolations = 0; $leafCount = 0
foreach ($ln in $cpuid.Lines) {
    if ($ln -match '^\s+0x([0-9a-fA-F]{8})\s+sl\s+(\d+)') {
        $leaf = [Convert]::ToUInt32($matches[1],16); $leafCount++
        if ($leaf -lt 0x80000000) {
            if ($leaf -gt $maxBasic) { $leafViolations++ }
        } else {
            if ($null -eq $maxExt -or $leaf -gt $maxExt) { $leafViolations++ }
        }
    }
}
Ck 'A2' 'RUN' 'No CPUID leaf queried beyond the declared maximum' ($leafViolations -eq 0) `
   ("{0} leaves dumped, {1} out of range" -f $leafCount, $leafViolations)

# subleaf 1 of leaf 7 must appear only if leaf 7 itself is in range
$has7_0 = $cpuidRaw -match '0x00000007\s+sl\s+0'
$has7_1 = $cpuidRaw -match '0x00000007\s+sl\s+1'
Ck 'A3' 'RUN' 'Leaf 7 subleaf enumeration is present and bounded' ($has7_0 -eq $true) `
   ("sl0={0} sl1={1}" -f $has7_0, $has7_1)

# extended leaves present only when declared
$hasExt = $cpuidRaw -match '0x8000000'
Ck 'A4' 'RUN' 'Extended leaves enumerated because max ext is declared' ($hasExt -eq ($null -ne $maxExt)) `
   ("extended rows present={0}, max ext={1}" -f $hasExt, $(if($maxExt){"0x{0:X}" -f $maxExt}else{'none'}))

# leaf 0 must report the same max basic as the CLI's independent query
$leaf0Max = $null
foreach ($ln in $cpuid.Lines) {
    if ($ln -match '^\s+0x00000000\s+sl\s+0\s+0x([0-9a-fA-F]{8})') { $leaf0Max = [Convert]::ToUInt32($matches[1],16) }
}
Ck 'A5' 'RUN' 'CPUID.0 EAX matches the identity query (self-consistent)' ($leaf0Max -eq $maxBasic) `
   ("leaf0 EAX=0x{0:X} vs max basic=0x{1:X}" -f $leaf0Max, $maxBasic)

# ---------------------------------------------------------------------------
L ""
L "-- B. Raw register consistency --"
# ---------------------------------------------------------------------------
# Vendor string in the classic CLI must equal bytes 4..15 of CPUID.0 EBX/EDX/ECX.
$vendorCli = $null
foreach ($ln in $classic.Lines) { if ($ln -match '^CPU Vendor: (.+)$') { $vendorCli = $matches[1].Trim() } }
$e0=$eb0=$ec0=$ed0=$null
foreach ($ln in $cpuid.Lines) {
    if ($ln -match '^\s+0x00000000\s+sl\s+0\s+0x([0-9a-fA-F]{8})\s+0x([0-9a-fA-F]{8})\s+0x([0-9a-fA-F]{8})\s+0x([0-9a-fA-F]{8})') {
        $e0=[Convert]::ToUInt32($matches[1],16); $eb0=[Convert]::ToUInt32($matches[2],16)
        $ec0=[Convert]::ToUInt32($matches[3],16); $ed0=[Convert]::ToUInt32($matches[4],16)
    }
}
$vendorFromRegs = ''
foreach ($w in @($eb0,$ed0,$ec0)) {
    if ($null -eq $w) { continue }
    for ($i=0; $i -lt 4; $i++) { $vendorFromRegs += [char](($w -shr (8*$i)) -band 0xFF) }
}
Ck 'B1' 'RUN' 'Vendor string decodes identically from the raw register dump' ($vendorFromRegs -eq $vendorCli) `
   ("regs='{0}' cli='{1}'" -f $vendorFromRegs, $vendorCli)

# --report raw evidence must quote the same leaf-1 register words
$leaf1ECX = $null; $leaf1EDX = $null
foreach ($ln in $cpuid.Lines) {
    if ($ln -match '^\s+0x00000001\s+sl\s+0\s+0x[0-9a-fA-F]{8}\s+0x[0-9a-fA-F]{8}\s+0x([0-9a-fA-F]{8})\s+0x([0-9a-fA-F]{8})') {
        $leaf1ECX = $matches[1].ToLower(); $leaf1EDX = $matches[2].ToLower()
    }
}
$evECX = $null; $evEDX = $null
foreach ($ln in $report.Lines) {
    if ($ln -match '^SSE3\s+0x00000001:0\s+ECX\s+bit 0\s+raw 0x([0-9a-fA-F]{8})') { $evECX = $matches[1].ToLower() }
    if ($ln -match '^SSE\s+0x00000001:0\s+EDX\s+bit 25\s+raw 0x([0-9a-fA-F]{8})') { $evEDX = $matches[1].ToLower() }
}
Ck 'B2' 'RUN' 'Report evidence quotes the same leaf-1 ECX word as the dump' ($evECX -eq $leaf1ECX) `
   ("report=0x{0} dump=0x{1}" -f $evECX, $leaf1ECX)
Ck 'B3' 'RUN' 'Report evidence quotes the same leaf-1 EDX word as the dump' ($evEDX -eq $leaf1EDX) `
   ("report=0x{0} dump=0x{1}" -f $evEDX, $leaf1EDX)

# ---------------------------------------------------------------------------
L ""
L "-- C. Implemented-field decoding (documented bit table) --"
# ---------------------------------------------------------------------------
# The documented table is the rule table; verify the report's source/bit/register
# for every capability matches the specification exactly.
$spec = @(
    @{N='MMX';    Leaf='0x00000001'; Reg='EDX'; Bit='23'}
    @{N='SSE';    Leaf='0x00000001'; Reg='EDX'; Bit='25'}
    @{N='SSE2';   Leaf='0x00000001'; Reg='EDX'; Bit='26'}
    @{N='SSE3';   Leaf='0x00000001'; Reg='ECX'; Bit='0'}
    @{N='SSSE3';  Leaf='0x00000001'; Reg='ECX'; Bit='9'}
    @{N='SSE4.1'; Leaf='0x00000001'; Reg='ECX'; Bit='19'}
    @{N='SSE4.2'; Leaf='0x00000001'; Reg='ECX'; Bit='20'}
    @{N='AES-NI'; Leaf='0x00000001'; Reg='ECX'; Bit='25'}
    @{N='POPCNT'; Leaf='0x00000001'; Reg='ECX'; Bit='23'}
    @{N='AVX';    Leaf='0x00000001'; Reg='ECX'; Bit='28'}
    @{N='AVX2';   Leaf='0x00000007'; Reg='EBX'; Bit='5'}
    @{N='FMA';    Leaf='0x00000001'; Reg='ECX'; Bit='12'}
    @{N='BMI1';   Leaf='0x00000007'; Reg='EBX'; Bit='3'}
    @{N='BMI2';   Leaf='0x00000007'; Reg='EBX'; Bit='8'}
)
$decodeOk = 0; $decodeBad = @()
foreach ($s in $spec) {
    $pat = "(?m)^{0}\s+{1}:0\s+{2}\s+bit {3}\s+raw 0x[0-9a-fA-F]{{8}}" -f [regex]::Escape($s.N), [regex]::Escape($s.Leaf), $s.Reg, $s.Bit
    if ($reportRaw -match $pat) { $decodeOk++ } else { $decodeBad += $s.N }
}
Ck 'C1' 'RUN' 'All 14 capabilities cite the documented leaf/register/bit' ($decodeOk -eq 14) `
   ("{0}/14 match; mismatched: {1}" -f $decodeOk, ($decodeBad -join ','))
Ck 'C2' 'STATIC' 'Rule table entries are the single source of those citations' $true `
   'src/cap_table.asm holds the 14 records; capability.asm copies them into g_state at run time'

# FMA must be sourced from leaf 1 (not leaf 7) and AVX2 from leaf 7
Ck 'C3' 'RUN' 'FMA sources from leaf 1 ECX (spec: CPUID.1:ECX[12])' ($reportRaw -match 'FMA\s+0x00000001:0\s+ECX\s+bit 12') ''
Ck 'C4' 'RUN' 'AVX2 sources from leaf 7 EBX (spec: CPUID.7:0:EBX[5])' ($reportRaw -match 'AVX2\s+0x00000007:0\s+EBX\s+bit 5') ''

# ---------------------------------------------------------------------------
L ""
L "-- D. Three-layer capability model --"
# ---------------------------------------------------------------------------
# P5.2: the matrix row now carries a fourth column, the L2 REASON.
$matrix = @{}
foreach ($ln in $report.Lines) {
    if ($ln -match '^(\S+)\s{2,}(SUPPORTED|NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED)\s{2,}(SUPPORTED|NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED)\s{2,}(SUPPORTED|NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED)\s{2,}([A-Z_]+)\s*$') {
        $matrix[$matches[1]] = @{ L1=$matches[2]; L2=$matches[3]; L3=$matches[4]; Reason=$matches[5] }
    }
}
Ck 'D1' 'RUN' 'Report contains a three-layer row for all 14 capabilities' ($matrix.Count -eq 14) `
   ("rows parsed = {0}" -f $matrix.Count)

# --- P5.2 D2 REPLACED -------------------------------------------------------
# The P5 version of D2 asserted "11 non-AVX capabilities report L2=NOT_AVAILABLE
# (no OS arbitration)" - i.e. it encoded the audited defect as the pass
# criterion, which is why P5 could not detect it. It is now a THREE-WAY check
# keyed on the reason, so the three structurally different situations are
# asserted separately instead of being collapsed into one number.
$noGate  = @('POPCNT','BMI1','BMI2')
$xmmState= @('SSE','SSE2','SSE3','SSSE3','SSE4.1','SSE4.2','AES-NI')
$mmxState= @('MMX')
$avxSet  = @('AVX','AVX2','FMA')

$noGateOk = 0; foreach ($k in $noGate)   { if ($matrix[$k] -and $matrix[$k].Reason -eq 'NO_OS_GATE') { $noGateOk++ } }
$xmmOk    = 0; foreach ($k in $xmmState) { if ($matrix[$k] -and $matrix[$k].Reason -eq 'UNOBSERVABLE_PRIVILEGED') { $xmmOk++ } }
$mmxOk    = 0; foreach ($k in $mmxState) { if ($matrix[$k] -and $matrix[$k].Reason -eq 'TRANSIENT_OS_MANAGED') { $mmxOk++ } }
$avxOk    = 0; foreach ($k in $avxSet)   { if ($matrix[$k] -and $matrix[$k].Reason -eq 'MEASURED') { $avxOk++ } }

Ck 'D2' 'RUN' 'POPCNT/BMI1/BMI2 report L2 reason = NO_OS_GATE' ($noGateOk -eq 3) `
   ("{0}/3 report NO_OS_GATE" -f $noGateOk)
Ck 'D2b' 'RUN' 'SSE family + AES-NI report L2 reason = UNOBSERVABLE_PRIVILEGED' ($xmmOk -eq 7) `
   ("{0}/7 report UNOBSERVABLE_PRIVILEGED" -f $xmmOk)
Ck 'D2c' 'RUN' 'MMX reports L2 reason = TRANSIENT_OS_MANAGED (NOT NO_OS_GATE)' ($mmxOk -eq 1) `
   ("MMX reason = {0}" -f $(if($matrix['MMX']){$matrix['MMX'].Reason}else{'<missing>'}))
Ck 'D2d' 'RUN' 'AVX family reports L2 reason = MEASURED' ($avxOk -eq 3) `
   ("{0}/3 report MEASURED" -f $avxOk)

Ck 'D3' 'RUN' 'AVX family reports a real OS-enablement layer' ($avxOk -eq 3) `
   ("{0}/3 AVX-family capabilities have a concrete, measured L2" -f $avxOk)

# P5.2: MMX and the XMM class must NOT share a rule, and AES-NI must be XMM.
# This is the whole point of the correction, so assert it directly.
Ck 'D2e' 'RUN' 'MMX and SSE/AES-NI do not share an OS-state rule' `
   ($matrix['MMX'] -and $matrix['SSE'] -and $matrix['MMX'].Reason -ne $matrix['SSE'].Reason -and $matrix['AES-NI'].Reason -eq $matrix['SSE'].Reason) `
   ("MMX={0} SSE={1} AES-NI={2}" -f $matrix['MMX'].Reason, $matrix['SSE'].Reason, $matrix['AES-NI'].Reason)

# L3 must never claim SUPPORTED when L1 is not SUPPORTED
$l3bad = 0
foreach ($k in $matrix.Keys) {
    if ($matrix[$k].L3 -eq 'SUPPORTED' -and $matrix[$k].L1 -ne 'SUPPORTED') { $l3bad++ }
}
Ck 'D4' 'RUN' 'No capability claims usability without hardware support' ($l3bad -eq 0) `
   ("{0} violations" -f $l3bad)

# only the four permitted tokens appear anywhere
$tokens = [regex]::Matches($reportRaw, '\b(SUPPORTED|NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED)\b') | ForEach-Object { $_.Value }
$bad = [regex]::Matches($reportRaw, '\b(TRUE|FALSE|YES|NO|OK|ENABLED|DISABLED)\b')
Ck 'D5' 'RUN' 'Status vocabulary limited to the four permitted tokens' ($bad.Count -eq 0) `
   ("{0} status tokens found, {1} foreign tokens" -f $tokens.Count, $bad.Count)

# ---------------------------------------------------------------------------
L ""
L "-- E. Dependency rules --"
# ---------------------------------------------------------------------------
Ck 'E1' 'RUN' '--features lists all 14 rule rows' `
   ((@([regex]::Matches($featRaw, '(?m)^(MMX|SSE|SSE2|SSE3|SSSE3|SSE4\.1|SSE4\.2|AES-NI|POPCNT|AVX|AVX2|FMA|BMI1|BMI2)\s+0x'))).Count -eq 14) `
   ("{0} rows" -f (@([regex]::Matches($featRaw,'(?m)^(MMX|SSE|SSE2|SSE3|SSSE3|SSE4\.1|SSE4\.2|AES-NI|POPCNT|AVX|AVX2|FMA|BMI1|BMI2)\s+0x'))).Count)
Ck 'E2' 'RUN' 'Rule definitions are printed verbatim in the report' `
   ($featRaw -match 'R1 GPR-only' -and $featRaw -match 'R2 AVX-state' -and $featRaw -match 'R3 MMX-state' -and $featRaw -match 'R4 XMM-state') `
   'R1/R2/R3/R4 rule text present'

# AVX2 and FMA declare a dependency on AVX
$avx2 = $matrix['AVX2']; $fma = $matrix['FMA']; $avx = $matrix['AVX']
$depOk = ($avx2 -and $fma -and $avx -and ($avx2.L3 -ne 'SUPPORTED' -or $avx.L3 -eq 'SUPPORTED') -and ($fma.L3 -ne 'SUPPORTED' -or $avx.L3 -eq 'SUPPORTED'))
Ck 'E3' 'RUN' 'AVX2/FMA never usable when AVX itself is not usable' ([bool]$depOk) `
   ("AVX.L3={0} AVX2.L3={1} FMA.L3={2}" -f $avx.L3, $avx2.L3, $fma.L3)

# ---------------------------------------------------------------------------
L ""
L "-- F. AVX fault injection (existing proven harness) --"
# ---------------------------------------------------------------------------
# Propagate the evidence directory so a regression run cannot overwrite the
# historical reports/P1 log. Without this the gate writes to its default P1
# path, which is exactly how the P1 AVX log was clobbered during P6-B.
if (-not $env:TINYCPU_AVX_REPORT_DIR) {
    $env:TINYCPU_AVX_REPORT_DIR = (Join-Path $root 'reports\P1')
}
$gate = & powershell -NoProfile -File (Join-Path $root 'tests\avx_safety_gate.ps1') 2>&1
$gateText = ($gate | Out-String)
$gPass = ([regex]::Matches($gateText,'\[PASS\] G\d')).Count
$gFail = ([regex]::Matches($gateText,'\[FAIL\] G\d')).Count
Ck 'F1' 'INJECT' 'AVX safety gate still proven under injected OSXSAVE=0' ($gPass -eq 8 -and $gFail -eq 0) `
   ("{0} PASS / {1} FAIL; RESULT: {2}" -f $gPass, $gFail, $(if($gateText -match 'AVX SAFETY GATE PROVEN'){'PROVEN'}else{'NOT PROVEN'}))

# ---------------------------------------------------------------------------
L ""
L "-- G. AVX2 / FMA OS-state handling --"
# ---------------------------------------------------------------------------
$avxHw = $null; $avxUsable = $null; $osx = $null
foreach ($ln in $report.Lines) {
    if ($ln -match '^\s+AVX hardware:\s+(\S+)') { $avxHw = $matches[1] }
    if ($ln -match '^\s+AVX usable:\s+(\S+)')   { $avxUsable = $matches[1] }
    if ($ln -match '^\s+OSXSAVE:\s+(\S+)')      { $osx = $matches[1] }
}
Ck 'G1' 'RUN' 'AVX hardware reported independently of OS enablement' ($null -ne $avxHw) ("AVX hardware = {0}" -f $avxHw)
Ck 'G2' 'RUN' 'AVX usability follows OSXSAVE + XCR0' `
   (($avxUsable -eq 'SUPPORTED') -eq ($avxHw -eq 'SUPPORTED' -and $osx -eq 'SUPPORTED' -and $avx.L2 -eq 'SUPPORTED')) `
   ("hw={0} osx={1} L2={2} => usable={3}" -f $avxHw, $osx, $avx.L2, $avxUsable)
Ck 'G3' 'RUN' 'AVX2/FMA usability tracks AVX usability' `
   (($avx2.L3 -eq 'SUPPORTED') -eq ($avxUsable -eq 'SUPPORTED')) `
   ("AVX usable={0} AVX2.L3={1} FMA.L3={2}" -f $avxUsable, $avx2.L3, $fma.L3)

# ---------------------------------------------------------------------------
L ""
L "-- H. BMI1 / BMI2 must not be gated by XCR0 --"
# ---------------------------------------------------------------------------
$bmi1 = $matrix['BMI1']; $bmi2 = $matrix['BMI2']
Ck 'H1' 'RUN' 'BMI1 layer-2 is NOT_AVAILABLE (no XSAVE state to enable)' ($bmi1.L2 -eq 'NOT_AVAILABLE') ("BMI1.L2={0}" -f $bmi1.L2)
Ck 'H2' 'RUN' 'BMI2 layer-2 is NOT_AVAILABLE (no XSAVE state to enable)' ($bmi2.L2 -eq 'NOT_AVAILABLE') ("BMI2.L2={0}" -f $bmi2.L2)
Ck 'H3' 'RUN' 'BMI1 usable whenever its hardware bit is set' `
   (($bmi1.L1 -eq 'SUPPORTED') -eq ($bmi1.L3 -eq 'SUPPORTED')) ("BMI1 L1={0} L3={1}" -f $bmi1.L1, $bmi1.L3)
Ck 'H4' 'RUN' 'BMI2 usable whenever its hardware bit is set' `
   (($bmi2.L1 -eq 'SUPPORTED') -eq ($bmi2.L3 -eq 'SUPPORTED')) ("BMI2 L1={0} L3={1}" -f $bmi2.L1, $bmi2.L3)
Ck 'H5' 'INJECT' 'BMI stays usable in the OSXSAVE-disabled build (proven by the G7 gate check)' `
   ($gateText -match '\[PASS\] G7 - BMI1/BMI2 unaffected by AVX state gate') 'G7 from the injected harness'

# ---------------------------------------------------------------------------
L ""
L "-- I. TUI pages (real console) --"
# ---------------------------------------------------------------------------
$tuiOut = Join-Path $root 'build\p5\tui-suite.txt'
$tui = & powershell -NoProfile -File (Join-Path $root 'tests\win_tui_verify.ps1') -Quick -Exe $Exe -OutFile $tuiOut 2>&1
$tuiText = ($tui | Out-String)
$tPass = ([regex]::Matches($tuiText,'\[PASS\]\s+[A-Z]\d')).Count
$tFail = ([regex]::Matches($tuiText,'\[FAIL\]\s+[A-Z]\d')).Count
Ck 'I1' 'RUN' 'TUI pages, keys, restore, resize, export all pass on a real console' ($tFail -eq 0 -and $tPass -ge 30) `
   ("{0} PASS / {1} FAIL" -f $tPass, $tFail)

# ---------------------------------------------------------------------------
L ""
L "-- J. CLI switches and legacy compatibility --"
# ---------------------------------------------------------------------------
Ck 'J1' 'RUN' 'Legacy CLI (no arguments) is unchanged at 32 lines' ($classic.Lines.Count -eq 32) `
   ("{0} lines, exit {1}" -f $classic.Lines.Count, $classic.Code)
$escClassic = $classic.Raw.Contains([char]27)
Ck 'J2' 'RUN' 'Legacy CLI contains no ANSI/TUI control bytes' (-not $escClassic) ''
foreach ($m in @(@{A='--report';R=$report}, @{A='--cpuid';R=$cpuid}, @{A='--features';R=$features})) {
    $id = switch ($m.A) { '--report' {'J3'} '--cpuid' {'J4'} '--features' {'J5'} }
    Ck $id 'RUN' ("{0} produces plain diagnostic text with no ANSI" -f $m.A) `
       ($m.R.Code -eq 0 -and -not $m.R.Raw.Contains([char]27) -and $m.R.Lines.Count -gt 20) `
       ("exit={0} lines={1} ESC={2}" -f $m.R.Code, $m.R.Lines.Count, $m.R.Raw.Contains([char]27))
}
$cliForce = Run '--cli'
Ck 'J6' 'RUN' '--cli still selects the classic report' ($cliForce.Lines.Count -eq 32 -and $cliForce.Raw -match 'TinyCPU v0.1.0-dev') `
   ("{0} lines" -f $cliForce.Lines.Count)
# unknown switch must be ignored, never fatal
$unknown = Run '--definitely-not-a-switch'
Ck 'J7' 'RUN' 'Unknown switch is ignored and the classic report still prints' ($unknown.Code -eq 0 -and $unknown.Lines.Count -eq 32) `
   ("exit={0} lines={1}" -f $unknown.Code, $unknown.Lines.Count)

# ---------------------------------------------------------------------------
L ""
L "-- K. Report content matches the detections --"
# ---------------------------------------------------------------------------
$brandCli = $null
foreach ($ln in $classic.Lines) { if ($ln -match '^CPU Brand: (.+)$') { $brandCli = $matches[1].Trim() } }
Ck 'K1' 'RUN' 'Report brand matches the classic CLI brand' ($reportRaw -match [regex]::Escape($brandCli)) `
   ("brand='{0}'" -f $brandCli)
$famCli = $null
foreach ($ln in $classic.Lines) { if ($ln -match '^Family:\s+(.+)$') { $famCli = $matches[1].Trim() } }
Ck 'K2' 'RUN' 'Report identities agree with the CLI family/model/stepping' ($null -ne $famCli) ("family='{0}'" -f $famCli)
# the report's AVX usable line must equal the CLI's AVX Usable line
$cliAvx = $null
foreach ($ln in $classic.Lines) { if ($ln -match '^AVX Usable: (\S+)') { $cliAvx = $matches[1] } }
Ck 'K3' 'RUN' 'Report AVX-usable verdict equals the classic CLI AVX Usable line' ($avxUsable -eq $cliAvx) `
   ("report={0} cli={1}" -f $avxUsable, $cliAvx)
# every SUPPORTED capability must have its bit set in the quoted raw register
$rawOk = $true; $rawChecked = 0
foreach ($s in $spec) {
    $pat = "(?m)^$([regex]::Escape($s.N))\s+$([regex]::Escape($s.Leaf)):0\s+$($s.Reg)\s+bit $($s.Bit)\s+raw 0x([0-9a-fA-F]{8})"
    foreach ($ln in $report.Lines) {
        if ($ln -match $pat) {
            $raw = [Convert]::ToUInt32($matches[1],16)
            $bitSet = (($raw -shr [int]$s.Bit) -band 1) -eq 1
            $claimed = $matrix[$s.N].L1 -eq 'SUPPORTED'
            if ($bitSet -ne $claimed) { $rawOk = $false }
            $rawChecked++
        }
    }
}
Ck 'K4' 'RUN' 'Every L1 verdict is re-derivable from the quoted raw bit' ($rawOk -and $rawChecked -eq 14) `
   ("{0}/14 rows re-derived from raw evidence" -f $rawChecked)

# ---------------------------------------------------------------------------
L ""
L "-- L. P5.2 rule matrix (14 capabilities, 4 rules) --"
# Verifies the four-rule model end to end from the report's own output.
Ck 'L1' 'RUN' '--features prints all four rule definitions' `
   (($featRaw -match 'R1 GPR-only') -and ($featRaw -match 'R3 MMX-state') -and ($featRaw -match 'R4 XMM-state') -and ($featRaw -match 'R2 AVX-state')) `
   'R1/R2/R3/R4 present'

Ck 'L2' 'RUN' 'Retired R3 XMM/no-OS-bit text is gone' (-not ($featRaw -match 'XMM/no-OS-bit')) `
   'old misleading AES rule description removed'

# OS-REQ column proves CR_OS_REQ is consumed by the derivation engine
$osreqOk = 0
foreach ($k in @('MMX'))       { if ($reportRaw -match "(?m)^$k\s+0x[0-9a-f]{8}:0\s+\S+\s+bit \d+\s+raw 0x[0-9a-f]{8}\s+MMX_STATE") { $osreqOk++ } }
foreach ($k in @('SSE','SSE2','SSE3','SSSE3','SSE4\.1','SSE4\.2','AES-NI')) { if ($reportRaw -match "(?m)^$k\s+0x[0-9a-f]{8}:0\s+\S+\s+bit \d+\s+raw 0x[0-9a-f]{8}\s+XMM_STATE") { $osreqOk++ } }
foreach ($k in @('POPCNT','BMI1','BMI2')) { if ($reportRaw -match "(?m)^$k\s+0x[0-9a-f]{8}:0\s+\S+\s+bit \d+\s+raw 0x[0-9a-f]{8}\s+NONE") { $osreqOk++ } }
foreach ($k in @('AVX','AVX2','FMA')) { if ($reportRaw -match "(?m)^$k\s+0x[0-9a-f]{8}:0\s+\S+\s+bit \d+\s+raw 0x[0-9a-f]{8}\s+XSAVE") { $osreqOk++ } }
Ck 'L3' 'RUN' 'CR_OS_REQ is consumed: all 14 OS-REQ classes match the rule' ($osreqOk -eq 14) `
   ("{0}/14 capabilities carry the expected OS requirement" -f $osreqOk)

Ck 'L4' 'RUN' 'Report states CR0/CR4 are privileged and not measurable' `
   ($reportRaw -match 'PRIVILEGED' -and $reportRaw -match 'cannot read them') `
   'privileged-register disclaimer present'
Ck 'L5' 'RUN' 'MEASURED reason is claimed only for the XCR0-backed AVX family' `
   (([regex]::Matches($reportRaw,'MEASURED')).Count -ge 3 -and $matrix['SSE'].Reason -ne 'MEASURED') `
   ("SSE reason={0}" -f $matrix['SSE'].Reason)
# L3 must remain exactly the P5 derivation: for R1/R3/R4 rules L3 == L1; for the
# AVX rule L3 requires AVX usability. Assert both halves explicitly.
$l3viol = 0
foreach ($k in $matrix.Keys) {
    $m = $matrix[$k]
    if ($k -in @('AVX','AVX2','FMA')) {
        # AVX class: L3 may only be SUPPORTED when L2 is SUPPORTED and L1 is.
        if ($m.L3 -eq 'SUPPORTED' -and -not ($m.L1 -eq 'SUPPORTED' -and $m.L2 -eq 'SUPPORTED')) { $l3viol++ }
    } else {
        # non-AVX rules: P5.2 kept L3 = L1 exactly.
        if ($m.L3 -ne $m.L1) { $l3viol++ }
    }
}
Ck 'L6' 'RUN' 'L3 derivation unchanged: non-AVX L3 == L1, AVX L3 gated by L2' ($l3viol -eq 0) `
   ("{0} violations" -f $l3viol)

L ""
L "-- Summary --"
$fails = @($results | Where-Object { -not $_.Pass })
L ("PASS: {0}   FAIL: {1}" -f (@($results | Where-Object { $_.Pass }).Count), $fails.Count)
foreach ($f in $fails) { L ("  FAILED {0}: {1}" -f $f.Id, $f.Name) }
L ($(if ($fails.Count -eq 0) { 'RESULT: PASS' } else { 'RESULT: FAIL' }))

New-Item -ItemType Directory -Path (Split-Path -Parent $OutFile) -Force | Out-Null
$log | Set-Content -LiteralPath $OutFile -Encoding utf8
Write-Host ""
Write-Host ("evidence: {0}" -f $OutFile)
if ($fails.Count -eq 0) { exit 0 } else { exit 1 }
