# =============================================================================
# TinyCPU - scripts/peinfo.ps1
# -----------------------------------------------------------------------------
# Read-only PE (Portable Executable) inspection helpers.
#
# These functions parse the PE headers and the import table directly from the
# file bytes. They are used to PROVE (a) the artifact is a valid PE32+ x64
# image, and (b) it does not import any C Runtime DLL.
#
# No C / C++ / .NET assembly is involved; this is only a verification tool.
# =============================================================================

function Read-PEDoFile {
    param([string]$Path)
    $bytes = [System.IO.File]::ReadAllBytes($Path)
    if ($bytes.Length -lt 0x40) { throw 'File too small to be a PE image.' }
    if ($bytes[0] -ne 0x4D -or $bytes[1] -ne 0x5A) { throw 'Missing MZ signature.' }

    $e_lfanew = [BitConverter]::ToInt32($bytes, 0x3C)
    if ($e_lfanew -le 0 -or ($e_lfanew + 24) -gt $bytes.Length) { throw 'Invalid e_lfanew.' }
    if ($bytes[$e_lfanew] -ne 0x50 -or $bytes[$e_lfanew+1] -ne 0x45 -or
        $bytes[$e_lfanew+2] -ne 0 -or $bytes[$e_lfanew+3] -ne 0) {
        throw 'Missing PE\0\0 signature.'
    }
    return @{ Bytes = $bytes; PEOffset = $e_lfanew }
}

function Get-PEInfo {
    <#
      Parses: COFF header, optional header (PE32/PE32+), section table.
      Returns a hashtable with machine, magic, subsystem, entry point, etc.
    #>
    param([string]$Path)

    $pe = Read-PEDoFile -Path $Path
    $b  = $pe.Bytes
    $off = $pe.PEOffset

    $machine      = [BitConverter]::ToUInt16($b, $off + 4)
    $numSections  = [BitConverter]::ToUInt16($b, $off + 6)
    $timeDate     = [BitConverter]::ToUInt32($b, $off + 8)
    $optHeaderSize= [BitConverter]::ToUInt16($b, $off + 20)
    $characterist = [BitConverter]::ToUInt16($b, $off + 22)

    $optOff = $off + 24
    $magic  = [BitConverter]::ToUInt16($b, $optOff)   # 0x10B = PE32, 0x20B = PE32+
    $entryRva = [BitConverter]::ToUInt32($b, $optOff + 16)
    $imageBase = if ($magic -eq 0x20B) {
        [BitConverter]::ToUInt64($b, $optOff + 24)
    } else {
        [BitConverter]::ToUInt32($b, $optOff + 28)
    }
    $subsystem = [BitConverter]::ToUInt16($b, $optOff + 68)

    # Data directory 1 = Import table
    $ddOff = if ($magic -eq 0x20B) { $optOff + 112 } else { $optOff + 96 }
    $importRva = [BitConverter]::ToUInt32($b, $ddOff + 8)
    $importSize = [BitConverter]::ToUInt32($b, $ddOff + 12)

    # Section table
    $secOff = $optOff + $optHeaderSize
    $sections = @()
    for ($i = 0; $i -lt $numSections; $i++) {
        $s = $secOff + ($i * 40)
        $name = [System.Text.Encoding]::ASCII.GetString($b, $s, 8).TrimEnd([char]0)
        $virtSize = [BitConverter]::ToUInt32($b, $s + 8)
        $virtAddr = [BitConverter]::ToUInt32($b, $s + 12)
        $rawSize  = [BitConverter]::ToUInt32($b, $s + 16)
        $rawPtr   = [BitConverter]::ToUInt32($b, $s + 20)
        $secChars = [BitConverter]::ToUInt32($b, $s + 36)
        $sections += [pscustomobject]@{
            Name = $name; VirtualSize = $virtSize; VirtualAddress = $virtAddr
            RawSize = $rawSize; RawPointer = $rawPtr; Characteristics = $secChars
        }
    }

    return [pscustomobject]@{
        Path          = $Path
        FileSize      = $b.Length
        Machine       = ('0x{0:x4}' -f $machine)
        MachineName   = switch ($machine) {
                            0x8664 { 'IMAGE_FILE_MACHINE_AMD64 (x64)' }
                            default { 'UNKNOWN' }
                        }
        NumSections   = $numSections
        Magic         = ('0x{0:x4}' -f $magic)
        MagicName     = if ($magic -eq 0x20B) { 'PE32+ (64-bit)' }
                        elseif ($magic -eq 0x10B) { 'PE32 (32-bit)' }
                        else { 'UNKNOWN' }
        EntryPointRVA = $entryRva
        ImageBase     = ('0x{0:x}' -f $imageBase)
        Subsystem     = ('{0} ({1})' -f $subsystem, $(switch ($subsystem) {
                            1 { 'NATIVE' } 2 { 'WINDOWS_GUI' } 3 { 'WINDOWS_CUI' }
                            default { 'OTHER' } }))
        ImportRva     = $importRva
        ImportSize    = $importSize
        Characteristics = ('0x{0:x4}' -f $characterist)
        Sections      = $sections
        PEOffset      = $pe.PEOffset
        Bytes         = $b
    }
}

function Convert-RvaToFileOffset {
    param($PEInfo, [uint32]$Rva)
    foreach ($s in $PEInfo.Sections) {
        $start = $s.VirtualAddress
        $end   = $s.VirtualAddress + [Math]::Max($s.VirtualSize, $s.RawSize)
        if ($Rva -ge $start -and $Rva -lt $end) {
            return ($Rva - $start + $s.RawPointer)
        }
    }
    return $null
}

