# =============================================================================
# TinyCPU - tests/p6b_inject.ps1
# -----------------------------------------------------------------------------
# P6-B INJECTION suite. Drives the REAL production collector through branches
# that hardware will not produce on demand.
#
# METHOD
#   For each case the script rewrites tests/topo_inject_stub.asm with a CPUID
#   table, then links a TEST BINARY consisting of the UNMODIFIED release
#   sources with src/topo_cpuid.asm replaced by src/topo_inject.asm (the
#   table-driven double) plus the stub. Nothing else changes, so the collector
#   and the printer under test are exactly the shipped code.
#
#   Because the printer is the shipped one, every assertion is a plain text
#   match against --topology output - no bespoke emitter to get wrong.
#
# GUARDS THAT THE DOUBLE CANNOT REACH A RELEASE BUILD
#   G-a  topo_inject.asm contains %error unless -DTCP_BUILD_TEST_DOUBLE.
#   G-b  topo_inject.asm and topo_cpuid.asm both export tc_prov_cpuid, so a
#        release link that tried to include both would fail.
#   G-c  the stub defines TSTUB_MARKER; p6b_topology.ps1 asserts the release
#        binary does NOT contain it.
#
# Output: reports/P6-B/P6B-TEST-INJECT-WINDOWS.txt
# =============================================================================

[CmdletBinding()]
param([string]$OutFile = '')

$ErrorActionPreference = 'Continue'
$root = 'E:\AI-Apps\TinyCPU'
if (-not $OutFile) { $OutFile = Join-Path $root 'reports\P6-B\P6B-TEST-INJECT-WINDOWS.txt' }

$nasm = 'C:\Users\evangel\Tools\nasm-3.02\nasm-3.02\nasm.exe'
$vs   = 'C:\Program Files (x86)\Microsoft Visual Studio\18\BuildTools'
$link = Join-Path $vs 'VC\Tools\MSVC\14.52.37025\bin\Hostx64\x64\link.exe'
$k32  = 'C:\Program Files (x86)\Windows Kits\10\Lib\10.0.26100.0\um\x64\kernel32.Lib'
$inj  = Join-Path $root 'build\p6b\inj'
New-Item -ItemType Directory -Path $inj -Force | Out-Null

$RELEASE_MODS = @('cpuid','cpu_info','features','report','report5','report_topo',
                  'tui','tui_pages','win_term','win_output','main','cap_table',
                  'capability','cpuid_explore','win_args','environ_hv','win_environ',
                  'topo_collect', 'report6', 'export6', 'report5')

$log = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
function L($t) { Write-Host $t; $log.Add($t) }
function Ck($id, $name, [bool]$ok, $detail) {
    L ("[{0}] INJECT {1,-4} {2}" -f $(if($ok){'PASS'}else{'FAIL'}), $id, $name)
    if ($detail) { L ("                     {0}" -f ($detail -replace "`r?`n", ' / ')) }
    $results.Add([pscustomobject]@{ Id=$id; Pass=$ok; Name=$name })
}

