# =============================================================================
# TinyCPU - tests/tui_win_probe.ps1
# -----------------------------------------------------------------------------
# Deterministically verifies the Windows TUI by reading the console SCREEN
# BUFFER directly - no screenshots, no window focus, no SendKeys.
#
# How it works:
#   1. The test process allocates its OWN console (AllocConsole).
#   2. It opens real CONIN$/CONOUT$ handles for that console.
#   3. It launches tinycpu.exe WITH those handles as its std handles, so the
#      program sees genuine console devices and engages the TUI.
#   4. It injects KEY_EVENTs with WriteConsoleInputW (the same path a keyboard
#      uses), and reads the visible buffer with ReadConsoleOutputCharacterW
#      after each key to prove which page rendered.
#   5. It records keys pressed, pages observed, and the exit code.
#
# Output: reports\P4\TUI-WINDOWS-PROBE.txt
# Exit 0 = all assertions passed.
# =============================================================================

[CmdletBinding()]
param([string]$OutFile = 'reports\P4\TUI-WINDOWS-PROBE.txt')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
$exe  = Join-Path $root 'dist\p4\windows-x86_64\tinycpu.exe'
if (-not (Test-Path -LiteralPath $exe)) { throw "missing $exe" }
if (-not [System.IO.Path]::IsPathRooted($OutFile)) { $OutFile = Join-Path $root $OutFile }

$src = @'
using System;
using System.Runtime.InteropServices;
using System.Text;
using System.Collections.Generic;

public static class TuiProbe {
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool AllocConsole();
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool FreeConsole();
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern IntPtr CreateFileW(string n, uint acc, uint share, ref SECURITY_ATTRIBUTES sec, uint disp, uint fl, IntPtr tmpl);
    [DllImport("kernel32.dll", SetLastError=true)]
    public static extern bool SetHandleInformation(IntPtr h, uint mask, uint flags);
    [StructLayout(LayoutKind.Sequential)]
    public struct SECURITY_ATTRIBUTES { public int nLength; public IntPtr lpSecurityDescriptor; public int bInheritHandle; }
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool CreateProcessW(string app, string cmd, IntPtr pa, IntPtr ta,
        bool inherit, uint flags, IntPtr env, string dir, ref STARTUPINFO si, out PROCESS_INFORMATION pi);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetStdHandle(int w, IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleMode(IntPtr h, out uint m);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleMode(IntPtr h, uint m);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool WriteConsoleInputW(IntPtr h, INPUT_RECORD[] r, uint len, out uint w);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetConsoleScreenBufferInfo(IntPtr h, out CSBI s);
    [DllImport("kernel32.dll", SetLastError=true, CharSet=CharSet.Unicode)]
    public static extern bool ReadConsoleOutputCharacterW(IntPtr h, StringBuilder sb, uint len, COORD c, out uint rd);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern uint WaitForSingleObject(IntPtr h, uint ms);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool GetExitCodeProcess(IntPtr h, out uint c);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool TerminateProcess(IntPtr h, uint c);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool CloseHandle(IntPtr h);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleScreenBufferSize(IntPtr h, COORD c);
    [DllImport("kernel32.dll", SetLastError=true)] public static extern bool SetConsoleWindowInfo(IntPtr h, bool abs, ref SMALL_RECT r);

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
        public COORD size; public COORD cursor; public ushort attr; public SMALL_RECT win; public COORD max;
    }
    [StructLayout(LayoutKind.Sequential)] public struct CHU { public char c; }
    [StructLayout(LayoutKind.Sequential, CharSet=CharSet.Unicode)]
    public struct KEYEV { public int down; public ushort rep, vk, sc; public CHU u; public uint ctl; }
    [StructLayout(LayoutKind.Explicit, CharSet=CharSet.Unicode)]
    public struct INPUT_RECORD { [FieldOffset(0)] public ushort e; [FieldOffset(4)] public KEYEV k; }

    const uint FULL = 0xC0000000u;
    const uint OPEN_EXISTING = 3u;
    const uint STARTF_USESTDHANDLES = 0x100u;
    const uint CREATE_NEW_CONSOLE = 0x10u;

    public static IntPtr OpenDev(string name) {
        SECURITY_ATTRIBUTES sa = new SECURITY_ATTRIBUTES();
        sa.nLength = Marshal.SizeOf(typeof(SECURITY_ATTRIBUTES));
        sa.bInheritHandle = 1;                    // critical: child must inherit
        IntPtr h = CreateFileW(name, FULL, 3u, ref sa, OPEN_EXISTING, 0u, IntPtr.Zero);
        return h;
    }

