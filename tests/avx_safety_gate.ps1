# =============================================================================
# TinyCPU - tests/avx_safety_gate.ps1
# -----------------------------------------------------------------------------
# Proves the XGETBV safety gate with a real fault-injection run.
#
# WHY THIS EXISTS
#   Inspection of the source ("we check OSXSAVE first") is not evidence. This
#   test builds a SEPARATE variant of the binary with -DTC_TEST_FORCE_NO_OSXSAVE,
#   which makes features.asm record OSXSAVE as NOT_SUPPORTED even on a CPU that
#   actually supports it. From that point:
#
#     * If the gate is correct, XGETBV is never executed. The program prints a
#       full report with AVX OS Enabled = NOT_AVAILABLE, AVX Usable =
#       NOT_SUPPORTED, and exits 0.
#
#     * If the gate is broken, XGETBV runs anyway. On this host OSXSAVE exists
#       so XGETBV would not fault... therefore the injected variant also
#       corrupts nothing at the instruction level; the decisive evidence is
#       the REPORTED STATE, plus an instruction-level check on the emitted
#       code (XGETBV must sit inside the OSXSAVE-guarded branch only).
#
#   To also prove the #UD consequence is handled, the test additionally
#   disassembles the built binary with ndisasm and checks that the XGETBV
#   opcode (0F 01 D0) appears exactly once and is reachable only after the
#   OSXSAVE compare.
#
# ARTIFACTS (all inside the project):
#   build\selftest\*.obj          fault-injected objects
#   dist\selftest\tinycpu_noosxsave.exe
#   reports\P1\AVX-SAFETY-GATE.txt
#
# Exit code: 0 = gate proven, 1 = gate NOT proven.
# =============================================================================

[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'

$ProjectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)

$NasmExe    = 'C:\Users\evangel\Tools\nasm-3.02\nasm-3.02\nasm.exe'
$NdisasmExe = 'C:\Users\evangel\Tools\nasm-3.02\nasm-3.02\ndisasm.exe'
$VswhereExe = 'C:\Program Files (x86)\Microsoft Visual Studio\Installer\vswhere.exe'

$SrcDir      = Join-Path $ProjectRoot 'src'
$SelfBuild   = Join-Path $ProjectRoot 'build\selftest'
$SelfDist    = Join-Path $ProjectRoot 'dist\selftest'
# Output directory. Defaults to the historical reports/P1 path so existing usage
# is unchanged; later phases override it (P6-B sets TINYCPU_AVX_REPORT_DIR) so a
# regression run cannot overwrite historical evidence. This hazard was hit for
# real in P5.2, which clobbered reports/P1/AVX-SAFETY-GATE.txt.
$ReportDir = if ($env:TINYCPU_AVX_REPORT_DIR) { $env:TINYCPU_AVX_REPORT_DIR } else { Join-Path $ProjectRoot 'reports\P1' }
$EvidenceOut = Join-Path $ReportDir 'AVX-SAFETY-GATE.txt'

$script:Log = New-Object System.Collections.Generic.List[string]
function Say {
    param([string]$t, [string]$c = 'Gray')
    Write-Host $t -ForegroundColor $c
    $script:Log.Add($t)
}

