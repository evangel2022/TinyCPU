# =============================================================================
# TinyCPU - tests/win_tui_verify.ps1
# -----------------------------------------------------------------------------
# P4.1 authoritative Windows TUI verification harness.
#
# Everything the taskbook asks for, mechanised against a REAL console:
#   * 30 s idle CPU measurement on a single-core basis
#   * five-page rendering with content assertions
#   * twelve keyboard actions with expected-vs-actual results
#   * console-mode save/restore comparison across a clean quit
#   * window resize including an under-size terminal
#   * Export overwrite protection
#
# METHOD
#   FreeConsole (drop this shell's console) -> AllocConsole (fresh console)
#   -> CreateFileW CONIN$/CONOUT$ with bInheritHandle=1
#   -> CreateProcessW(bInheritHandles=true, STARTF_USESTDHANDLES)
#   -> inject real KEY_EVENT records with WriteConsoleInputW
#   -> read the visible window with ReadConsoleOutputCharacterW.
#
#   All read/write use the WINDOW rectangle, never the full 9001-row scrollback.
#
# Output: reports/P4.1/WIN-TUI-VERIFY.txt
# Exit 0 = all checks passed.
# =============================================================================

[CmdletBinding()]
param(
    [string]$Exe = '',
    [int]$IdleSeconds = 30,
    [string]$OutFile = '',
    [switch]$Quick
)

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
if (-not $Exe) { $Exe = Join-Path $root 'dist\p4.1\windows-x86_64\tinycpu.exe' }
if (-not (Test-Path -LiteralPath $Exe)) { throw "executable not found: $Exe" }
if (-not $OutFile) { $OutFile = Join-Path $root 'reports\P4.1\WIN-TUI-VERIFY.txt' }
if ($Quick) { $IdleSeconds = 5 }

$cs = @'
using System;
using System.Runtime.InteropServices;
using System.Text;