    public static int Launch(string exe, string dir, IntPtr hIn, IntPtr hOut, out IntPtr hp) {
        STARTUPINFO si = new STARTUPINFO();
        si.cb = Marshal.SizeOf(typeof(STARTUPINFO));
        si.dwFlags = (int)STARTF_USESTDHANDLES;
        si.hStdInput = hIn; si.hStdOutput = hOut; si.hStdError = hOut;
        PROCESS_INFORMATION pi;
        bool ok = CreateProcessW(exe, null, IntPtr.Zero, IntPtr.Zero, true, 0,
                                 IntPtr.Zero, dir, ref si, out pi);
        if (!ok) { hp = IntPtr.Zero; return -Marshal.GetLastWin32Error(); }
        CloseHandle(pi.hThread); hp = pi.hProcess; return (int)pi.pid;
    }

    public static bool Key(IntPtr hIn, ushort vk, char ch) {
        var r = new INPUT_RECORD[2];
        for (int i = 0; i < 2; i++) {
            r[i].e = 1; r[i].k.down = (i == 0) ? 1 : 0; r[i].k.rep = 1; r[i].k.vk = vk; r[i].k.u.c = ch;
        }
        uint w; return WriteConsoleInputW(hIn, r, 2, out w);
    }

    public static string Screen(IntPtr hOut) {
        CSBI s;
        if (!GetConsoleScreenBufferInfo(hOut, out s)) return null;
        StringBuilder all = new StringBuilder();
        all.Append("[buffer ").Append(s.size.X).Append('x').Append(s.size.Y)
           .Append(" win T=").Append(s.win.T).Append(" B=").Append(s.win.B).Append("]\n");
        // A TUI draws at an absolute origin, so read from the top of the WINDOW,
        // but also include the last rows of the buffer in case the console
        // scrolled. Both are shown so the caller can see which one holds content.
        int y0 = Math.Max(0, (int)s.win.T);
        int y1 = Math.Min((int)s.win.B, (int)s.size.Y - 1);
        for (int y = y0; y <= y1; y++) {
            StringBuilder sb = new StringBuilder(s.size.X + 1);
            COORD c = new COORD(); c.X = 0; c.Y = (short)y; uint rd;
            if (ReadConsoleOutputCharacterW(hOut, sb, (uint)s.size.X, c, out rd)) {
                string line = sb.ToString().TrimEnd();
                all.Append(line).Append('\n');
            }
        }
        return all.ToString();
    }
    public static bool SetSize(IntPtr hOut, short cols, short rows) {
        COORD c = new COORD(); c.X = cols; c.Y = 200;
        SetConsoleScreenBufferSize(hOut, c);
        SMALL_RECT r; r.L = 0; r.T = 0; r.R = (short)(cols - 1); r.B = (short)(rows - 1);
        return SetConsoleWindowInfo(hOut, true, ref r);
    }
}
'@

Add-Type -TypeDefinition $src -ReferencedAssemblies System.Runtime.InteropServices

$log = New-Object System.Collections.Generic.List[string]
$results = New-Object System.Collections.Generic.List[object]
function L($t) { $log.Add($t); Write-Host $t }
function Ck($id, $name, [bool]$ok, $detail) {
    $tag = if ($ok) { 'PASS' } else { 'FAIL' }
    L ("[{0}] {1} - {2}" -f $tag, $id, $name)
    if ($detail) { L ("       {0}" -f $detail) }
    $results.Add([pscustomobject]@{ Id=$id; Pass=$ok; Name=$name; Detail=$detail })
}