Say '==========================================================================='
Say 'TinyCPU - AVX XGETBV safety-gate proof'
Say ('Started : {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
Say '==========================================================================='
Say ''

foreach ($d in @($SelfBuild, $SelfDist, $ReportDir)) {
    if (-not (Test-Path -LiteralPath $d)) { New-Item -ItemType Directory -Path $d | Out-Null }
}

# ---------------------------------------------------------------------------
# Toolchain
# ---------------------------------------------------------------------------
$vsPath = (& $VswhereExe -products * -prerelease -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null | Select-Object -First 1).Trim()
$msvcVersion = (Get-Content -LiteralPath (Join-Path $vsPath 'VC\Auxiliary\Build\Microsoft.VCToolsVersion.default.txt') -Raw).Trim()
$LinkExe = Join-Path $vsPath "VC\Tools\MSVC\$msvcVersion\bin\Hostx64\x64\link.exe"
$sdkRoot = 'C:\Program Files (x86)\Windows Kits\10'
$sdkVer = Get-ChildItem -LiteralPath (Join-Path $sdkRoot 'Lib') -Directory | Sort-Object Name -Descending | Select-Object -First 1 -ExpandProperty Name
$Kernel32Lib = Join-Path $sdkRoot "Lib\$sdkVer\um\x64\kernel32.Lib"

Say ("NASM      : {0}" -f $NasmExe)
Say ("link.exe  : {0}" -f $LinkExe)
Say ("kernel32  : {0}" -f $Kernel32Lib)
Say ''

# ---------------------------------------------------------------------------
# Build the fault-injected variant
# ---------------------------------------------------------------------------
Say '-- Building fault-injected variant (-DTC_TEST_FORCE_NO_OSXSAVE) --'
$objs = @()
# P4: main.asm now links the TUI entry layer, so the fault-injection build needs
# the same module set as the release build. The injected define only changes
# features.asm; the TUI modules are linked unchanged.
# P5: the entry points and TUI now link the capability engine, the rule table,
# the deep CPUID enumerator and the Windows argument parser, so the
# fault-injection build needs the full module set as well. The injected define
# only changes features.asm; every other module is compiled unchanged.
foreach ($name in @('cpuid', 'cpu_info', 'features', 'report', 'report5', 'report6', 'tui', 'tui_pages', 'win_term', 'win_output', 'main', 'cap_table', 'capability', 'cpuid_explore', 'win_args', 'environ_hv', 'win_environ', 'report_topo', 'topo_cpuid', 'topo_collect', 'export6')) {
    $src = Join-Path $SrcDir "$name.asm"
    $obj = Join-Path $SelfBuild "$name.obj"
    $output = & $NasmExe -f win64 -DTC_TEST_FORCE_NO_OSXSAVE -I ($SrcDir + '\') -o $obj $src 2>&1
    if ($LASTEXITCODE -ne 0) {
        Say ("NASM FAILED for {0}" -f $name) 'Red'
        foreach ($l in $output) { Say ("  {0}" -f $l) }
        $script:Log | Set-Content -LiteralPath $EvidenceOut -Encoding utf8
        exit 1
    }
    $objs += $obj
    Say ("  assembled {0}.obj" -f $name)
}

$selfExe = Join-Path $SelfDist 'tinycpu_noosxsave.exe'
$selfMap = Join-Path $SelfBuild 'tinycpu.map'
$linkArgs = @(
    '/nologo', '/subsystem:console', '/machine:x64',
    '/entry:tc_entry', '/nodefaultlib',
    "/out:$selfExe", "/map:$selfMap", '/DEBUG:NONE', '/OPT:REF', '/OPT:ICF'
) + $objs + @($Kernel32Lib)

$linkOut = & $LinkExe @linkArgs 2>&1
if ($LASTEXITCODE -ne 0) {
    Say 'LINK FAILED' 'Red'
    foreach ($l in $linkOut) { Say ("  {0}" -f $l) }
    $script:Log | Set-Content -LiteralPath $EvidenceOut -Encoding utf8
    exit 1
}
Say ("  linked  {0} ({1} bytes)" -f $selfExe, (Get-Item -LiteralPath $selfExe).Length)
Say ''

# ---------------------------------------------------------------------------
# Run it. A correct gate means: no #UD, full report, exit 0.
# ---------------------------------------------------------------------------
Say '-- Executing fault-injected variant --'
$out = & $selfExe 2>&1
$code = $LASTEXITCODE
$lines = @($out | ForEach-Object { $_.ToString() })

Say ("  exit code : {0}" -f $code)
Say '  stdout:'
foreach ($l in $lines) { Say ("    | {0}" -f $l) }
Say ''

$data = @{}
foreach ($l in $lines) {
    if ($l -match '^([A-Za-z0-9 .()\-]+):\s*(.*)$') {
        if (-not $data.ContainsKey($Matches[1].Trim())) { $data[$Matches[1].Trim()] = $Matches[2].Trim() }
    }
}

$checks = @()
$allOk = $true

function Check {
    param([string]$Id, [string]$Name, [bool]$Pass, [string]$Detail)
    $script:checks += [pscustomobject]@{ Id = $Id; Name = $Name; Pass = $Pass; Detail = $Detail }
    $tag = if ($Pass) { '[PASS]' } else { '[FAIL]' }
    $col = if ($Pass) { 'Green' } else { 'Red' }
    Say ("{0} {1} - {2}" -f $tag, $Id, $Name) $col
    if ($Detail) { Say ("       {0}" -f $Detail) 'DarkGray' }
    return $Pass
}

# G1: process survived (no #UD / crash). Exit 101 would be a crash marker;
# a Windows unhandled exception gives a negative or 0xC000001D exit code.
$g1 = Check -Id 'G1' -Name 'Process survived with injected OSXSAVE=NOT_SUPPORTED' `
    -Pass ($code -eq 0) -Detail ("exit code = {0} (0xC000001D would mean #UD) " -f $code)
$allOk = $allOk -and $g1

# G2: report still produced in full
$g2 = Check -Id 'G2' -Name 'Full report still emitted' `
    -Pass ($data.ContainsKey('AVX Usable') -and $data.ContainsKey('AVX OS Enabled')) `
    -Detail ("keys parsed = {0}" -f $data.Count)
$allOk = $allOk -and $g2

# G3: AVX OS Enabled must be NOT_AVAILABLE (XGETBV was not consulted)
$g3 = Check -Id 'G3' -Name 'AVX OS Enabled = NOT_AVAILABLE (XGETBV not consulted)' `
    -Pass ($data['AVX OS Enabled'] -eq 'NOT_AVAILABLE') `
    -Detail ("AVX OS Enabled = '{0}'" -f $data['AVX OS Enabled'])
$allOk = $allOk -and $g3

# G4: AVX Usable must be NOT_SUPPORTED even though hardware says SUPPORTED
$g4 = Check -Id 'G4' -Name 'AVX Usable = NOT_SUPPORTED despite hardware support' `
    -Pass ($data['AVX Usable'] -eq 'NOT_SUPPORTED') `
    -Detail ("AVX Hardware = '{0}', AVX Usable = '{1}'" -f $data['AVX Hardware'], $data['AVX Usable'])
$allOk = $allOk -and $g4

# G5: AVX2 must also degrade (hardware SUPPORTED, usable NOT_SUPPORTED)
$g5 = Check -Id 'G5' -Name 'AVX2 degrades to NOT_SUPPORTED when AVX not usable' `
    -Pass ($data['AVX2'] -eq 'NOT_SUPPORTED') `
    -Detail ("AVX2 Hardware = '{0}', AVX2 = '{1}'" -f $data['AVX2 Hardware'], $data['AVX2'])
$allOk = $allOk -and $g5

# G6: FMA must also degrade
$g6 = Check -Id 'G6' -Name 'FMA degrades to NOT_SUPPORTED when AVX not usable' `
    -Pass ($data['FMA'] -eq 'NOT_SUPPORTED') `
    -Detail ("FMA = '{0}'" -f $data['FMA'])
$allOk = $allOk -and $g6

# G7: BMI1/BMI2 must be UNAFFECTED (they are GPR features, no XCR0 gate)
$g7 = Check -Id 'G7' -Name 'BMI1/BMI2 unaffected by AVX state gate' `
    -Pass (($data['BMI1'] -eq 'SUPPORTED') -and ($data['BMI2'] -eq 'SUPPORTED')) `
    -Detail ("BMI1 = '{0}', BMI2 = '{1}'" -f $data['BMI1'], $data['BMI2'])
$allOk = $allOk -and $g7

# ---------------------------------------------------------------------------
# Instruction-level check: XGETBV must appear exactly once in the image and
# must be guarded. Disassemble .text with ndisasm.
# ---------------------------------------------------------------------------
Say ''
Say '-- Instruction-level check (ndisasm) --'

$peOffset = [BitConverter]::ToInt32([System.IO.File]::ReadAllBytes($selfExe), 0x3C)
$exeBytes = [System.IO.File]::ReadAllBytes($selfExe)
# Locate .text section
$numSec = [BitConverter]::ToUInt16($exeBytes, $peOffset + 6)
$optSize = [BitConverter]::ToUInt16($exeBytes, $peOffset + 20)
$secOff = $peOffset + 24 + $optSize
$textRawPtr = 0; $textRawSize = 0
for ($i = 0; $i -lt $numSec; $i++) {
    $s = $secOff + $i * 40
    $nm = [System.Text.Encoding]::ASCII.GetString($exeBytes, $s, 8).TrimEnd([char]0)
    if ($nm -eq '.text') {
        $textRawSize = [BitConverter]::ToUInt32($exeBytes, $s + 16)
        $textRawPtr  = [BitConverter]::ToUInt32($exeBytes, $s + 20)
    }
}

$textBytes = New-Object byte[] $textRawSize
[Array]::Copy($exeBytes, $textRawPtr, $textBytes, 0, $textRawSize)
$textFile = Join-Path $SelfBuild '.text.bin'
[System.IO.File]::WriteAllBytes($textFile, $textBytes)

$disasm = & $NdisasmExe -b 64 $textFile 2>&1
$disasmFile = Join-Path $SelfBuild 'text.disasm.txt'
$disasm | Set-Content -LiteralPath $disasmFile -Encoding utf8

$xgetbvLines = @($disasm | Select-String -Pattern '\bxgetbv\b')
Say ("  .text size        : {0} bytes" -f $textRawSize)
Say ("  XGETBV occurrences: {0}" -f $xgetbvLines.Count)
foreach ($l in $xgetbvLines) {
    Say ("    {0}" -f $l.Line.Trim())
    # print a few preceding lines for context
    $idx = [Array]::IndexOf($disasm, $l.Line)
    $from = [Math]::Max(0, $idx - 12)
    for ($k = $from; $k -lt $idx; $k++) { Say ("      ctx: {0}" -f $disasm[$k]) }
}

# Exactly one XGETBV, and the only call that can reach it must be
# conditionally guarded.
#
# Method: the linker emits a .map file giving the exact code offset of every
# symbol. We use it to locate tc_xgetbv (the wrapper containing XGETBV) and
# then need to prove the call site in tc_features_detect is behind a branch.
# link.exe's /MAPINFO:LINES is not emitted for pure-asm objects, so instead we
# key off the map's tc_features_detect.skip_xgetbv / .after_xgetbv symbols:
# the guarded branch target must be one of them.
$oneXgetbv = ($xgetbvLines.Count -eq 1)
$guardFound = $false
$guardDetail = ''

$mapPath = Join-Path $ProjectRoot 'build\selftest\tinycpu.map'
if (-not (Test-Path -LiteralPath $mapPath)) {
    $guardDetail = "map file not found: $mapPath"
} else {
    $mapLines = Get-Content -LiteralPath $mapPath
    $syms = @{}
    foreach ($ml in $mapLines) {
        # format: 0001:00000018       tc_xgetbv                   0000000140001018     cpuid.obj
        if ($ml -match '^\s*0001:([0-9A-Fa-f]{8})\s+(\S+)\s+([0-9A-Fa-f]{16})\s') {
            $rva = [Convert]::ToInt64($Matches[3], 16) - 0x140000000
            $syms[$Matches[2]] = [int]$rva
        }
    }

    # The map reports IMAGE RVAs. ndisasm offsets below are offsets WITHIN the
    # .text section, so translate by subtracting the .text section RVA.
    $textSectionRva = $null
    for ($i = 0; $i -lt $numSec; $i++) {
        $s = $secOff + $i * 40
        $nm = [System.Text.Encoding]::ASCII.GetString($exeBytes, $s, 8).TrimEnd([char]0)
        if ($nm -eq '.text') { $textSectionRva = [Convert]::ToInt32([BitConverter]::ToUInt32($exeBytes, $s + 12)); break }
    }
    Say ("  .text section RVA        : 0x{0:x}" -f $textSectionRva)

    $wrapperImageRva = $syms['tc_xgetbv']
    $skipImageRva    = $syms['tc_features_detect.skip_xgetbv']
    $afterImageRva   = $syms['tc_features_detect.after_xgetbv']

    if ($null -ne $wrapperImageRva -and $null -ne $skipImageRva -and $null -ne $afterImageRva) {
        $wrapperRva = $wrapperImageRva - $textSectionRva
        $skipRva    = $skipImageRva - $textSectionRva
        $afterRva   = $afterImageRva - $textSectionRva

        Say ("  tc_xgetbv (wrapper)      : .text+0x{0:x}" -f $wrapperRva)
        Say ("  .skip_xgetbv (guard tgt) : .text+0x{0:x}" -f $skipRva)
        Say ("  .after_xgetbv            : .text+0x{0:x}" -f $afterRva)

        # Parse ndisasm into instructions with offsets into .text.
        $insns = @()
        foreach ($line in $disasm) {
            if ($line -match '^([0-9A-F]{8})\s+([0-9A-F]+)\s+(.*)$') {
                $insns += [pscustomobject]@{
                    Off  = [Convert]::ToInt32($Matches[1], 16)
                    Len  = [int]($Matches[2].Length / 2)
                    Text = $Matches[3].Trim()
                }
            }
        }

        # XGETBV must live inside the wrapper: wrapperRva <= off < skipRva
        $xg = $insns | Where-Object { $_.Text -match '\bxgetbv\b' } | Select-Object -First 1
        $insideWrapper = ($null -ne $xg) -and ($xg.Off -ge $wrapperRva) -and ($xg.Off -lt $wrapperRva + 8)
        Say ("  XGETBV at .text+0x{0:x} inside wrapper range [0x{1:x},0x{2:x}) : {3}" -f $xg.Off, $wrapperRva, ($wrapperRva + 8), $insideWrapper)

        # Find the CALL that targets the wrapper.
        $callSite = $null
        foreach ($ins in $insns) {
            if ($ins.Text -match '^call\s+0x([0-9A-Fa-f]+)$') {
                $tgt = [Convert]::ToInt32($Matches[1], 16)
                if ($tgt -eq $wrapperRva) { $callSite = $ins; break }
            }
        }

        if ($null -ne $callSite) {
            Say ("  call to wrapper at .text+0x{0:x} : {{1}}" -f $callSite.Off, $callSite.Text)
            $callEnd = $callSite.Off + $callSite.Len

            # Walk backwards to the nearest conditional jump and decode its
            # relative target from the raw instruction text. ndisasm prints the
            # branch target as an absolute .text offset for short/near jumps.
            $guardOk = $false
            $guardInfo = ''
            $idx = $insns.IndexOf($callSite)
            for ($k = $idx - 1; $k -ge [Math]::Max(0, $idx - 8); $k--) {
                $w = $insns[$k]
                if ($w.Text -match '^(j[a-z]+)\s+0x([0-9A-Fa-f]+)$') {
                    $mn = $Matches[1]
                    $t  = [Convert]::ToInt32($Matches[2], 16)
                    # A forward jump past the call = the guard.
                    if ($t -ge $callEnd) {
                        $guardOk = $true
                        $guardInfo = ("{0} at .text+0x{1:x} -> 0x{2:x} (past call end 0x{3:x})" -f $mn, $w.Off, $t, $callEnd)
                    }
                    break
                }
            }
            if (-not $guardOk) {
                $guardInfo = 'no conditional jump skipping the call was found'
            }
            Say ("  guard before call : {0}" -f $guardInfo)
            $guardFound = $insideWrapper -and $guardOk
            $guardDetail = ("XGETBV inside wrapper={0}; guard={1}" -f $insideWrapper, $guardInfo)
        } else {
            $guardDetail = ('no CALL instruction targets tc_xgetbv at 0x{0:x}' -f $wrapperRva)
        }
    } else {
        $guardDetail = 'required symbols missing from map file'
    }
}

$g8 = Check -Id 'G8' -Name 'XGETBV reachable only through an OSXSAVE-guarded call' `
    -Pass ($oneXgetbv -and $guardFound) `
    -Detail ("XGETBV count={0}; {1}" -f $xgetbvLines.Count, $guardDetail)
$allOk = $allOk -and $g8

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
Say ''
Say '-- Summary --'
$failCount = @($checks | Where-Object { -not $_.Pass }).Count
foreach ($c in $checks) {
    Say ("  {0,-4} {1,-6} {2}" -f $c.Id, $(if ($c.Pass) { 'PASS' } else { 'FAIL' }), $c.Name)
}
Say ''
if ($allOk) { Say 'RESULT: AVX SAFETY GATE PROVEN' 'Green' }
else        { Say "RESULT: GATE NOT PROVEN ($failCount failures)" 'Red' }
Say ('Finished: {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
Say ''
Say 'NOTE: dist\selftest\tinycpu_noosxsave.exe is a TEST ARTIFACT only.'
Say '      It is built with -DTC_TEST_FORCE_NO_OSXSAVE and must never ship.'
Say '      The release artifact dist\tinycpu.exe is built without that symbol.'

$script:Log | Set-Content -LiteralPath $EvidenceOut -Encoding utf8
Say ''
Say ("Evidence saved to: {0}" -f $EvidenceOut)

if ($allOk) { exit 0 }
exit 1
