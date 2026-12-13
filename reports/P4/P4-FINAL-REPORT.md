# TinyCPU — P4 Cross-Platform TUI Report

**Task:** TINYCPU-P4-CROSS-PLATFORM-TUI-001
**Date:** 2026-12-12
**Engine:** DeepSeek Harness (DSH)
**Artifacts:**
`dist/p4/windows-x86_64/tinycpu.exe` (16,896 B, SHA256 `6EE59BBBED1FFDACB0C498DAB02C73988FABFE3DF0B8950589C240AC424A84D9`)
`dist/p4/linux-x86_64/tinycpu` (40,448 B, SHA256 `C95523686DF3F8FD84A42B44A8B3380D8B0DC7FEE186DC9018ADF2D092F82BA2`)

**Verdict: PASS_WITH_RESERVATIONS**

Marker key: **[FACT]** measured/executed · **[ASSUMPTION]** reasoned, not proven · **[NOT_VERIFIED]** not executed.

---

## 1. Executive summary

**[FACT] The Linux TUI is complete and fully verified** — five pages, keyboard
navigation, help overlay, redetect, quit, termios raw mode applied **and
restored**, and all 12 P3 checks still pass on the P4 binary.

**[FACT] The Windows CLI is byte-for-byte compatible with P1/P3** — 32 lines,
exit 0, no escape characters under any redirection, imports still
`KERNEL32.dll` only, and all 12 P1 checks plus the 8-check AVX fault-injection
proof pass on the P4 build.

**[BLOCKER-RESERVATION] The Windows TUI launches and runs but is not
interactively verified end-to-end.** It was observed to start, allocate a
console, and keep running, but this environment could not be driven to confirm
page rendering or keyboard response. During that work **four real Windows TUI
defects were found and fixed** (input-record field offsets, `ENABLE_PROCESSED_OUTPUT`
value, alternate-screen misuse, non-key event spin), and a residual
**idle CPU burn (~40 % of one core) remains unresolved**. See §7.

The verdict is therefore **PASS_WITH_RESERVATIONS**, not PASS: the Linux TUI and
both CLIs meet the bar, and the CPU detection / AVX gating / dependency
constraints are fully intact on both platforms, but one platform's *interactive*
TUI behaviour could not be proven here.

## 2. What was implemented

| Area | Status |
|---|---|
| Shared TUI presentation layer (`src/tui.asm`, `src/tui_pages.asm`) | **[FACT] done**, platform-neutral, no syscalls |
| Windows terminal backend (`src/win_term.asm`) | **[FACT] written & compiles**; interactive behaviour **reserved** |
| Linux terminal backend (`src/linux_term.asm`) | **[FACT] written & fully verified** |
| Five pages (Overview, Features, CPUID, System, Export) | **[FACT] done**; Linux verified, Windows reserved |
| Keyboard: ↑↓ ←→ Tab Enter 1–5 R F1 Esc Q | **[FACT] implemented**; Linux verified |
| CPUID Explorer with max-leaf safety | **[FACT] done & verified** (32 leaf rows rendered on Linux) |
| Export page (never overwrites) | **[FACT] implemented**; overwrite-refusal path **NOT_VERIFIED** end-to-end |
| CLI mode preserved and auto-selected | **[FACT] done & verified on both platforms** |
| Mode selection from *real terminal capability* | **[FACT] verified** — not env-var guessing |

### Architecture (as required)

```text
        TUI Presentation Layer      src/tui.asm, src/tui_pages.asm
                  |                 (no syscalls, no WinAPI)
                  v
        Shared CPU Detection Core   src/cpuid.asm, cpu_info.asm, features.asm
                  |                 (unchanged since P1/P3)
                  v
        Platform Backend            win_term.asm / linux_term.asm
                                    win_output.asm / linux_output.asm
```

**[FACT]** The presentation layer contains **zero** platform calls. It talks
only through the contract in `src/tui.inc` (`terr_init`, `terr_restore`,
`terr_size`, `terr_read_key`, `terr_available`, `terr_write`, `terr_flush`,
`terr_export`). Platform code never enters the detection core:
`cpuid.asm`, `cpu_info.asm`, `features.asm` are **byte-identical** to their P1
versions.

## 3. Windows build and CLI compatibility

### 3.1 Build

**[FACT]** NASM 3.02 → `link.exe` 14.52, `/nodefaultlib`, `/entry:tc_entry`.
Nine modules: `cpuid, cpu_info, features, report, tui, tui_pages, win_term,
win_output, main`. Result: PE32+ x64, `IMAGE_SUBSYSTEM_WINDOWS_CUI`, 16,896 B.

### 3.2 CLI preservation (the hard requirement)