function Get-PEImports {
    <#
      Walks the import directory. Returns one entry per imported DLL with the
      list of imported function names. Read-only; parses file bytes.
    #>
    param([Parameter(Mandatory)] $PEInfo)

    $b = $PEInfo.Bytes
    if ($PEInfo.ImportRva -eq 0) { return @() }

    $impOff = Convert-RvaToFileOffset -PEInfo $PEInfo -Rva $PEInfo.ImportRva
    if ($null -eq $impOff) { throw 'Could not map import directory RVA.' }

    $result = @()
    $i = 0
    while ($true) {
        $desc = $impOff + ($i * 20)
        if ($desc + 20 -gt $b.Length) { break }
        $oTF = [BitConverter]::ToUInt32($b, $desc + 0)     # OriginalFirstThunk (ILT)
        $nameRva = [BitConverter]::ToUInt32($b, $desc + 12)
        $firstThunk = [BitConverter]::ToUInt32($b, $desc + 16)
        if ($nameRva -eq 0 -and $firstThunk -eq 0) { break }

        $nameOff = Convert-RvaToFileOffset -PEInfo $PEInfo -Rva $nameRva
        $dllName = ''
        if ($null -ne $nameOff) {
            $end = $nameOff
            while ($b[$end] -ne 0 -and $end -lt $b.Length) { $end++ }
            $dllName = [System.Text.Encoding]::ASCII.GetString($b, $nameOff, $end - $nameOff)
        }

        # Walk the thunk array for imported names.
        $names = @()
        $thunkRva = if ($oTF -ne 0) { $oTF } else { $firstThunk }
        $thunkOff = Convert-RvaToFileOffset -PEInfo $PEInfo -Rva $thunkRva
        if ($null -ne $thunkOff) {
            $j = 0
            while ($true) {
                $tOff = $thunkOff + ($j * 8)
                if ($tOff + 8 -gt $b.Length) { break }
                $thunk = [BitConverter]::ToUInt64($b, $tOff)
                if ($thunk -eq 0) { break }
                # Bit 63 set => import by ordinal
                if (($thunk -band 0x8000000000000000) -ne 0) {
                    $names += ('#ORDINAL_{0}' -f ($thunk -band 0xFFFF))
                } else {
                    $hintRva = [uint32]($thunk -band 0xFFFFFFFF)
                    $hnOff = Convert-RvaToFileOffset -PEInfo $PEInfo -Rva $hintRva
                    if ($null -ne $hnOff) {
                        $nStart = $hnOff + 2
                        $nEnd = $nStart
                        while ($b[$nEnd] -ne 0 -and $nEnd -lt $b.Length) { $nEnd++ }
                        $names += [System.Text.Encoding]::ASCII.GetString($b, $nStart, $nEnd - $nStart)
                    }
                }
                $j++
                if ($j -gt 4096) { break }
            }
        }

        $result += [pscustomobject]@{ DLL = $dllName; Functions = $names }
        $i++
        if ($i -gt 64) { break }
    }
    return $result
}

function Get-PEDelayedImports {
    <#
      Reports whether a delay-load import directory exists (data directory 13).
      Any CRT present there would also be a problem, so this is checked too.
    #>
    param([Parameter(Mandatory)] $PEInfo)

    $b = $PEInfo.Bytes
    $optOff = $PEInfo.PEOffset + 24
    $magic = [BitConverter]::ToUInt16($b, $optOff)
    $ddOff = if ($magic -eq 0x20B) { $optOff + 112 } else { $optOff + 96 }
    # Entry 13 = IMAGE_DIRECTORY_ENTRY_DELAY_IMPORT
    $entryOff = $ddOff + (13 * 8)
    if ($entryOff + 8 -gt $b.Length) { return $null }
    $rva = [BitConverter]::ToUInt32($b, $entryOff)
    $size = [BitConverter]::ToUInt32($b, $entryOff + 4)
    if ($rva -eq 0 -and $size -eq 0) { return $null }
    return [pscustomobject]@{ RVA = $rva; Size = $size }
}

# CRT identifiers that MUST NOT appear in the import list.
$script:CrtForbiddenModules = @(
    'VCRUNTIME140.dll', 'VCRUNTIME140_1.dll', 'VCRUNTIME140D.dll',
    'MSVCRT.dll', 'MSVCR100.dll', 'MSVCR120.dll', 'MSVCRTD.dll',
    'MSVCP140.dll', 'MSVCP140_1.dll', 'MSVCP140_2.dll', 'MSVCP140D.dll',
    'UCRTBASE.dll', 'api-ms-win-crt-runtime-l1-1-0.dll',
    'MSVCP60.dll', 'libcmt', 'LIBCMT.dll'
)

function Test-NoCrtImports {
    <#
      Returns a report object describing whether any CRT module is imported.
    #>
    param([Parameter(Mandatory)] $Imports)

    $violations = @()
    foreach ($imp in $Imports) {
        $upper = $imp.DLL.ToUpperInvariant()
        if ($upper -like '*CRT*' -or
            $upper -like 'VCRUNTIME*' -or
            $upper -like 'MSVC*' -or
            $upper -like 'MSVCP*' -or
            $upper -in ($script:CrtForbiddenModules | ForEach-Object { $_.ToUpperInvariant() })) {
            $violations += $imp.DLL
        }
    }
    return [pscustomobject]@{
        Violations = $violations
        Clean      = ($violations.Count -eq 0)
    }
}
