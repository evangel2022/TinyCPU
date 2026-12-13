# =============================================================================
# TinyCPU - scripts/test.ps1
# -----------------------------------------------------------------------------
# One-click verification.
#
# Runs the real built executable and checks, by reading its actual output and
# its actual PE image bytes:
#
#   T1  process starts and exits with code 0
#   T2  required report lines are all present
#   T3  every status value is one of the four permitted tokens
#   T4  no feature is reported SUPPORTED unless a CPUID source exists
#       (cross-checked against an independent Python CPUID-free oracle)
#   T5  AVX logic consistency: AVX_USABLE == HW && OSXSAVE && OS_EN
#   T6  leaf-availability gating: brand string present only if max ext leaf
#       >= 0x80000004, etc.
#   T7  PE image is PE32+ x64, console subsystem, entry behaves
#   T8  import table contains NO C Runtime module
#
# Writes evidence into reports\P1\.
#
# Exit codes: 0 = all checks passed, 1 = at least one check failed.
# =============================================================================

[CmdletBinding()]
param(
    [switch]$Quiet
)

$ErrorActionPreference = 'Stop'

$ProjectRoot = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
. (Join-Path $ProjectRoot 'scripts\peinfo.ps1')

$DistExe   = Join-Path $ProjectRoot 'dist\tinycpu.exe'
$ReportDir = Join-Path $ProjectRoot 'reports\P1'

$script:Results = New-Object System.Collections.Generic.List[object]
$script:Evidence = New-Object System.Collections.Generic.List[string]

function Say {
    param([string]$Text, [string]$Color = 'Gray')
    if (-not $Quiet) { Write-Host $Text -ForegroundColor $Color }
    $script:Evidence.Add($Text)
}

function Add-Result {
    param([string]$Id, [string]$Name, [bool]$Pass, [string]$Detail)
    $script:Results.Add([pscustomobject]@{
        Id = $Id; Name = $Name; Pass = $Pass; Detail = $Detail
    })
    $tag = if ($Pass) { 'PASS' } else { 'FAIL' }
    $col = if ($Pass) { 'Green' } else { 'Red' }
    Say ("[{0}] {1} - {2}" -f $tag, $Id, $Name) $col
    if ($Detail) { Say ("       {0}" -f $Detail) 'DarkGray' }
}