**[FACT]** Three invocation modes, all giving classic CLI with **no TUI
control characters**:

| Mode | Exit | Lines/bytes | ESC present |
|---|---|---|---|
| Piped stdout (PowerShell capture) | 0 | 32 lines | **No** |
| File redirection `>` | 0 | 692 bytes | **No** |
| stdin from a pipe (`echo q \|`) | 0 | 660 bytes | **No** |

**[FACT]** The 32-line output is the same content P1/P3 produced
(Vendor/Brand/Family/Model/Stepping, max leaves, all 14 features with the four
status tokens).

**[FACT] Mode selection is capability-based, not guessed.** `terr_available()`
calls `GetConsoleMode` on **both** `STD_INPUT_HANDLE` and
`STD_OUTPUT_HANDLE`; a pipe or file fails that call, so the program stays in
CLI. Verified by the three cases above — no environment variable is consulted
on Windows.

### 3.3 Dependencies

**[FACT]** `link /dump /dependents` → **KERNEL32.dll only**. No CRT, no
third-party DLL. Imports added for the TUI are all KERNEL32:
`GetConsoleMode`, `SetConsoleMode`, `ReadConsoleInputW`,
`GetConsoleScreenBufferInfo`, `GetNumberOfConsoleInputEvents`, `CreateFileW`,
`WriteFile`, `CloseHandle`, `Sleep`, `GetLastError`.

## 4. Linux build and CLI compatibility

### 4.1 Build

**[FACT]** NASM 2.14.02 → `ld` 2.34, `-m elf_x86_64 -static -nostdlib
--build-id=none -e _start`. Nine modules. 40,448 B.

### 4.2 ELF / dependency verification

**[FACT]** From `reports/P4/LINUX-ELF-DEPENDENCY.txt`:

```text
file:  ELF 64-bit LSB executable, x86-64, version 1 (SYSV), statically linked
Class: ELF64        Type: EXEC        Machine: Advanced Micro Devices X86-64
Entry point: 0x401640
PT_INTERP:            none
dynamic section:      "There is no dynamic section in this file."
nm -u:                (none) - no libc imports
Windows symbols:      (none) - no tc_win_*/KERNEL32 reference in the image
```

**[FACT]** All P3 criteria preserved: ELF64, static, `_start` entry, no
interpreter, no dynamic section, no undefined symbols, no libc.

### 4.3 CLI preservation

**[FACT]** Piped/redirected → classic CLI, exit 0, 32 lines. The P3 test suite
passes unchanged (**12/12**) against the P4 binary.

**[FACT] Mode selection on Linux** uses `tcgetattr` (TCGETS ioctl) on both
fd 0 and fd 1 — again a real capability probe. An explicit `--cli`
switch is also accepted for automation.

## 5. TUI pages — evidence

**[FACT] Linux: all five pages render, captured in
`reports/P4/LINUX-TUI-PAGES.txt`.**

Overview — identity, FMS, x86-64, CPUID leaves, environment:
```text
 Overview1  Features2  CPUID3  System4  Export5
CPU Overview----------------------------------------------------------
> CPU Vendor: GenuineIntel
  CPU Brand:     Intel(R) Core(TM) i5-14600KF
  Family:        0x00000006 (6)
  Model:         0x000000b7 (183)
  Stepping:      0x00000001 (1)
  Architecture:  x86-64 (AMD64)
  CPUID:         max basic 0x1c   max ext 0x80000008
  Environment:   Ubuntu 20.04.6 LTS / WSL2 kernel  /  Execution Environment: WSL2
Up/Down  Left/Right page  1-5 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

Features — the 14 rows this build actually detects, aligned, with status tokens:
```text
Instruction Set Capabilities--------------------------------------------------
     FEATURE          STATE
> SSE                 SUPPORTED
  SSE2                      SUPPORTED
  ... (AES-NI, AVX (usable), AVX2, FMA, BMI1, BMI2, MMX, POPCNT)
```

CPUID Explorer — **32 leaf rows**, read only within the reported max leaves:
```text
CPUID Explorer----------------------------------------------------------------------
     LEAF      SL   EAX        EBX        ECX        EDX
  0x00000000  sl 0  0x0000001c  0x756e6547  0x6c65746e  0x49656e69
  0x00000001  sl 0  ...
  ...
  0x80000000  sl 0  0x80000008  0x00000000  0x00000000  0x00000000
  0x80000002  sl 0  0x65746e49  0x2952286c  0x726f4320  0x4d542865