L "TINYCPU P6-B - INJECTION suite (deterministic CPUID double)"
L ("Timestamp : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
L ("Double    : src/topo_inject.asm    (assembled with -DTCP_BUILD_TEST_DOUBLE)")
L ("Table     : tests/topo_inject_stub.asm  (rewritten per case)")
L ("Collector : src/topo_collect.asm  (unmodified production code)")
L ("Printer   : src/report_topo.asm   (unmodified production code)")
L ("Test dir  : {0}" -f $inj)
L "========================================================================"
L ""

# ---- build the release object set once -------------------------------------
$objs = @()
$buildOk = $true
foreach ($m in $RELEASE_MODS) {
    $o = Join-Path $inj "r_$m.obj"
    & $nasm -f win64 -I "$root\src\" -o $o (Join-Path $root "src\$m.asm") 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { L "  nasm FAILED: $m"; $buildOk = $false } else { $objs += $o }
}
$injectObj = Join-Path $inj 'topo_inject.obj'
& $nasm -f win64 -I "$root\src\" -DTCP_BUILD_TEST_DOUBLE -o $injectObj (Join-Path $root 'src\topo_inject.asm') 2>&1 | Out-Null
if ($LASTEXITCODE -ne 0) { L "  nasm FAILED: topo_inject"; $buildOk = $false }
$objs += $injectObj
L ("release objects: {0}/{1}   double: {2}" -f ($objs.Count - 1), $RELEASE_MODS.Count, $(if($buildOk){'ok'}else{'FAILED'}))
L ""

$stubSrc = Join-Path $root 'tests\topo_inject_stub.asm'
$stubOrig = Get-Content -LiteralPath $stubSrc -Raw

function BuildCase([string]$table) {
    # rewrite only the data line of the stub
    $t = $stubOrig -replace '(?m)^tstub_table: .*$', ('tstub_table:  db "{0}", 0' -f $table)
    Set-Content -LiteralPath $stubSrc -Value $t -Encoding utf8 -NoNewline
    $stubObj = Join-Path $inj 'stub.obj'
    & $nasm -f win64 -I "$root\src\" -o $stubObj $stubSrc 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { return $null }
    $exe = Join-Path $inj 'testbin.exe'
    if (Test-Path $exe) { Remove-Item $exe -Force }
    & $link /nologo /subsystem:console /machine:x64 /entry:tc_entry /nodefaultlib `
        "/out:$exe" @objs $stubObj $k32 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { return $null }
    return $exe
}

function RunTopo([string]$exe) {
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $exe
    $psi.Arguments = '--topology'
    $psi.RedirectStandardOutput = $true
    $psi.UseShellExecute = $false
    $p = [System.Diagnostics.Process]::Start($psi)
    $out = $p.StandardOutput.ReadToEnd()
    $p.WaitForExit(20000) | Out-Null
    return @{ Raw = $out; Code = $p.ExitCode }
}

if ($buildOk) {
    # =====================================================================
    L "-- Topology --"
    # =====================================================================
    $e = BuildCase 'max=0x20;1f=1;1f0=1,2,0x100,0;1f1=7,20,0x204,0;1f2=0,0,0,0'
    $r = RunTopo $e
    Ck 'T1' '0x1F available -> source 0x1F, two levels captured' `
       ($r.Raw -match 'CPUID leaf 0x1F' -and $r.Raw -match '\bSMT\b' -and $r.Raw -match '\bCORE\b') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'Source leaf|^\d+\s+(SMT|CORE)' }) -join ' / ')

    $e = BuildCase 'max=0x20;1f=0;0b=1;0b0=1,2,0x100,0;0b1=7,20,0x204,0;0b2=0,0,0,0'
    $r = RunTopo $e
    Ck 'T2' '0x1F unavailable -> falls back to leaf 0x0B' `
       ($r.Raw -match 'CPUID leaf 0x0B' -and $r.Raw -match 'fallback') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'Source leaf' }) -join '')

    $e = BuildCase 'max=0x20;1f=0;0b=0'
    $r = RunTopo $e
    Ck 'T3' 'both leaves unavailable -> NOT_AVAILABLE (no fabricated numbers)' `
       ($r.Raw -match 'Topology: NOT_AVAILABLE') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'Topology:' }) -join '')

    $e = BuildCase 'max=0x20;1f=1;1f0=1,2,0x100,0;1f1=7,20,0x204,0;1f2=0,0,0,0'
    $r = RunTopo $e
    $lvlRows = @(($r.Raw -split "`r?`n") | Where-Object { $_ -match '^\d+\s+(SMT|CORE|DIE|UNKNOWN-TYPE)' })
    Ck 'T4' 'multi-subleaf walk captures every level (more than subleaf 0)' `
       ($lvlRows.Count -ge 2) ("{0} rows" -f $lvlRows.Count)

    $e = BuildCase 'max=0x20;1f=1;1f0=1,2,0x100,0;1f1=9,20,99,0;1f2=0,0,0,0'
    $r = RunTopo $e
    Ck 'T5' 'unrecognised level type is shown as UNKNOWN-TYPE, never coerced' `
       ($r.Raw -match 'UNKNOWN-TYPE') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match '^\d+\s' }) -join ' / ')

    # 20 distinct levels -> must stop at the hard cap
    $many = 'max=0x20;1f=1;'
    for ($i = 0; $i -lt 20; $i++) { $many += ("1f{0}={1},{2},{3},0;" -f $i, (1 + $i), (2 + $i), (256 + $i)) }
    $e = BuildCase $many
    $r = RunTopo $e
    $capRows = @(($r.Raw -split "`r?`n") | Where-Object { $_ -match '^\d+\s+(SMT|CORE|DIE|MODULE|TILE|UNKNOWN-TYPE)' })
    Ck 'T6' 'subleaf cap enforced: rows never exceed TCP_MAX_TOPO_ROWS (16)' `
       ($capRows.Count -le 16 -and $capRows.Count -ge 1 -and $r.Code -eq 0) `
       ("{0} rows emitted, exit={1}" -f $capRows.Count, $r.Code)

    # duplicate consecutive levels
    $e = BuildCase 'max=0x20;1f=1;1f0=1,2,0x100,0;1f1=7,20,0x204,0;1f2=7,20,0x204,0;1f3=0,0,0,0'
    $r = RunTopo $e
    Ck 'T7' 'duplicate levels do not loop forever (process terminates)' `
       ($r.Code -eq 0) ("exit={0}" -f $r.Code)

    # terminator immediately (EBX=0 style: first subleaf width 0)
    $e = BuildCase 'max=0x20;1f=1;1f0=0,0,0,0;0b=0'
    $r = RunTopo $e
    Ck 'T8' 'all-zero first subleaf terminates cleanly' `
       ($r.Code -eq 0) ("exit={0}" -f $r.Code)

    # =====================================================================
    L ""
    L "-- Cache --"
    # =====================================================================
    # L1D 48K, L1I 32K, L2 2M, L3 24M then type 0
    $e = BuildCase 'max=0x20;04=1;040=0xfc004121,0x02c0003f,0x0000003f,0;041=0xfc004122,0x01c0003f,0x0000003f,0;042=0xfc01c143,0x03c0003f,0x000007ff,0;043=0xfc1fc163,0x02c0003f,0x00007fff,0;044=0,0,0,0'
    $r = RunTopo $e
    $cRows = @(($r.Raw -split "`r?`n") | Where-Object { $_ -match '^\d+\s+(DATA|INSTRUCTION|UNIFIED|UNKNOWN-CACHETYPE)' })
    Ck 'C1' 'multi-level cache enumerated (4 levels)' ($cRows.Count -eq 4) ("{0} rows" -f $cRows.Count)
    Ck 'C2' 'cache sizes match the CPUID formula exactly' `
       ($r.Raw -match '49152B' -and $r.Raw -match '32768B' -and $r.Raw -match '2097152B' -and $r.Raw -match '25165824B') `
       (($cRows | ForEach-Object { ($_ -split '\s+')[2] }) -join ', ')
    Ck 'C3' 'cache type 0 terminates the enumeration (no phantom 5th row)' `
       ($cRows.Count -eq 4) ''
    Ck 'C4' 'DATA / INSTRUCTION / UNIFIED all distinguished' `
       ($r.Raw -match '\bDATA\b' -and $r.Raw -match '\bINSTRUCTION\b' -and $r.Raw -match '\bUNIFIED\b') ''

    $e = BuildCase 'max=0x20;04=1;040=0x00000007,0x02c0003f,0x0000003f,0;041=0,0,0,0'
    $r = RunTopo $e
    Ck 'C5' 'unrecognised cache type is shown as UNKNOWN-CACHETYPE, never coerced' `
       ($r.Raw -match 'UNKNOWN-CACHETYPE') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match '^\d+\s' }) -join ' / ')

    $e = BuildCase 'max=0x20;04=1;040=0,0,0,0'
    $r = RunTopo $e
    Ck 'C6' 'no cache information -> NOT_AVAILABLE' `
       ($r.Raw -match 'Cache   : NOT_AVAILABLE') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'Cache   :' }) -join '')

    $e = BuildCase 'max=0x2;04=1;040=0xfc004121,0x02c0003f,0x0000003f,0'
    $r = RunTopo $e
    Ck 'C7' 'leaf 0x04 above declared max basic is never queried' `
       ($r.Raw -match 'Cache   : NOT_AVAILABLE') 'max=0x2 forces refusal'

    # overflow: ways=1023, partitions=1023, line=4096, sets=0xFFFFFFFF+1
    $e = BuildCase 'max=0x20;04=1;040=0x00000021,0xFFC00FFF,0xFFFFFFFF,0;041=0,0,0,0'
    $r = RunTopo $e
    Ck 'C8' 'size arithmetic overflow prints "undefined", not a bogus byte count' `
       ($r.Raw -match 'undefined') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'undefined' }) -join '')

    # =====================================================================
    L ""
    L "-- Hypervisor --"
    # =====================================================================
    # present + vendor "KVMKVMKVM" (EBX='KVMK', ECX='VMKV', EDX='MKVM')
    $e = BuildCase 'max=0x20;1=1;ecx=0x80000000;40=1;40r=0x40000010,0x4b4d564b,0x4d564b4b,0x564b4b4d'
    $r = RunTopo $e
    Ck 'H1' 'present bit set + usable vendor -> DETECTED with 4CC' `
       ($r.Raw -match 'State         : DETECTED' -and $r.Raw -match 'Present bit   : CPUID\.1:ECX\[31\] = 1' -and $r.Raw -match 'Vendor \(4CC\)  : [\x20-\x7E]{1,12}') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'State|Vendor' }) -join ' / ')

    # present bit CLEAR -> namespace must not be consulted
    $e = BuildCase 'max=0x20;1=1;ecx=0x00000000;40=1;40r=0x40000010,0x4b4d564b,0x4d564b4b,0x564b4b4d'
    $r = RunTopo $e
    Ck 'H2' 'present bit clear -> NOT_DETECTED and the namespace is NOT read' `
       ($r.Raw -match 'NOT_DETECTED' -and $r.Raw -match 'Present bit   : CPUID\.1:ECX\[31\] = 0' -and $r.Raw -match 'Max HV leaf   : 0x00000000') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'State|Max HV' }) -join ' / ')

    # present, all-zero vendor
    $e = BuildCase 'max=0x20;1=1;ecx=0x80000000;40=1;40r=0x40000010,0,0,0'
    $r = RunTopo $e
    Ck 'H3' 'present but unusable vendor -> HV_UNIDENTIFIED' `
       ($r.Raw -match 'HV_UNIDENTIFIED') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'State' }) -join '')

    # unprintable vendor
    $e = BuildCase 'max=0x20;1=1;ecx=0x80000000;40=1;40r=0x40000010,0x01020304,0x05060708,0x090a0b0c'
    $r = RunTopo $e
    Ck 'H4' 'unprintable vendor 4CC -> HV_UNIDENTIFIED' `
       ($r.Raw -match 'HV_UNIDENTIFIED') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'State' }) -join '')

    # implausible namespace bound (max leaf < 0x40000000)
    $e = BuildCase 'max=0x20;1=1;ecx=0x80000000;40=1;40r=0x00000010,0x4b4d564b,0x4d564b4b,0x564b4b4d'
    $r = RunTopo $e
    Ck 'H5' 'implausible namespace bound -> HV_UNIDENTIFIED (refuses to interpret)' `
       ($r.Raw -match 'HV_UNIDENTIFIED') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'State' }) -join '')

    # max basic leaf 0 -> nothing can be asked
    $e = BuildCase 'max=0x0;1=0'
    $r = RunTopo $e
    Ck 'H6' 'max basic leaf 0 -> UNKNOWN, nothing read' `
       ($r.Raw -match 'State         : UNKNOWN' -and $r.Raw -match 'Present bit   : CPUID\.1:ECX\[31\] = 0') `
       (($r.Raw -split "`r?`n" | Where-Object { $_ -match 'State|Present bit' }) -join ' / ')
}

# restore the stub to its shipped default so the tree is left consistent
Set-Content -LiteralPath $stubSrc -Value $stubOrig -Encoding utf8 -NoNewline

L ""
L "-- Summary --"
$fails = @($results | Where-Object { -not $_.Pass })
L ("injection checks: {0}   PASS: {1}   FAIL: {2}" -f $results.Count, ($results.Count - $fails.Count), $fails.Count)
L "Every check above ran against the UNMODIFIED production collector and printer,"
L "with only the CPUID provider replaced by the table-driven double."
foreach ($f in $fails) { L ("  FAILED {0}: {1}" -f $f.Id, $f.Name) }
L ($(if ($fails.Count -eq 0 -and $buildOk) { 'RESULT: PASS' } else { 'RESULT: FAIL' }))

New-Item -ItemType Directory -Path (Split-Path -Parent $OutFile) -Force | Out-Null
$log | Set-Content -LiteralPath $OutFile -Encoding utf8
Write-Host ''
Write-Host ("evidence: {0}" -f $OutFile)
if ($fails.Count -eq 0 -and $buildOk) { exit 0 } else { exit 1 }