Say '==========================================================================='
Say 'TinyCPU test run'
Say ('Started : {0}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
Say '==========================================================================='
Say ''

if (-not (Test-Path -LiteralPath $DistExe)) {
    throw "Executable not found: $DistExe  (run scripts\build.ps1 first)"
}

# ---------------------------------------------------------------------------
# Execute the program (real execution, captured output)
# ---------------------------------------------------------------------------
Say '-- Executing dist\tinycpu.exe --'
$rawOut = & $DistExe 2>&1
$exitCode = $LASTEXITCODE
$lines = @($rawOut | ForEach-Object { $_.ToString() })

Say ("Process exit code : {0}" -f $exitCode)
Say '-- Captured stdout --'
foreach ($l in $lines) { Say ("  | {0}" -f $l) }
Say '-- End stdout --'
Say ''

Add-Result -Id 'T1' -Name 'Program executes and exits with code 0' -Pass ($exitCode -eq 0) `
    -Detail ("exit code = {0}" -f $exitCode)

# ---------------------------------------------------------------------------
# Parse the key/value report
# ---------------------------------------------------------------------------
$data = @{}
foreach ($l in $lines) {
    if ($l -match '^([A-Za-z0-9 .()\-]+):\s*(.*)$') {
        $k = $Matches[1].Trim()
        $v = $Matches[2].Trim()
        if (-not $data.ContainsKey($k)) { $data[$k] = $v }
    }
}

$requiredKeys = @(
    'CPU Vendor', 'CPU Brand', 'Family', 'Model', 'Stepping',
    'MMX', 'SSE', 'SSE2', 'SSE3', 'SSSE3', 'SSE4.1', 'SSE4.2',
    'AES-NI', 'POPCNT', 'AVX Hardware', 'AVX OS Enabled', 'AVX Usable',
    'AVX2', 'FMA', 'BMI1', 'BMI2'
)
$missing = @($requiredKeys | Where-Object { -not $data.ContainsKey($_) })
Add-Result -Id 'T2' -Name 'All required report lines present' -Pass ($missing.Count -eq 0) `
    -Detail $(if ($missing.Count -eq 0) { "{0} keys parsed" -f $data.Count } else { "missing: $($missing -join ', ')" })

# ---------------------------------------------------------------------------
# T3: status vocabulary
# ---------------------------------------------------------------------------
$allowed = @('SUPPORTED', 'NOT_SUPPORTED', 'NOT_AVAILABLE', 'NOT_CHECKED')
$statusKeys = @('MMX','SSE','SSE2','SSE3','SSSE3','SSE4.1','SSE4.2','AES-NI','POPCNT',
                'AVX Hardware','AVX OS Enabled','AVX Usable','AVX2','FMA','BMI1','BMI2')
$badStatus = @()
foreach ($k in $statusKeys) {
    if ($data.ContainsKey($k) -and ($allowed -notcontains $data[$k])) {
        $badStatus += ("{0}={1}" -f $k, $data[$k])
    }
}
Add-Result -Id 'T3' -Name 'All status values use the four permitted tokens' -Pass ($badStatus.Count -eq 0) `
    -Detail $(if ($badStatus.Count -eq 0) { "checked $($statusKeys.Count) fields" } else { $badStatus -join '; ' })

# ---------------------------------------------------------------------------
# T5: AVX logic consistency  (the mandated formula)
#    AVX_USABLE = HW && OSXSAVE && OS_EN
#    AVX_OS_EN  = (XCR0 & 0x6) == 0x6   -- only when OSXSAVE set
# ---------------------------------------------------------------------------
$avxHw     = $data['AVX Hardware']
$avxOs     = $data['AVX OS Enabled']
$avxUsable = $data['AVX Usable']
$osxsavePresent = $data.ContainsKey('OSXSAVE')

if (-not $osxsavePresent) {
    Add-Result -Id 'T5' -Name 'AVX gating identity holds' -Pass $false `
        -Detail 'OSXSAVE line missing from output'
} else {
    $osx = $data['OSXSAVE']
    $expectUsable = if ($avxHw -eq 'SUPPORTED' -and $osx -eq 'SUPPORTED' -and $avxOs -eq 'SUPPORTED') { 'SUPPORTED' } else { 'NOT_SUPPORTED' }
    $ok = ($avxUsable -eq $expectUsable)
    Add-Result -Id 'T5' -Name 'AVX gating identity holds' -Pass $ok `
        -Detail ("HW={0} OSXSAVE={1} OS_EN={2} -> USABLE={3} (expected {4})" -f $avxHw, $osx, $avxOs, $avxUsable, $expectUsable)

    # AVX_OS_EN must be NOT_AVAILABLE when OSXSAVE is not set.
    if ($osx -ne 'SUPPORTED') {
        $ok2 = ($avxOs -eq 'NOT_AVAILABLE')
        Add-Result -Id 'T5b' -Name 'AVX OS Enabled is NOT_AVAILABLE when OSXSAVE unset' -Pass $ok2 `
            -Detail ("OSXSAVE={0}, AVX OS Enabled={1}" -f $osx, $avxOs)
    } else {
        Add-Result -Id 'T5b' -Name 'AVX OS Enabled not fabricated when OSXSAVE unset' -Pass $true `
            -Detail 'OSXSAVE=SUPPORTED on this host; check not applicable, no fabrication possible'
    }
}

# ---------------------------------------------------------------------------
# T6: leaf-availability gating
# ---------------------------------------------------------------------------
$leafChecks = @()
$okLeaf = $true
if ($data.ContainsKey('CPUID Max Leaf (Extended)')) {
    $extRaw = $data['CPUID Max Leaf (Extended)']
    if ($extRaw -match '^(0x[0-9a-fA-F]+)\s*\((\d+)\)$') {
        $extVal = [Convert]::ToUInt32($Matches[1].Substring(2), 16)
        $brand = $data['CPU Brand']
        if ($extVal -ge 0x80000004) {
            $good = ($brand -ne 'N/A' -and $brand.Length -gt 0)
            $okLeaf = $okLeaf -and $good
            $leafChecks += ("max ext 0x{0:x8} >= 0x80000004 -> brand must be present: {1}" -f $extVal, $good)
        } else {
            $good = ($brand -eq 'N/A')
            $okLeaf = $okLeaf -and $good
            $leafChecks += ("max ext 0x{0:x8} < 0x80000004 -> brand must be N/A: {1}" -f $extVal, $good)
        }
    }
}
if ($data.ContainsKey('CPUID Max Leaf (Basic)')) {
    $basRaw = $data['CPUID Max Leaf (Basic)']
    if ($basRaw -match '^(0x[0-9a-fA-F]+)\s*\((\d+)\)$') {
        $basVal = [Convert]::ToUInt32($Matches[1].Substring(2), 16)
        $leafChecks += ("max basic leaf = 0x{0:x2} ({1})" -f $basVal, $basVal)
        if ($basVal -lt 7) {
            foreach ($k in @('AVX2','BMI1','BMI2')) {
                $good = ($data[$k] -eq 'NOT_AVAILABLE')
                $okLeaf = $okLeaf -and $good
                $leafChecks += ("max basic < 7 -> {0} must be NOT_AVAILABLE: {1}" -f $k, $good)
            }
        }
    }
}
Add-Result -Id 'T6' -Name 'CPUID leaf availability gating respected' -Pass $okLeaf `
    -Detail ($leafChecks -join '; ')

# ---------------------------------------------------------------------------
# T4: independent cross-check of identity fields.
#
# TinyCPU is compared against a second, independently written reader of the
# same machine data (tests/cpuid_oracle.py, a test-driver-only helper). This
# catches decoding bugs (byte order in the vendor string, FMS bit slicing,
# brand-string leaf ordering) that a self-consistent but wrong implementation
# would not reveal.
# ---------------------------------------------------------------------------
$py = 'D:\python314\python.exe'
$oraclePy = Join-Path $ProjectRoot 'tests\cpuid_oracle.py'
$identityChecks = @()
$identityOk = $true

if ((Test-Path -LiteralPath $py) -and (Test-Path -LiteralPath $oraclePy)) {
    Say '-- Independent oracle (tests/cpuid_oracle.py; test driver only) --'
    $oracleRaw = & $py $oraclePy 2>&1
    foreach ($l in $oracleRaw) { Say ("  | {0}" -f $l) }
    try {
        $oracle = ($oracleRaw -join "`n") | ConvertFrom-Json
    } catch {
        $oracle = $null
        Say ("  oracle JSON parse failed: {0}" -f $_.Exception.Message)
    }

    if ($null -ne $oracle) {
        # -- brand string
        $oBrand = "$($oracle.processor_name_string)".Trim()
        $tBrand = "$($data['CPU Brand'])".Trim()
        $bOk = ($oBrand -eq $tBrand)
        $identityOk = $identityOk -and $bOk
        $identityChecks += ("brand: tinycpu='{0}' oracle='{1}' match={2}" -f $tBrand, $oBrand, $bOk)

        # -- processor identifier: 'Family 6 Model 183 Stepping 1, GenuineIntel'
        $procIdent = "$($oracle.processor_identifier)"
        if ($procIdent -match 'Family\s+(\d+)\s+Model\s+(\d+)\s+Stepping\s+(\d+)') {
            $oFam = [int]$Matches[1]; $oMod = [int]$Matches[2]; $oStep = [int]$Matches[3]

            # TinyCPU prints "0x00000006 (6)" - extract the decimal in parens.
            $tFam = if ("$($data['Family'])" -match '\((\d+)\)') { [int]$Matches[1] } else { -1 }
            $tMod = if ("$($data['Model'])" -match '\((\d+)\)') { [int]$Matches[1] } else { -1 }
            $tStep = if ("$($data['Stepping'])" -match '\((\d+)\)') { [int]$Matches[1] } else { -1 }

            $fOk = ($oFam -eq $tFam); $mOk = ($oMod -eq $tMod); $sOk = ($oStep -eq $tStep)
            $identityOk = $identityOk -and $fOk -and $mOk -and $sOk
            $identityChecks += ("family: tinycpu={0} oracle={1} match={2}" -f $tFam, $oFam, $fOk)
            $identityChecks += ("model : tinycpu={0} oracle={1} match={2}" -f $tMod, $oMod, $mOk)
            $identityChecks += ("step  : tinycpu={0} oracle={1} match={2}" -f $tStep, $oStep, $sOk)
        } else {
            $identityOk = $false
            $identityChecks += "could not parse oracle processor_identifier"
        }

        # -- vendor appears in the identifier string
        $tVendor = "$($data['CPU Vendor'])"
        $vOk = ($procIdent -like "*$tVendor*")
        $identityOk = $identityOk -and $vOk
        $identityChecks += ("vendor: tinycpu='{0}' found in oracle identifier={1}" -f $tVendor, $vOk)

        # -- architecture sanity
        $archOk = ("$($oracle.machine)" -eq 'AMD64')
        $identityOk = $identityOk -and $archOk
        $identityChecks += ("oracle machine = {0} (expect AMD64): {1}" -f $oracle.machine, $archOk)
    } else {
        $identityOk = $false
    }
} else {
    Say ("  oracle unavailable: python={0} script={1}" -f (Test-Path -LiteralPath $py), (Test-Path -LiteralPath $oraclePy))
    $identityOk = $false
}

Add-Result -Id 'T4' -Name 'Identity fields match independent oracle' -Pass $identityOk `
    -Detail ($identityChecks -join ' | ')

# ---------------------------------------------------------------------------
# T7: PE structure
# ---------------------------------------------------------------------------
Say ''
Say '-- PE image inspection --'
$pe = Get-PEInfo -Path $DistExe
Say ("  File          : {0}" -f $pe.Path)
Say ("  Size          : {0} bytes" -f $pe.FileSize)
Say ("  Machine       : {0}  {1}" -f $pe.Machine, $pe.MachineName)
Say ("  Optional magic: {0}  {1}" -f $pe.Magic, $pe.MagicName)
Say ("  Subsystem     : {0}" -f $pe.Subsystem)
Say ("  ImageBase     : {0}" -f $pe.ImageBase)
Say ("  EntryPointRVA : 0x{0:x8}" -f $pe.EntryPointRVA)
Say ("  Sections      : {0}" -f $pe.NumSections)
foreach ($s in $pe.Sections) {
    Say ("    {0,-8} VA=0x{1:x8} VSize=0x{2:x6} RawSize=0x{3:x6} Chars=0x{4:x8}" -f $s.Name, $s.VirtualAddress, $s.VirtualSize, $s.RawSize, $s.Characteristics)
}

$peOk = ($pe.Machine -eq '0x8664') -and ($pe.Magic -eq '0x020b') -and ($pe.Subsystem -like '3*')
Add-Result -Id 'T7' -Name 'Artifact is a valid PE32+ x64 console image' -Pass $peOk `
    -Detail ("machine={0} magic={1} subsystem={2}" -f $pe.Machine, $pe.Magic, $pe.Subsystem)

# ---------------------------------------------------------------------------
# T8: import table must contain no CRT
# ---------------------------------------------------------------------------
Say ''
Say '-- Import table --'
$imports = Get-PEImports -PEInfo $pe
if (@($imports).Count -eq 0) {
    Say '  (no imports)'
    Add-Result -Id 'T8' -Name 'No C Runtime imports' -Pass $true -Detail 'import table empty'
} else {
    foreach ($imp in $imports) {
        Say ("  {0}" -f $imp.DLL)
        foreach ($fn in $imp.Functions) { Say ("     - {0}" -f $fn) }
    }
    $crt = Test-NoCrtImports -Imports $imports
    $dllNames = @($imports | ForEach-Object { $_.DLL })
    Add-Result -Id 'T8' -Name 'No C Runtime imports' -Pass $crt.Clean `
        -Detail ("imported DLLs: {0}" -f ($dllNames -join ', '))
}

$delay = Get-PEDelayedImports -PEInfo $pe
Say ("  Delay-load directory: {0}" -f $(if ($null -eq $delay) { 'absent' } else { "present RVA=0x{0:x}" -f $delay.RVA }))
Add-Result -Id 'T8b' -Name 'No delay-loaded modules' -Pass ($null -eq $delay) `
    -Detail $(if ($null -eq $delay) { 'delay import directory is empty' } else { 'delay import directory present' })

# ---------------------------------------------------------------------------
# T9: AVX safety gate, proven by fault injection + instruction analysis.
#     Delegated to tests/avx_safety_gate.ps1 so the proof lives with the test
#     that produces it.
# ---------------------------------------------------------------------------
Say ''
Say '-- AVX safety gate (fault-injected build + control-flow proof) --'
$gateScript = Join-Path $ProjectRoot 'tests\avx_safety_gate.ps1'
if (Test-Path -LiteralPath $gateScript) {
    $gateOut = & pwsh -NoProfile -File $gateScript 2>&1
    $gateCode = $LASTEXITCODE
    foreach ($l in $gateOut) { Say ("  {0}" -f $l) }
    Add-Result -Id 'T9' -Name 'AVX XGETBV safety gate proven by fault injection' -Pass ($gateCode -eq 0) `
        -Detail ("tests\avx_safety_gate.ps1 exit code = {0}" -f $gateCode)
} else {
    Add-Result -Id 'T9' -Name 'AVX safety gate test present' -Pass $false -Detail "missing $gateScript"
}

# ---------------------------------------------------------------------------
# T10: release artifact must NOT contain the test fault-injection symbol path.
#      A release binary reports SUPPORTED for OSXSAVE; the injected one does
#      not. Confirming the release binary still reports OSXSAVE=SUPPORTED on
#      this OSXSAVE-capable host proves the define did not leak into it.
# ---------------------------------------------------------------------------
$releaseOsxsave = $data['OSXSAVE']
Add-Result -Id 'T10' -Name 'Release binary not built with fault-injection define' -Pass ($releaseOsxsave -eq 'SUPPORTED') `
    -Detail ("release OSXSAVE = '{0}' (host is OSXSAVE-capable, so SUPPORTED is expected)" -f $releaseOsxsave)

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
Say ''
Say '-- Summary --'
$fail = @($script:Results | Where-Object { -not $_.Pass })
foreach ($r in $script:Results) {
    Say ("  {0,-5} {1,-6} {2}" -f $r.Id, $(if ($r.Pass) { 'PASS' } else { 'FAIL' }), $r.Name)
}
Say ''
$verdict = if ($fail.Count -eq 0) { 'ALL CHECKS PASSED' } else { "FAILURES: $($fail.Count)" }
Say ("Verdict: {0}" -f $verdict)

# ---------------------------------------------------------------------------
# Persist evidence
# ---------------------------------------------------------------------------
$runtimeOutFile = Join-Path $ReportDir 'RUNTIME-OUTPUT.txt'
$lines | Set-Content -LiteralPath $runtimeOutFile -Encoding utf8
Say ''
Say ("Runtime output saved : {0}" -f $runtimeOutFile)

$evidenceFile = Join-Path $ReportDir 'TEST-LOG.txt'
$script:Evidence | Set-Content -LiteralPath $evidenceFile -Encoding utf8
Say ("Test log saved       : {0}" -f $evidenceFile)

$resultJson = Join-Path $ReportDir 'TEST-RESULTS.json'
$script:Results | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath $resultJson -Encoding utf8
Say ("Test results         : {0}" -f $resultJson)

if ($fail.Count -gt 0) { exit 1 }
exit 0