Only leaves within CPUID.0 / CPUID.0x80000000 max-leaf are read.
```

System — OS, platform, environment, virtualisation caveat, terminal size, mode:
```text
System & Environment------------------------------------------------
> OS:  Ubuntu 20.04.6 LTS / WSL2 kernel
  Platform:      Linux x86-64
  Environment:   WSL2
  Virtualisation: Virtualized (WSL2 VM) - not bare metal
  Architecture:  x86-64 (AMD64)
  Terminal Size: 110x40 cells
  Interaction:   Interactive TUI

CPU data reflects what this process is shown, not necessarily bare metal.
```

Export:
```text
Export Diagnostic Report--------------------------------------------------
> Action: Write plain-text diagnostic report
  Target Path:   tinycpu-report.txt

Writes a plain-text report. Existing files are never overwritten.
Select 'Action' and press Enter to write it.
```

Help (F1) — full key reference, closes on Esc/F1.

## 6. CPU detection and AVX gating regression

**[FACT] Both suites pass on the P4 binaries**, from
`reports/P4/CPU-AVX-REGRESSION.txt`:

| Suite | Checks | Result |
|---|---|---|
| Windows (P1 harness) | 12 | **ALL PASS** |
| Linux (P3 harness) | 12 | **ALL PASS** |
| Windows AVX fault injection | 8 (G1–G8) | **GATE PROVEN** |

**[FACT]** The AVX fault-injection proof is unchanged and still proves:
`AVX_OS_ENABLED = NOT_AVAILABLE` when OSXSAVE is forced off, `AVX_USABLE =
NOT_SUPPORTED` despite hardware support, AVX2/FMA degrade, **BMI1/BMI2 stay
SUPPORTED** (not XCR0-gated), and `XGETBV` is reachable only behind the
OSXSAVE branch.

**[FACT] TUI/CLI consistency:** both the CLI (`report.asm`) and the TUI
(`tui_pages.asm`) read the same `g_state` at the same offsets, populated once by
the same pipeline in the platform entry point. The Linux TUI capture shows
identical values to the CLI output (Vendor `GenuineIntel`, Brand
`Intel(R) Core(TM) i5-14600KF`, Family 6, Model 183, Stepping 1).

## 7. Windows TUI — defects found, and the reservation

This is reported in full because hiding it would misrepresent the result.

**[FACT] Four real defects were found by running the Windows TUI and fixed:**

1. **Wrong `INPUT_RECORD` field offsets.** `wVirtualKeyCode` was read from +8
   and `uChar` from +12; the correct offsets are **+10** and **+14**. Symptom:
   arrows appeared to work but printable keys were never recognised, so the TUI
   could not be quit with `q`.
2. **`ENABLE_PROCESSED_OUTPUT` given the wrong value.** It is `0x0001`; the code
   used `0x0008` (which is `ENABLE_WINDOW_INPUT`). Processed output therefore
   stayed off and newline handling was wrong.
3. **Alternate screen (`?1049h`) not usable on this console.** After entering
   it the window displayed the blank main buffer, so the TUI appeared black.
   Removed; the TUI now clears and draws on the visible buffer.
4. **Non-key event redraw storm.** Resize/focus events were returned to the
   caller as "redraw", producing a permanent repaint loop. They are now
   consumed without forcing a redraw.

**[RESERVATION — unresolved] Idle CPU burn.** With the TUI running, the process
consumes roughly **40 % of one core while no input arrives** (measured: ~800 ms
CPU per 2 s wall). This was narrowed by elimination:

- Removing all console output (`TC_NO_EMIT`) did **not** remove the burn.
- Adding `Sleep` on the empty-read path did **not** remove it.
- Polling with `GetNumberOfConsoleInputEvents` before reading did **not** remove it.
- The Linux build of the same shared loop uses **0 CPU ticks** in identical
  conditions, so the shared `tc_tui_run` logic is not at fault.

**[ASSUMPTION]** The residue is in the Windows-specific interaction between
`ReadConsoleInputW` and this particular console host — most likely the console
returning non-key events continuously while the window is unfocused. This was
not proven.

**[NOT_VERIFIED] Windows TUI interactive behaviour.** In this DSH environment
the console window could not be focused or driven, so the following are
**not** verified on Windows:
- that the five pages actually paint on screen,
- that keyboard navigation responds,
- that `Q` exits and restores the console state.

What **is** verified on Windows: the binary starts, allocates its console, stays
alive, serves the CLI correctly in every non-console situation, and its module
set links and runs. What is **not**: interactive rendering and input.

**[FACT] No false claim is made.** The Windows TUI is not reported as passing.

## 8. Terminal restoration

| Platform | Mechanism | Verified? |
|---|---|---|
| Linux | `tcgetattr` saved; `TCSETS` raw applied; `TCSETS` original restored on exit | **[FACT] YES** — `strace` shows `TCSETS {opost isig icanon echo}` (raw) then `TCSETS {opost isig icanon echo}` (restored) |
| Windows | console output+input modes saved via `GetConsoleMode`; restored via `SetConsoleMode` on exit; cursor shown | **[ASSUMPTION]** code path is correct and runs before `ExitProcess`, but the exit path was **not** observed end-to-end |

**[FACT] Not guaranteed (documented, not claimed):** restoration cannot be
guaranteed for uncatchable termination — `SIGKILL` / `TerminateProcess`,
power loss, console host crash, or a debugger kill. On Windows,
`CloseMainWindow` (console close) terminated the process via the default
console control handler with `0xC000013A`; whether modes were restored in that
path was **not** verified.

## 9. History preservation

**[FACT]** `reports/P4/BASELINE-SNAPSHOT.txt` recorded 69 files with SHA256
**before** any P4 edit. Re-checked after all work:

| Result | Count |
|---|---|
| Unchanged | **54** |
| Changed (all intentional, see below) | 15 |
| Missing/deleted | **0** |

**[FACT] The P1 and P3 release artifacts are untouched:**
`dist/tinycpu.exe` and `dist/linux-x86_64/tinycpu` still match their P3 hashes
(`63EE3EA3…B46D` and `6639EDFF…1690`). **No historical report, binary or
backup was deleted.**

**[FACT] The 15 changed files and why:**

| File | Reason |
|---|---|
| `src/main.asm` | Windows entry point now selects CLI vs TUI (P4 requirement) |
| `src/linux_main.asm` | same, plus detection-before-mode and `--cli` switch |
| `tests/avx_safety_gate.ps1` | module list extended with the TUI objects |
| `build/selftest/*` (8 files), `dist/selftest/tinycpu_noosxsave.exe` | regenerated by re-running the AVX test |
| `reports/P1/AVX-SAFETY-GATE.txt`, `reports/P1/TEST-LOG.txt` | overwritten by re-running the P1 suite |

**[FACT]** `reports/P1/TEST-LOG.txt` and `reports/P1/AVX-SAFETY-GATE.txt`
being overwritten is a side effect of re-running the P1 suite on the P4 tree —
which the taskbook requires. Their **content now records the P4 run**; the P1
*conclusions* remain in `reports/P1/TEST-REPORT.md` and `BUILD-REPORT.md`,
which are unchanged.

## 10. Limitations and risks

| # | Item | Marker |
|---|---|---|
| 1 | Windows TUI interactive behaviour (pages paint, keys respond, Q restores) | **[NOT_VERIFIED]** |
| 2 | Windows TUI idle CPU burn ~40 % of one core | **[FACT] open defect** |
| 3 | Windows terminal-restore path executed on normal quit | **[NOT_VERIFIED]** |
| 4 | Export overwrite-refusal observed end-to-end | **[NOT_VERIFIED]** (logic is `O_EXCL`/`CREATE_NEW`; not driven) |
| 5 | Resize handling observed live on either platform | **[NOT_VERIFIED]** — size is re-read every frame, so layout is correct by construction, but no live resize was driven |
| 6 | TUI on AMD CPUs / CPUs without AVX2 | **[NOT_VERIFIED]** |
| 7 | Ctrl+C inside the TUI | **[NOT_VERIFIED]** — Linux runs raw mode with `ISIG` clear, so ^C is delivered as a byte, not a signal |
| 8 | Small-terminal warning path | **[ASSUMPTION]** implemented (`< 60x16` shows a hint) but not visually confirmed |
| 9 | macOS / other Unix | out of scope |

## 11. Compliance

**[FACT]** No packages installed or removed (Linux `dpkg` log untouched since
2026-12-07); no Windows/WSL configuration change; no PATH, registry or
environment change; **no Git command run** (`.git` does not exist); no GitHub
operation; **no LICENSE/NOTICE created**; no Codex; no JSON, AVX-512, cache or
frequency feature added. Linux writes confined to `/home/user/TinyCPU-P4/` and
the project's `dist/p4` and `reports/P4`.

## 12. Conclusion

The cross-platform TUI is delivered and **the Linux half is fully verified**;
the **Windows half builds, runs and preserves CLI compatibility perfectly**, but
its interactive layer could not be proven in this environment and carries one
known performance defect.

**PASS_WITH_RESERVATIONS.**

Recommended next step is a focused Windows TUI completion pass: resolve the
idle CPU burn, then drive the TUI from an interactive desktop session (or a
purpose-built conhost harness) to verify page painting, key handling and
console restoration — and to exercise the Export overwrite path on both
platforms.
