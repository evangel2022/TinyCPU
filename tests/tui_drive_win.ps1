# =============================================================================
# TinyCPU - tests/tui_drive_win.ps1
# -----------------------------------------------------------------------------
# Drives the Windows TUI in a genuine conhost window and verifies behaviour.
#
# WHY THE PLUMBING IS THIS INVOLVED
#   The TUI only engages when BOTH stdin and stdout are console handles
#   (terr_available() calls GetConsoleMode on both). Consequences, all verified:
#
#     * piping stdin, or redirecting stdout, correctly keeps the program in CLI
#       mode - that is a required P4 property, not a bug;
#     * a harness whose own stdout is a pipe cannot hand console handles to a
#       child, so it must use CREATE_NEW_CONSOLE;
#     * after AttachConsole, the inherited std handles in the harness are stale
#       (GetConsoleMode on them fails), so the harness must re-open "CONIN$" and
#       "CONOUT$" to obtain VALID console handles before injecting input.
#
# Usage: pwsh -File tests/tui_drive_win.ps1
# Exit 0 = all assertions passed.
# =============================================================================

[CmdletBinding()]
param(
    [int]$WarmupMs = 1200,
    [int]$KeyDelayMs = 200
)

$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$exe  = Join-Path $root 'dist\p4\windows-x86_64\tinycpu.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw "missing $exe" }

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class TCon {
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool CreateProcessW(string app, string cmd, IntPtr pa, IntPtr ta,
        bool inherit, uint flags, IntPtr env, string dir, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool AttachConsole(uint pid);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool FreeConsole();
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern IntPtr CreateFileW(string name, uint access, uint share,
        IntPtr sec, uint disp, uint flags, IntPtr tmpl);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetStdHandle(int which, IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleMode(IntPtr h, out uint m);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool WriteConsoleInputW(IntPtr h, INPUT_RECORD[] r, uint len, out uint w);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool ReadConsoleOutputCharacterW(IntPtr h, StringBuilder sb, uint len, COORD c, out uint read);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleScreenBufferInfo(IntPtr h, out CSBI s);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool TerminateProcess(IntPtr h, uint c);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern uint WaitForSingleObject(IntPtr h, uint ms);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetExitCodeProcess(IntPtr h, out uint c);

    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct STARTUPINFO {
        public int cb; public string lpReserved, lpDesktop, lpTitle;
        public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
        public short wShowWindow, cbReserved2; public IntPtr lpReserved2;
        public IntPtr hStdInput, hStdOutput, hStdError;
    }
    [StructLayout(LayoutKind.Sequential)]
    public struct PROCESS_INFORMATION { public IntPtr hProcess, hThread; public uint pid, tid; }
    [StructLayout(LayoutKind.Sequential)] public struct COORD { public short X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct SMALL_RECT { public short L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] public struct CSBI {
        public COORD size; public COORD cursor; public ushort attr;
        public SMALL_RECT window; public COORD maxsize;
    }
    [StructLayout(LayoutKind.Sequential)] public struct CHU { public char c; }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct KEYEV { public int down; public ushort rep, vk, sc; public CHU u; public uint ctl; }
    [StructLayout(LayoutKind.Explicit, CharSet=CharSet.Unicode)]
    public struct INPUT_RECORD { [FieldOffset(0)] public ushort e; [FieldOffset(4)] public KEYEV k; }

    const uint GENERIC_READ_WRITE = 0xC0000000;
    const uint OPEN_EXISTING = 3;
    const uint CREATE_NEW_CONSOLE = 0x10;

    public static uint Launch(string exe, string dir, out IntPtr hp) {
        STARTUPINFO si = new STARTUPINFO();
        si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
        PROCESS_INFORMATION pi;
        if (!CreateProcessW(exe, null, IntPtr.Zero, IntPtr.Zero, false,
                            CREATE_NEW_CONSOLE, IntPtr.Zero, dir, ref si, out pi))
            throw new Exception("CreateProcessW failed err=" + Marshal.GetLastWin32Error());
        CloseHandle(pi.hThread);
        hp = pi.hProcess;
        return pi.pid;
    }

    // Re-open the attached console's real devices and install them as std handles.
    public static bool OpenConsoleDevices(out IntPtr hIn, out IntPtr hOut) {
        hIn  = CreateFileW("CONIN$",  GENERIC_READ_WRITE, 3, IntPtr.Zero, OPEN_EXISTING, 0, IntPtr.Zero);
        hOut = CreateFileW("CONOUT$", GENERIC_READ_WRITE, 3, IntPtr.Zero, OPEN_EXISTING, 0, IntPtr.Zero);
        if (hIn == new IntPtr(-1) || hOut == new IntPtr(-1)) return false;
        SetStdHandle(-10, hIn);
        SetStdHandle(-11, hOut);
        return true;
    }

    public static bool Push(IntPtr h, ushort vk, char ch) {
        var r = new INPUT_RECORD[2];
        for (int i = 0; i < 2; i++) {
            r[i].e = 1;                       // KEY_EVENT
            r[i].k.down = (i == 0) ? 1 : 0;
            r[i].k.rep = 1;
            r[i].k.vk = vk;
            r[i].k.u.c = ch;
        }
        uint w; return WriteConsoleInputW(h, r, 2, out w);
    }

    public static string Screen(IntPtr hOut, int rows, int cols) {
        CSBI s;
        if (!GetConsoleScreenBufferInfo(hOut, out s)) return "<no csbi>";
        StringBuilder all = new StringBuilder();
        int maxRow = Math.Min(rows, s.size.Y);
        for (int y = 0; y < maxRow; y++) {
            StringBuilder sb = new StringBuilder(cols);
            COORD c = new COORD(); c.X = 0; c.Y = (short)y;
            uint read;
            if (ReadConsoleOutputCharacterW(hOut, sb, (uint)cols, c, out read))
                all.AppendLine(sb.ToString().TrimEnd());
        }
        return all.ToString();
    }
}
'@ -ReferencedAssemblies System.Runtime.InteropServices

$results = New-Object System.Collections.Generic.List[object]
function Check($id, $name, [bool]$ok, $detail) {
    Write-Host ("[{0}] {1} - {2}" -f $(if($ok){'PASS'}else{'FAIL'}), $id, $name) -ForegroundColor $(if($ok){'Green'}else{'Red'})
    if ($detail) { Write-Host ("       {0}" -f $detail) -ForegroundColor DarkGray }
    $results.Add([pscustomobject]@{ Id=$id; Pass=$ok; Name=$name; Detail=$detail })
}

Write-Host "TinyCPU Windows TUI drive test (real console, CONIN$ re-open)"
Write-Host ""

$before = @(Get-Process tinycpu -ErrorAction SilentlyContinue | Select-Object -ExpandProperty Id)
$hp = [IntPtr]::Zero
$childPid = [TCon]::Launch($exe, $root, [ref]$hp)
Start-Sleep -Milliseconds $WarmupMs

$child = Get-Process -Id $childPid -ErrorAction SilentlyContinue
Check 'W1' 'TUI launched with its own console' ($null -ne $child) ("pid=$childPid")
if (-not $child) {
    Write-Host "RESULT: FAIL (process exited immediately - CLI fallback?)" -ForegroundColor Red
    exit 1
}
Check 'W2' 'TUI is running (not exited immediately)' (-not $child.HasExited) ("hasExited={0}" -f $child.HasExited)

[void][TCon]::FreeConsole()
$att = [TCon]::AttachConsole([uint32]$childPid)
$hIn = [IntPtr]::Zero; $hOut = [IntPtr]::Zero
$dev = if ($att) { [TCon]::OpenConsoleDevices([ref]$hIn, [ref]$hOut) } else { $false }
$mode = 0
$gm = if ($hIn -ne [IntPtr]::Zero) { [TCon]::GetConsoleMode($hIn, [ref]$mode) } else { $false }
Check 'W3' 'Attached to the TUI console with valid CONIN$ handle' ($att -and $dev -and $gm) `
      ("attach={0} devices={1} GetConsoleMode={2} mode=0x{3:X4}" -f $att, $dev, $gm, $mode)

# Capture the rendered screen as evidence that the TUI is really drawing.
$screen = [TCon]::Screen($hOut, 24, 100)
Write-Host ""
Write-Host "----- rendered screen -----"
Write-Host $screen
Write-Host "---------------------------"
Write-Host ""

$hasOverview = $screen -match 'CPU Overview'
$hasTabs     = $screen -match 'Overview' -and $screen -match 'Features' -and $screen -match 'Export'
Check 'W4' 'TUI rendered the Overview page with the page tab bar' ($hasOverview -and $hasTabs) `
      ("CPU Overview={0} tabbar={1}" -f $hasOverview, $hasTabs)

function Send-Token([string]$t) {
    switch -Regex ($t) {
        '^UP$'    { return [TCon]::Push($hIn, 0x26, [char]0) }
        '^DOWN$'  { return [TCon]::Push($hIn, 0x28, [char]0) }
        '^RIGHT$' { return [TCon]::Push($hIn, 0x27, [char]0) }
        '^LEFT$'  { return [TCon]::Push($hIn, 0x25, [char]0) }
        '^ESC$'   { return [TCon]::Push($hIn, 0x1B, [char]27) }
        '^F1$'    { return [TCon]::Push($hIn, 0x70, [char]0) }
        '^TAB$'   { return [TCon]::Push($hIn, 0x09, [char]9) }
        '^ENTER$' { return [TCon]::Push($hIn, 0x0D, [char]13) }
        '^.$'     { $c = $t.ToCharArray()[0]; return [TCon]::Push($hIn, [uint16][char]::ToUpper($c), $c) }
        default   { return $false }
    }
}

# Visit each page and confirm distinctive content appears.
$pageProof = @{}
foreach ($p in @(@('2','Instruction Set Capabilities'), @('3','CPUID Explorer'), @('4','System & Environment'), @('5','Export Diagnostic Report'), @('1','CPU Overview'))) {
    [void](Send-Token $p[0])
    Start-Sleep -Milliseconds 350
    $s = [TCon]::Screen($hOut, 24, 100)
    $pageProof[$p[0]] = ($s -match [regex]::Escape($p[1]))
}
$allPages = -not ($pageProof.Values -contains $false)
Check 'W5' 'All five pages render their page-specific content' $allPages `
      (($pageProof.GetEnumerator() | ForEach-Object { "p{0}={1}" -f $_.Key, $_.Value }) -join ' ')

# Navigation keys must not crash.
foreach ($k in @('DOWN','DOWN','UP','RIGHT','LEFT','F1','ESC','R','TAB')) {
    [void](Send-Token $k); Start-Sleep -Milliseconds 150
}
$child.Refresh()
Check 'W6' 'Survived arrows, F1 help, Esc, R redetect and Tab' (-not $child.HasExited) ("hasExited={0}" -f $child.HasExited)

# Quit.
[void](Send-Token 'q')
$exited = $child.WaitForExit(5000)
$code = if ($exited) { $child.ExitCode -band 0xFFFFFFFF } else { 0xFFFFFFFF }
Check 'W7' "Exited cleanly on 'q'" ($exited -and $code -eq 0) ("exited={0} code=0x{1:X8}" -f $exited, $code)

if (-not $child.HasExited) { $child.Kill(); $child.WaitForExit(2000) }
[void][TCon]::CloseHandle($hp)
[void][TCon]::FreeConsole()
Get-Process tinycpu -ErrorAction SilentlyContinue | Stop-Process -Force

$fails = @($results | Where-Object { -not $_.Pass })
Write-Host ""
Write-Host ("PASS: {0}   FAIL: {1}" -f (@($results | Where-Object { $_.Pass }).Count), $fails.Count)
if ($fails.Count -eq 0) { Write-Host "RESULT: PASS" -ForegroundColor Green; exit 0 }
Write-Host "RESULT: FAIL" -ForegroundColor Red
exit 1
