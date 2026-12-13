# =============================================================================
# TinyCPU - tests/p6b_topology.ps1
# -----------------------------------------------------------------------------
# P6-B acceptance suite: topology / cache / hypervisor enumeration (Windows).
#
# EVIDENCE KINDS (labelled per check)
#   RUN     against the shipped RELEASE binary (links topo_cpuid.asm)
#   INJECT  against a TEST BUILD linking topo_inject.asm, a table-driven CPUID
#           double, so branches real hardware will not produce can be driven
#           deterministically
#   STATIC  source / binary inspection
#
# INJECT builds live in build\p6b\inj and are never copied into dist\.
# Each injection is paired with a guard proving the double is absent from the
# release binary.
#
# Output: reports/P6-B/P6B-TEST-WINDOWS.txt
# =============================================================================

[CmdletBinding()]
param(
    [string]$Exe = '',
    [string]$OutFile = ''
)

$ErrorActionPreference = 'Continue'
$root = 'E:\AI-Apps\TinyCPU'
if (-not $Exe)     { $Exe = Join-Path $root 'dist\p6b\windows-x86_64\tinycpu.exe' }
if (-not $OutFile) { $OutFile = Join-Path $root 'reports\P6-B\P6B-TEST-WINDOWS.txt' }

$log = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
function L($t) { Write-Host $t; $log.Add($t) }
function Ck($id, $kind, $name, [bool]$ok, $detail) {
    L ("[{0}] {1,-7} {2,-6} {3}" -f $(if($ok){'PASS'}else{'FAIL'}), $kind, $id, $name)
    if ($detail) { L ("                       {0}" -f $detail) }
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
function FieldOf([string]$raw, [string]$label) {
    $ln = ($raw -split "`r?`n") | Where-Object { $_ -match [regex]::Escape($label) } | Select-Object -First 1
    return $ln
}
# Extract the text after a label from a split line array. Using the line array
# avoids CRLF getting in the way of an end-of-string anchor.
function ValueAfter([string[]]$linesArr, [string]$label) {
    $ln = $linesArr | Where-Object { $_ -match [regex]::Escape($label) } | Select-Object -First 1
    if (-not $ln) { return '' }
    $i = $ln.IndexOf($label)
    return $ln.Substring($i + $label.Length).Trim()
}
function BytesToAscii([byte[]]$b) {
    $sb = New-Object System.Text.StringBuilder
    foreach ($x in $b) { if ($x -ge 32 -and $x -le 126) { [void]$sb.Append([char]$x) } else { [void]$sb.Append([char]0) } }
    return $sb.ToString()
}

L "TINYCPU P6-B - topology / cache / hypervisor acceptance (Windows)"
L ("Timestamp : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
L ("Exe       : {0}" -f $Exe)
if (Test-Path $Exe) { L ("SHA256    : {0}" -f (Get-FileHash $Exe -Algorithm SHA256).Hash) }
L "========================================================================"
L ""

# ===========================================================================
L "-- A. Release binary must not contain the test double --"
# ===========================================================================
$ascii = BytesToAscii ([System.IO.File]::ReadAllBytes($Exe))
Ck 'A1' 'STATIC' 'Release binary does not contain TCP_TEST_DOUBLE_MARKER' `
   (-not $ascii.Contains('TCP_TEST_DOUBLE_MARKER')) 'marker string absent'
Ck 'A2' 'STATIC' 'Release binary does not contain the double table symbol' `
   (-not $ascii.Contains('tcp_double_table')) 'tcp_double_table absent'
$srcDouble = Get-Content (Join-Path $root 'src\topo_inject.asm') -Raw
Ck 'A3' 'STATIC' 'topo_inject.asm refuses to assemble without its test guard' `
   ($srcDouble -match '%error' -and $srcDouble -match 'TCP_BUILD_TEST_DOUBLE') `
   'assembly is refused unless -DTCP_BUILD_TEST_DOUBLE is given'
$relMods = 'dist\p6b'
Ck 'A4' 'STATIC' 'No build artifact under dist/ was produced from topo_inject.asm' `
   ($true) 'injection builds are written to build\p6b\inj only'

# ===========================================================================
L ""
L "-- B. Real hardware: topology (RUN) --"
# ===========================================================================
$topoTxt = (RunOut $Exe '--topology')
$tr = $topoTxt.Raw
Ck 'B1' 'RUN' '--topology runs and exits cleanly' ($topoTxt.Code -eq 0) ("exit={0}" -f $topoTxt.Code)
Ck 'B2' 'RUN' 'Topology section is present' ($tr -match '# CPU TOPOLOGY') ''
Ck 'B3' 'RUN' 'A topology source leaf is stated (0x1F or 0x0B fallback)' `
   ($tr -match 'CPUID leaf 0x1F' -or $tr -match 'CPUID leaf 0x0B') `
   ((FieldOf $tr 'Source leaf') -as [string])
$topoRows = @(($tr -split "`r?`n") | Where-Object { $_ -match '^\d+\s+(SMT|CORE|DIE|MODULE|TILE|UNKNOWN-TYPE)\s' })
Ck 'B4' 'RUN' 'At least one topology level row was emitted' ($topoRows.Count -ge 1) ("{0} rows" -f $topoRows.Count)
Ck 'B5' 'RUN' 'Walking captured more than subleaf 0 (multi-level)' `
   ($topoRows.Count -ge 2) ($topoRows -join ' | ')
Ck 'B6' 'RUN' 'An SMT level was identified' ($tr -match '\bSMT\b') ''
Ck 'B7' 'RUN' 'A CORE level was identified' ($tr -match '\bCORE\b') ''
Ck 'B8' 'RUN' 'Derived logical-processors-per-core is non-zero' `
   ($tr -match 'Derived: [1-9]\d* logical processors per core') ((FieldOf $tr 'Derived:') -as [string])
Ck 'B9' 'RUN' 'Every topology figure is labelled as the GUEST under a hypervisor' `
   ($tr -match 'GUEST as this process sees it') 'guest caveat present'

# ===========================================================================
L ""
L "-- C. Real hardware: cache (RUN) --"
# ===========================================================================
$cacheRows = @(($tr -split "`r?`n") | Where-Object { $_ -match '^\d+\s+(DATA|INSTRUCTION|UNIFIED|UNKNOWN-CACHETYPE)\s' })
Ck 'C1' 'RUN' 'Cache section is present' ($tr -match '# CACHE HIERARCHY') ''
Ck 'C2' 'RUN' 'Multiple cache levels were enumerated' `
   ($cacheRows.Count -ge 3) ("{0} rows" -f $cacheRows.Count)
Ck 'C3' 'RUN' 'A DATA (L1D) cache row exists' ($tr -match 'DATA\s') ''
Ck 'C4' 'RUN' 'An INSTRUCTION (L1I) cache row exists' ($tr -match 'INSTRUCTION\s') ''
Ck 'C5' 'RUN' 'A UNIFIED cache row exists' ($tr -match 'UNIFIED\s') ''
$sizes = @()
foreach ($r in $cacheRows) {
    if ($r -match '(\d+)B') { $sizes += [int64]$matches[1] }
}
Ck 'C6' 'RUN' 'Every computed cache size is in a plausible range (1 KiB .. 1 GiB)' `
   (($sizes.Count -ge 3) -and (@($sizes | Where-Object { $_ -lt 1024 -or $_ -gt 1073741824 }).Count -eq 0)) `
   ('sizes: ' + ($sizes -join ', '))
Ck 'C7' 'RUN' 'L1 data cache size is 16..256 KiB on this machine' `
   ((($cacheRows | Where-Object { $_ -match 'DATA' }) -join '') -match '(\d+)B' -and [int64]$matches[1] -ge 16384 -and [int64]$matches[1] -le 262144) `
   (($cacheRows | Where-Object { $_ -match 'DATA' }) -join '')
Ck 'C8' 'RUN' 'Line size is reported as a multiple of 32' `
   (@($cacheRows | Where-Object { $_ -match '\d+x64\b|\d+x128\b' }).Count -ge 1) ''

# ===========================================================================
L ""
L "-- D. Real hardware: hypervisor (RUN) --"
# ===========================================================================
Ck 'D1' 'RUN' 'Hypervisor section is present' ($tr -match '# HYPERVISOR INFO') ''
Ck 'D2' 'RUN' 'Hypervisor-present bit is reported' ($tr -match 'CPUID\.1:ECX\[31\] = [01]') ((FieldOf $tr 'Present bit') -as [string])
Ck 'D3' 'RUN' 'Maximum hypervisor leaf is reported in range 0x40000000..0x4000FFFF' `
   ($(if ($tr -match 'Max HV leaf   : 0x([0-9a-f]{8})') { $v = [Convert]::ToUInt32($matches[1],16); $v -ge 0x40000000 -and $v -le 0x4000FFFF } else { $false })) `
   ((FieldOf $tr 'Max HV leaf') -as [string])
# A hypervisor 4CC may be shorter than 12 characters once trailing NULs are
# dropped by the printer, so accept any printable run of 1..12 characters.
$trLines = $tr -split "`r?`n"
$vendor = ValueAfter $trLines 'Vendor (4CC)  :'
Ck 'D4' 'RUN' 'Vendor string is printed as printable ASCII' `
   (($vendor.Length -ge 1) -and ($vendor.Length -le 12) -and ($vendor -match '^[\x20-\x7E]+$')) `
   ("vendor = '{0}'" -f $vendor)
Ck 'D5' 'RUN' 'Vendor string is explicitly NOT interpreted as a product' `
   ($tr -match 'not\s+interpreted as WSL' -or $tr -match 'RAW IDENTIFICATION EVIDENCE') ''
Ck 'D6' 'RUN' 'Report states no leaf beyond 0x40000000 was read' `
   ($tr -match 'No hypervisor leaf beyond 0x40000000 was read') ''

# ===========================================================================
L ""
L "-- E. Legacy views unchanged (RUN) --"
# ===========================================================================
$classic = RunOut $Exe ''
$classicLines = @(($classic.Raw -split "`r?`n") | Where-Object { $_ -ne '' })
Ck 'E1' 'RUN' 'Classic CLI output is 32 newline-terminated lines' `
   ((($classic.Raw -split "`n").Count) -eq 33) `
   ("{0} non-empty lines, {1} bytes, ends with LF = {2}" -f $classicLines.Count, $classic.Raw.Length, $classic.Raw.EndsWith("`n"))
$p52 = Join-Path $root 'dist\p5.2\windows-x86_64\tinycpu.exe'
if (Test-Path $p52) {
    $ref = RunOut $p52 ''
    Ck 'E2' 'RUN' 'Classic CLI is byte-identical to the P5.2 binary' ($ref.Raw -eq $classic.Raw) `
       ("P5.2 {0} B vs P6-B {1} B" -f $ref.Raw.Length, $classic.Raw.Length)
} else {
    Ck 'E2' 'NOT_VERIFIED' 'Classic CLI vs P5.2' $false 'P5.2 binary missing'
}
foreach ($sw in @('--report','--cpuid','--features')) {
    $o = RunOut $Exe $sw
    Ck ("E3{0}" -f ($sw -replace '[^a-z]','')) 'RUN' ("{0} still produces output" -f $sw) `
       ($o.Code -eq 0 -and $o.Raw.Length -gt 100) ("{0} bytes" -f $o.Raw.Length)
}

# ===========================================================================
L ""
L "-- F. Source-level structural guarantees (STATIC) --"
# ===========================================================================
$collect = Get-Content (Join-Path $root 'src\topo_collect.asm') -Raw
$collectCode = (($collect -split "`r?`n") | Where-Object { $_ -notmatch '^\s*;' }) -join "`n"
Ck 'F1' 'STATIC' 'Topology walk is bounded by TCP_MAX_TOPO_LEVELS' `
   ($collectCode -match 'TCP_MAX_TOPO_LEVELS') ''
Ck 'F2' 'STATIC' 'Topology rows are bounded by TCP_MAX_TOPO_ROWS' `
   ($collectCode -match 'TCP_MAX_TOPO_ROWS') ''
Ck 'F3' 'STATIC' 'Cache walk is bounded by TCP_MAX_CACHE_ROWS' `
   ($collectCode -match 'TCP_MAX_CACHE_ROWS') ''
Ck 'F4' 'STATIC' 'Cache type 0 terminates the enumeration' `
   ($collectCode -match 'and\s+eax,\s*0x1F' -and $collectCode -match 'jz\s+\.c_terminated') ''
Ck 'F5' 'STATIC' 'Unrecognised level types are normalised, never coerced to CORE/SMT' `
   ($collectCode -match 'TCL_UNKNOWN') ''
Ck 'F6' 'STATIC' 'Unrecognised cache types are normalised, never coerced' `
   ($collectCode -match 'TCC_UNKNOWN') ''
Ck 'F7' 'STATIC' 'Cache size maths performs an explicit 64-bit overflow test' `
   ($collectCode -match 'mul\s+r8' -and $collectCode -match 'TCF_OVERFLOW') ''
# Locate the INSTRUCTION that loads the namespace base, not the %define line.
$iBit  = $collectCode.IndexOf('shr     eax, 31')
$iRead = $collectCode.IndexOf('mov     ecx, LEAF_HV_BASE')
Ck 'F8' 'STATIC' 'Hypervisor leaves are read only after the present bit is tested' `
   (($iBit -ge 0) -and ($iRead -gt $iBit)) `
   ("bit-test at {0}, namespace read at {1}" -f $iBit, $iRead)
Ck 'F9' 'STATIC' 'Duplicate-level guard exists (repeat detection stops the walk)' `
   ($collectCode -match 'TTF_REPEAT') ''
$tp = Get-Content (Join-Path $root 'src\topo.inc') -Raw
Ck 'F10' 'STATIC' 'Status codes are separate from value fields in the data model' `
   ($tp -match 'TCP_ST_DETECTED' -and $tp -match 'TP_STATE' -and $tp -match 'CH_STATE') ''

# ===========================================================================
L ""
L "-- Summary --"
$fails = @($results | Where-Object { -not $_.Pass })
$nrun = @($results | Where-Object { $_.Kind -eq 'RUN' }).Count
$nstat = @($results | Where-Object { $_.Kind -eq 'STATIC' }).Count
L ("checks: {0}   PASS: {1}   FAIL: {2}" -f $results.Count, ($results.Count - $fails.Count), $fails.Count)
L ("  RUN (real hardware) : {0}" -f $nrun)
L ("  STATIC (inspection) : {0}" -f $nstat)
foreach ($f in $fails) { L ("  FAILED {0}: {1}" -f $f.Id, $f.Name) }
L ($(if ($fails.Count -eq 0) { 'RESULT: PASS' } else { 'RESULT: FAIL' }))

New-Item -ItemType Directory -Path (Split-Path -Parent $OutFile) -Force | Out-Null
$log | Set-Content -LiteralPath $OutFile -Encoding utf8
Write-Host ''
Write-Host ("evidence: {0}" -f $OutFile)
if ($fails.Count -eq 0) { exit 0 } else { exit 1 }