L "TinyCPU - Windows TUI probe (screen-buffer based, no screenshots)"
L ("Timestamp: {0}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss zzz'))
L ""

# 1. Our own console
$alloc = [TuiProbe]::AllocConsole()
if (-not $alloc) { L "WARN: AllocConsole failed (a console may already be attached)" }
$hIn = [TuiProbe]::OpenDev('CONIN$')
$hOut = [TuiProbe]::OpenDev('CONOUT$')
$modeOut = 0
$gmOut = if ($hOut -ne [IntPtr]::Zero) { [TuiProbe]::GetConsoleMode($hOut, [ref]$modeOut) } else { $false }

# Give the console a normal size so the TUI layout is representative.
$szok = [TuiProbe]::SetSize($hOut, 110, 30)

Ck 'P1' 'Test harness has a real console with CONIN$/CONOUT$' ($alloc -and $gmOut) `
   ("CONOUT mode=0x{0:X4} sizeSet={1}" -f $modeOut, $szok)

# 2. Launch the TUI sharing our console handles
$hp = [IntPtr]::Zero
$childPid = [TuiProbe]::Launch($exe, $root, $hIn, $hOut, [ref]$hp)
L ""
L ("child pid = {0}" -f $childPid)
Start-Sleep -Milliseconds 1800

$child = Get-Process -Id $childPid -ErrorAction SilentlyContinue
Ck 'P2' 'TUI process is alive (did not exit immediately)' ($null -ne $child -and -not $child.HasExited) `
   ("alive={0}" -f ($null -ne $child -and -not $child.HasExited))

$scr = [TuiProbe]::Screen($hOut)
L ""
L "----- SCREEN AFTER STARTUP -----"
L ($scr ?? '<null>')
L "--------------------------------"
L ""

Ck 'P3' 'Overview page rendered in the console buffer' ($scr -match 'CPU Overview') $("CPU Overview found=" + ($scr -match 'CPU Overview'))
Ck 'P4' 'Page tab bar rendered' (($scr -match 'Overview') -and ($scr -match 'Features') -and ($scr -match 'Export')) 'tab bar names present'

function Send([string]$k) {
    switch -Regex ($k) {
        '^UP$'    { return [TuiProbe]::Key($hIn, 0x26, [char]0) }
        '^DOWN$'  { return [TuiProbe]::Key($hIn, 0x28, [char]0) }
        '^LEFT$'  { return [TuiProbe]::Key($hIn, 0x25, [char]0) }
        '^RIGHT$' { return [TuiProbe]::Key($hIn, 0x27, [char]0) }
        '^ESC$'   { return [TuiProbe]::Key($hIn, 0x1B, [char]27) }
        '^F1$'    { return [TuiProbe]::Key($hIn, 0x70, [char]0) }
        '^TAB$'   { return [TuiProbe]::Key($hIn, 0x09, [char]9) }
        '^ENTER$' { return [TuiProbe]::Key($hIn, 0x0D, [char]13) }
        '^.$'     { $c=$k.ToCharArray()[0]; return [TuiProbe]::Key($hIn, [uint16][char]::ToUpper($c), $c) }
        default   { return $false }
    }
}

# 3. Walk the five pages and capture the screen after each
$pages = @(
  @('2','Instruction Set Capabilities','Features'),
  @('3','CPUID Explorer','CPUID'),
  @('4','System &amp; Environment','System'),
  @('5','Export Diagnostic Report','Export'),
  @('1','CPU Overview','Overview')
)
$pagenum = 0
foreach ($p in $pages) {
    $pagenum++
    [void](Send $p[0])
    Start-Sleep -Milliseconds 450
    $s = [TuiProbe]::Screen($hOut)
    $hit = ($s -match [regex]::Escape($p[1])) -or ($s -match [regex]::Escape(($p[1] -replace '&amp;','&')))
    Ck ("P{0}" -f (4 + $pagenum)) ("Page '{0}' renders its content" -f $p[2]) $hit `
       ("searched '{0}'" -f $p[1])
    L ""
    L ("----- SCREEN: {0} -----" -f $p[2])
    L ($s ?? '<null>')
    L "-----------------------------"
    L ""
}

# 4. Navigation keys must not kill it
foreach ($k in @('DOWN','DOWN','UP','RIGHT','LEFT','F1','ESC','R','TAB')) { [void](Send $k); Start-Sleep -Milliseconds 140 }
$child.Refresh()
Ck 'P10' 'Survived arrows, F1, Esc, R and Tab' (-not $child.HasExited) ("alive={0}" -f (-not $child.HasExited))

# 5. Quit
[void](Send 'q')
$exited = $child.WaitForExit(5000)
$code = if ($exited) { $child.ExitCode -band 0xFFFFFFFF } else { 0xFFFFFFFF }
Ck 'P11' "Exited cleanly on 'q'" ($exited -and $code -eq 0) ("exited={0} code=0x{1:X8}" -f $exited, $code)

if ($null -ne $child -and -not $child.HasExited) { $child.Kill(); $child.WaitForExit(2000) }
if ($hp -ne [IntPtr]::Zero) { [void][TuiProbe]::CloseHandle($hp) }
[void][TuiProbe]::FreeConsole()

$fails = @($results | Where-Object { -not $_.Pass })
L ""
L ("PASS: {0}   FAIL: {1}" -f (@($results | Where-Object { $_.Pass }).Count), $fails.Count)
L ($(if ($fails.Count -eq 0) { 'RESULT: PASS' } else { 'RESULT: FAIL' }))

New-Item -ItemType Directory -Path (Split-Path -Parent $OutFile) -Force | Out-Null
$log | Set-Content -LiteralPath $OutFile -Encoding utf8
Write-Host ""
Write-Host ("evidence written: {0}" -f $OutFile)
if ($fails.Count -eq 0) { exit 0 } else { exit 1 }