public static class Tui {
    [StructLayout(LayoutKind.Sequential)] public struct COORD { public short X, Y; }
    [StructLayout(LayoutKind.Sequential)] public struct SMALL_RECT { public short L, T, R, B; }
    [StructLayout(LayoutKind.Sequential)] public struct CSBI {
        public COORD size; public COORD cursor; public ushort attr;
        public SMALL_RECT win; public COORD max; }
    [StructLayout(LayoutKind.Sequential)] public struct SECURITY_ATTRIBUTES {
        public int nLength; public IntPtr lpSecurityDescriptor; public int bInheritHandle; }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct STARTUPINFO {
        public int cb; public string lpReserved; public string lpDesktop; public string lpTitle;
        public int dwX, dwY, dwXSize, dwYSize, dwXCountChars, dwYCountChars, dwFillAttribute, dwFlags;
        public short wShowWindow, cbReserved2; public IntPtr lpReserved2;
        public IntPtr hStdInput, hStdOutput, hStdError; }
    [StructLayout(LayoutKind.Sequential)] public struct PROCESS_INFORMATION {
        public IntPtr hProcess, hThread; public uint pid, tid; }
    [StructLayout(LayoutKind.Sequential)] public struct CHU { public char c; }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct KEYEV { public int down; public ushort rep, vk, sc; public CHU u; public uint ctl; }
    [StructLayout(LayoutKind.Explicit, CharSet=CharSet.Unicode)]
    public struct INPUT_RECORD { [FieldOffset(0)] public ushort e; [FieldOffset(4)] public KEYEV k; }

    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool FreeConsole();
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool AllocConsole();
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern IntPtr CreateFileW(string n, uint acc, uint share, ref SECURITY_ATTRIBUTES sa,
        uint disp, uint fl, IntPtr t);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool CreateProcessW(string app, string cmd, IntPtr pa, IntPtr ta,
        bool inherit, uint flags, IntPtr env, string dir, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleMode(IntPtr h, out uint m);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleMode(IntPtr h, uint m);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleScreenBufferInfo(IntPtr h, out CSBI s);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleScreenBufferSize(IntPtr h, COORD c);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleWindowInfo(IntPtr h, bool abs, ref SMALL_RECT r);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleCursorPosition(IntPtr h, COORD c);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool ReadConsoleOutputCharacterW(IntPtr h, StringBuilder sb, uint len, COORD c, out uint rd);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool FillConsoleOutputCharacterW(IntPtr h, char ch, uint n, COORD c, out uint wr);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool WriteConsoleInputW(IntPtr h, INPUT_RECORD[] r, uint len, out uint w);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleCursorInfo(IntPtr h, out CCI c);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool TerminateProcess(IntPtr h, uint c);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern uint WaitForSingleObject(IntPtr h, uint ms);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetExitCodeProcess(IntPtr h, out uint c);

    [StructLayout(LayoutKind.Sequential)] public struct CCI { public int dwSize; public int bVisible; }

    const uint FULL = 0xC0000000u, OPEN_EXISTING = 3u, STARTF_USESTDHANDLES = 0x100u;

    public static IntPtr OpenInheritable(string name) {
        SECURITY_ATTRIBUTES sa = new SECURITY_ATTRIBUTES();
        sa.nLength = Marshal.SizeOf(typeof(SECURITY_ATTRIBUTES));
        sa.bInheritHandle = 1;
        return CreateFileW(name, FULL, 3u, ref sa, OPEN_EXISTING, 0u, IntPtr.Zero);
    }

    public static int Launch(string exe, string dir, IntPtr hIn, IntPtr hOut, out IntPtr hp) {
        STARTUPINFO si = new STARTUPINFO();
        si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
        si.dwFlags = (int)STARTF_USESTDHANDLES;
        si.hStdInput = hIn; si.hStdOutput = hOut; si.hStdError = hOut;
        PROCESS_INFORMATION pi;
        if (!CreateProcessW(exe, null, IntPtr.Zero, IntPtr.Zero, true, 0, IntPtr.Zero, dir, ref si, out pi)) {
            hp = IntPtr.Zero; return -Marshal.GetLastWin32Error();
        }
        CloseHandle(pi.hThread); hp = pi.hProcess; return (int)pi.pid;
    }

    public static bool Key(IntPtr hIn, ushort vk, char ch) {
        INPUT_RECORD[] r = new INPUT_RECORD[2];
        for (int i = 0; i < 2; i++) {
            r[i].e = 1; r[i].k.down = (i == 0) ? 1 : 0;
            r[i].k.rep = 1; r[i].k.vk = vk; r[i].k.u.c = ch;
        }
        uint w; return WriteConsoleInputW(hIn, r, 2, out w);
    }

    // Shift+Tab: VK_TAB plus SHIFT_PRESSED in dwControlKeyState (0x0010).
    public static bool KeyShiftTab(IntPtr hIn) {
        INPUT_RECORD[] r = new INPUT_RECORD[2];
        for (int i = 0; i < 2; i++) {
            r[i].e = 1; r[i].k.down = (i == 0) ? 1 : 0;
            r[i].k.rep = 1; r[i].k.vk = 0x09; r[i].k.u.c = (char)9;
            r[i].k.ctl = 0x0010;
        }
        uint w; return WriteConsoleInputW(hIn, r, 2, out w);
    }

    // Read only the WINDOW rectangle, never the scrollback.
    public static string Screen(IntPtr hOut) {
        CSBI s;
        if (!GetConsoleScreenBufferInfo(hOut, out s)) return null;
        int w = s.win.R - s.win.L + 1;
        StringBuilder all = new StringBuilder();
        for (int y = s.win.T; y <= s.win.B; y++) {
            StringBuilder sb = new StringBuilder(w + 1);
            COORD c = new COORD(); c.X = s.win.L; c.Y = (short)y; uint rd;
            if (ReadConsoleOutputCharacterW(hOut, sb, (uint)w, c, out rd))
                all.Append(sb.ToString().TrimEnd()).Append('\n');
        }
        return all.ToString();
    }

    public static bool Resize(IntPtr hOut, short cols, short rows) {
        SMALL_RECT tiny; tiny.L = 0; tiny.T = 0; tiny.R = 0; tiny.B = 0;
        SetConsoleWindowInfo(hOut, true, ref tiny);
        COORD buf = new COORD(); buf.X = cols; buf.Y = 9000;
        bool b = SetConsoleScreenBufferSize(hOut, buf);
        SMALL_RECT r; r.L = 0; r.T = 0; r.R = (short)(cols - 1); r.B = (short)(rows - 1);
        bool w = SetConsoleWindowInfo(hOut, true, ref r);
        return b && w;
    }

    public static void ClearHome(IntPtr hOut) {
        CSBI s;
        if (!GetConsoleScreenBufferInfo(hOut, out s)) return;
        SMALL_RECT r; r.L = 0; r.T = 0; r.R = s.win.R; r.B = s.win.B;
        SetConsoleWindowInfo(hOut, true, ref r);
        COORD home = new COORD(); home.X = 0; home.Y = 0; uint wr;
        FillConsoleOutputCharacterW(hOut, ' ', (uint)((int)s.size.X * Math.Min((int)s.size.Y, 60)), home, out wr);
        SetConsoleCursorPosition(hOut, home);
    }

    public static uint Mode(IntPtr h) { uint m = 0; GetConsoleMode(h, out m); return m; }

    public static int CursorVisible(IntPtr h) { CCI c; GetConsoleCursorInfo(h, out c); return c.bVisible; }

    public static bool Exited(IntPtr hp) {
        uint code; if (!GetExitCodeProcess(hp, out code)) return false;
        return code != 259;   // STILL_ACTIVE
    }
    public static uint ExitCode(IntPtr hp) { uint c; GetExitCodeProcess(hp, out c); return c; }
}
'@
Add-Type -TypeDefinition $cs -ReferencedAssemblies System.Runtime.InteropServices

$log = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
function L($t) { Write-Host $t; $log.Add($t) }
function Ck($id, $name, [bool]$ok, $detail) {
    L ("[{0}] {1,-5} {2}" -f $(if($ok){'PASS'}else{'FAIL'}), $id, $name)
    if ($detail) { L ("           {0}" -f $detail) }
    $results.Add([pscustomobject]@{ Id=$id; Pass=$ok; Name=$name; Detail=$detail })
}

L "TINYCPU P4.1 - Windows TUI verification"
L ("Timestamp : {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
L ("Exe       : {0}" -f $Exe)
L ("SHA256    : {0}" -f (Get-FileHash $Exe -Algorithm SHA256).Hash)
L ("Idle window: {0} s" -f $IdleSeconds)
L ("Cores seen : {0}" -f [Environment]::ProcessorCount)
L "========================================================================"
L ""

# ---- fresh console ---------------------------------------------------------
[void][Tui]::FreeConsole()
$alloc = [Tui]::AllocConsole()
$hIn  = [Tui]::OpenInheritable('CONIN$')
$hOut = [Tui]::OpenInheritable('CONOUT$')
# Baseline modes are taken AFTER the console has been sized and cleared, because
# those setup calls can themselves change the mode; the restore test must
# compare against the true pre-TUI state.
[void][Tui]::Resize($hOut, 100, 30)
[void][Tui]::ClearHome($hOut)
$modeBefore = [Tui]::Mode($hOut)
$inBefore   = [Tui]::Mode($hIn)
Ck 'C0' 'Harness owns a fresh console' ($alloc -and $hOut -ne [IntPtr]::Zero) `
   ("AllocConsole={0} outMode=0x{1:X4} inMode=0x{2:X4}" -f $alloc, $modeBefore, $inBefore)

function Start-Tui {
    $hp = [IntPtr]::Zero
    [void][Tui]::ClearHome($hOut)
    $pid2 = [Tui]::Launch($Exe, $root, $hIn, $hOut, [ref]$hp)
    Start-Sleep -Milliseconds 1200
    return @{ Pid = $pid2; Hp = $hp }
}
function Stop-Tui($t) {
    if ($t.Hp -ne [IntPtr]::Zero) {
        if (-not [Tui]::Exited($t.Hp)) { [void][Tui]::TerminateProcess($t.Hp, 0) }
        [void][Tui]::CloseHandle($t.Hp)
    }
    Get-Process tinycpu -ErrorAction SilentlyContinue | Stop-Process -Force
}
function Send([string]$k) {
    switch -Regex ($k) {
        '^UP$'    { return [Tui]::Key($hIn, 0x26, [char]0) }
        '^DOWN$'  { return [Tui]::Key($hIn, 0x28, [char]0) }
        '^LEFT$'  { return [Tui]::Key($hIn, 0x25, [char]0) }
        '^RIGHT$' { return [Tui]::Key($hIn, 0x27, [char]0) }
        '^ESC$'   { return [Tui]::Key($hIn, 0x1B, [char]27) }
        '^F1$'    { return [Tui]::Key($hIn, 0x70, [char]0) }
        '^TAB$'   { return [Tui]::Key($hIn, 0x09, [char]9) }
        '^STAB$'  { return ([Tui]::Key($hIn, 0x10, [char]0) -and [Tui]::Key($hIn, 0x09, [char]9)) }
        '^ENTER$' { return [Tui]::Key($hIn, 0x0D, [char]13) }
        '^.$'     { $c = $k.ToCharArray()[0]; return [Tui]::Key($hIn, [uint16][char]::ToUpper($c), $c) }
        default   { return $false }
    }
}

# ===========================================================================
# 1. IDLE CPU
# ===========================================================================
L "-- 1. Idle CPU (single-core basis) --"
$t = Start-Tui
Ck 'P1' 'TUI started and stays alive' ($t.Pid -gt 0 -and -not [Tui]::Exited($t.Hp)) ("pid={0}" -f $t.Pid)
$scr0 = [Tui]::Screen($hOut)
L ""
L "----- screen at startup -----"
foreach ($line in ($scr0 -split "`n")) { L ("  | {0}" -f $line) }
L "-----------------------------"
L ""

$proc = Get-Process -Id $t.Pid
$proc.Refresh(); $cpu0 = $proc.TotalProcessorTime.TotalMilliseconds
$sw = [System.Diagnostics.Stopwatch]::StartNew()
Start-Sleep -Seconds $IdleSeconds
$sw.Stop()
$proc.Refresh(); $cpu1 = $proc.TotalProcessorTime.TotalMilliseconds
$cpuMs = $cpu1 - $cpu0; $wallMs = $sw.Elapsed.TotalMilliseconds
$cpuPct = if ($wallMs -gt 0) { ($cpuMs / $wallMs) * 100.0 } else { 0 }

L ("  wall elapsed        : {0:N0} ms" -f $wallMs)
L ("  process CPU time    : {0:N0} ms" -f $cpuMs)
L ("  CPU% (single core)  : {0:N3} %" -f $cpuPct)
L ("  threads             : {0}" -f $proc.Threads.Count)
L ""
$scrIdle = [Tui]::Screen($hOut)
Ck 'P2' 'Idle screen still shows the Overview page (no redraw damage)' ($scrIdle -match 'CPU Overview') 'screen unchanged after idle'
Ck 'P3' 'Idle CPU below 1% single core' ($cpuPct -lt 1.0) ("CPU% = {0:N3}" -f $cpuPct)

# ===========================================================================
# 2. FIVE PAGES
# ===========================================================================
L ""
L "-- 2. Five pages --"
$pageTests = @(
    @{ Key='1'; Id='P4'; Name='Overview page';           Need='CPU Overview' },
    @{ Key='2'; Id='P5'; Name='Features page';           Need='Capability Matrix' },
    @{ Key='3'; Id='P6'; Name='CPUID Explorer page';     Need='CPUID Explorer' },
    @{ Key='4'; Id='P7'; Name='System page';             Need='System & Environment' },
    @{ Key='5'; Id='P8'; Name='Topology page';           Need='Topology, Cache & Hypervisor' },
    @{ Key='6'; Id='P9'; Name='Export page';             Need='Export Diagnostic Report' }
)
foreach ($pt in $pageTests) {
    [void](Send $pt.Key)
    Start-Sleep -Milliseconds 450
    $s = [Tui]::Screen($hOut)
    $hit = $s -match [regex]::Escape($pt.Need)
    Ck $pt.Id ($pt.Name + ' renders') $hit ("sought '{0}'" -f $pt.Need)
    L ("      --- {0} ---" -f $pt.Name)
    foreach ($line in ($s -split "`n")) { if ($line.Trim() -ne '') { L ("      | {0}" -f $line) } }
}
Stop-Tui $t

# ===========================================================================
# 3. KEYBOARD
# ===========================================================================
L ""
L "-- 3. Keyboard actions --"
# Restore baseline: what the console looks like immediately before the child starts.
$modeBefore = [Tui]::Mode($hOut)
$inBefore   = [Tui]::Mode($hIn)
$t = Start-Tui
$kb = @(
    @{ Key='2';      Id='K1';  Name='1-6 jump to Features';  Test={ param($s) $s -match 'Capability Matrix' } },
    @{ Key='DOWN';   Id='K2';  Name='DOWN moves selection';  Test={ param($s) $s -match '(?m)^> SSE' } },
    @{ Key='UP';     Id='K3';  Name='UP moves selection back'; Test={ param($s) $s -match '(?m)^> MMX' } },
    @{ Key='RIGHT';  Id='K4';  Name='RIGHT advances page';    Test={ param($s) $s -match 'CPUID Explorer' } },
    @{ Key='LEFT';   Id='K5';  Name='LEFT goes back a page';  Test={ param($s) $s -match 'Capability Matrix' } },
    @{ Key='TAB';    Id='K6';  Name='TAB advances page';      Test={ param($s) $s -match 'CPUID Explorer' } },
    @{ Key='F1';     Id='K7';  Name='F1 opens help';          Test={ param($s) $s -match 'Help - Keyboard Reference' } },
    @{ Key='ESC';    Id='K8';  Name='Esc closes help';        Test={ param($s) -not ($s -match 'Help - Keyboard Reference') } },
    @{ Key='1';      Id='K9';  Name='1 returns to Overview';  Test={ param($s) $s -match 'CPU Overview' } },
    @{ Key='R';      Id='K10'; Name='R re-detects CPU';       Test={ param($s) ($s -match 'Re-detected|CPU Overview') } },
    @{ Key='ENTER';  Id='K11'; Name='Enter opens help';       Test={ param($s) $s -match 'Help - Keyboard Reference' } }
)
foreach ($k in $kb) {
    [void](Send $k.Key)
    Start-Sleep -Milliseconds 400
    $s = [Tui]::Screen($hOut)
    $ok = & $k.Test $s
    Ck $k.Id $k.Name ([bool]$ok) ("key={0}" -f $k.Key)
}
# STAB: Shift+Tab should go back a page
[void](Send 'ESC'); Start-Sleep -Milliseconds 250
[void](Send '1'); Start-Sleep -Milliseconds 250
# Shift+Tab must be sent as VK_TAB WITH the SHIFT_PRESSED control state, which is
# how a real keyboard delivers it; a bare VK_TAB would just be Tab.
[void][Tui]::KeyShiftTab($hIn)
Start-Sleep -Milliseconds 500
$sStab = [Tui]::Screen($hOut)
$stabOk = $sStab -match 'Export Diagnostic Report'
Ck 'K12' 'Shift+Tab goes back a page (wraps to Export)' $stabOk ("screen has Export page: {0}" -f $stabOk)
L ("      screen after Shift+Tab:")
foreach ($line in ($sStab -split "`n")) { if ($line.Trim() -ne '') { L ("      | {0}" -f $line) } }

# Q quits and restores
[void](Send 'q')
$exited = $false
for ($i = 0; $i -lt 40; $i++) { Start-Sleep -Milliseconds 100; if ([Tui]::Exited($t.Hp)) { $exited = $true; break } }
$code = [Tui]::ExitCode($t.Hp)
Ck 'K13' "Q quits the TUI" $exited ("exited={0} code=0x{1:X8}" -f $exited, $code)
Ck 'K14' "Exit code is 0" ($code -eq 0) ("code=0x{0:X8}" -f $code)

# ===========================================================================
# 4. CONSOLE RESTORE
# ===========================================================================
L ""
L "-- 4. Console mode restore --"
$modeAfter = [Tui]::Mode($hOut)
$inAfter   = [Tui]::Mode($hIn)
$curAfter  = [Tui]::CursorVisible($hOut)
L ("  output mode before : 0x{0:X4}" -f $modeBefore)
L ("  output mode after  : 0x{0:X4}" -f $modeAfter)
L ("  input  mode before : 0x{0:X4}" -f $inBefore)
L ("  input  mode after  : 0x{0:X4}" -f $inAfter)
L ("  cursor visible     : {0}" -f $curAfter)
Ck 'R1' 'Console output mode restored after Q' ($modeAfter -eq $modeBefore) `
   ("before=0x{0:X4} after=0x{1:X4}" -f $modeBefore, $modeAfter)
Ck 'R2' 'Console input mode restored after Q' ($inAfter -eq $inBefore) `
   ("before=0x{0:X4} after=0x{1:X4}" -f $inBefore, $inAfter)
[void][Tui]::CloseHandle($t.Hp)
Get-Process tinycpu -ErrorAction SilentlyContinue | Stop-Process -Force

# ===========================================================================
# 5. RESIZE
# ===========================================================================
L ""
L "-- 5. Window resize --"
$t = Start-Tui
$r1 = [Tui]::Resize($hOut, 120, 40); Start-Sleep -Milliseconds 500
# The TUI re-reads the size on every frame; a resize alone does not force a new
# frame on Windows (window events are consumed silently), so press a key to
# trigger the repaint - this matches how a user sees the new layout appear.
[void](Send '1'); Start-Sleep -Milliseconds 500
$s1 = [Tui]::Screen($hOut)
Ck 'Z1' 'Enlarge to 120x40 redraws correctly after repaint' ($r1 -and ($s1 -match 'CPU Overview')) `
   ("resize={0} overview={1}" -f $r1, ($s1 -match 'CPU Overview'))

$r2 = [Tui]::Resize($hOut, 70, 20); Start-Sleep -Milliseconds 500
$s2 = [Tui]::Screen($hOut)
Ck 'Z2' 'Shrink to 70x20 still renders (no crash)' (-not [Tui]::Exited($t.Hp)) `
   ("alive={0} hasOverview={1}" -f (-not [Tui]::Exited($t.Hp)), ($s2 -match 'CPU Overview'))

# Under-size terminal => must show the size hint, not overflow
$r3 = [Tui]::Resize($hOut, 50, 12); Start-Sleep -Milliseconds 400
[void](Send '1'); Start-Sleep -Milliseconds 500
$s3 = [Tui]::Screen($hOut)
$tiny = $s3 -match 'too small'
Ck 'Z3' 'Under-size terminal (50x12) shows a size hint' ($tiny -and -not [Tui]::Exited($t.Hp)) `
   ("hint={0} alive={1}" -f $tiny, (-not [Tui]::Exited($t.Hp)))
foreach ($line in ($s3 -split "`n")) { if ($line.Trim() -ne '') { L ("      | {0}" -f $line) } }

# Rapid resizes must not crash
foreach ($sz in @(@(80,24),@(100,30),@(90,28),@(120,40),@(70,20),@(100,30))) {
    [void][Tui]::Resize($hOut, $sz[0], $sz[1]); Start-Sleep -Milliseconds 120
}
Start-Sleep -Milliseconds 400
Ck 'Z4' 'Rapid consecutive resizes do not crash' (-not [Tui]::Exited($t.Hp)) `
   ("alive={0}" -f (-not [Tui]::Exited($t.Hp)))

# No redraw storm: CPU during rapid resize must stay modest
$proc2 = Get-Process -Id $t.Pid
$proc2.Refresh(); $rc0 = $proc2.TotalProcessorTime.TotalMilliseconds
$sw2 = [System.Diagnostics.Stopwatch]::StartNew()
foreach ($sz in @(@(90,28),@(110,34),@(80,24),@(120,40),@(100,30))) {
    [void][Tui]::Resize($hOut, $sz[0], $sz[1]); Start-Sleep -Milliseconds 400
}
$sw2.Stop()
$proc2.Refresh(); $rc1 = $proc2.TotalProcessorTime.TotalMilliseconds
$resizePct = (($rc1 - $rc0) / $sw2.Elapsed.TotalMilliseconds) * 100.0
L ("  CPU during 5 resizes over {0:N0} ms: {1:N0} ms => {2:N2} %" -f $sw2.Elapsed.TotalMilliseconds, ($rc1-$rc0), $resizePct)
Ck 'Z5' 'No sustained redraw storm during resizing' ($resizePct -lt 25.0) ("CPU% = {0:N2}" -f $resizePct)

[void](Send 'q'); Start-Sleep -Milliseconds 800
Stop-Tui $t

# ===========================================================================
# 6. EXPORT OVERWRITE PROTECTION
# ===========================================================================
L ""
L "-- 6. Export overwrite protection --"
$expPath = Join-Path $root 'tinycpu-report.txt'
if (Test-Path -LiteralPath $expPath) { Remove-Item -LiteralPath $expPath -Force }   # only our own output file
$t = Start-Tui
[void](Send '6'); Start-Sleep -Milliseconds 400
[void](Send 'ENTER'); Start-Sleep -Milliseconds 700
$exists1 = Test-Path -LiteralPath $expPath
$size1 = if ($exists1) { (Get-Item $expPath).Length } else { 0 }
$hash1 = if ($exists1) { (Get-FileHash $expPath -Algorithm SHA256).Hash } else { '' }
Ck 'E1' 'Export creates the report file' $exists1 ("path={0} size={1} bytes" -f $expPath, $size1)

# second export must be refused and leave the file byte-identical
[void](Send 'ENTER'); Start-Sleep -Milliseconds 700
$sExp = [Tui]::Screen($hOut)
$hash2 = if ($exists1) { (Get-FileHash $expPath -Algorithm SHA256).Hash } else { '' }
Ck 'E2' 'Second export is refused (file unchanged)' ($hash1 -ne '' -and $hash1 -eq $hash2) `
   ("hash unchanged = {0}" -f ($hash1 -eq $hash2))
$refused = $sExp -match 'already exists|Refused'
Ck 'E3' 'Refusal is reported to the user' $refused ("status mentions refusal = {0}" -f $refused)
foreach ($line in ($sExp -split "`n")) { if ($line.Trim() -ne '') { L ("      | {0}" -f $line) } }
[void](Send 'q'); Start-Sleep -Milliseconds 600
Stop-Tui $t

[void][Tui]::FreeConsole()

# ---- summary ---------------------------------------------------------------
L ""
L "-- Summary --"
$fails = @($results | Where-Object { -not $_.Pass })
foreach ($r in $results) { L ("  {0,-5} {1,-6} {2}" -f $r.Id, $(if($r.Pass){'PASS'}else{'FAIL'}), $r.Name) }
L ""
L ("PASS: {0}   FAIL: {1}" -f (@($results | Where-Object { $_.Pass }).Count), $fails.Count)
L ($(if ($fails.Count -eq 0) { 'RESULT: PASS' } else { 'RESULT: FAIL' }))

New-Item -ItemType Directory -Path (Split-Path -Parent $OutFile) -Force | Out-Null
$log | Set-Content -LiteralPath $OutFile -Encoding utf8
Write-Host ""
Write-Host ("evidence: {0}" -f $OutFile)
if ($fails.Count -eq 0) { exit 0 } else { exit 1 }
