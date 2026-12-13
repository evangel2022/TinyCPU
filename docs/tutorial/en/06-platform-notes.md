# Tutorial 6 — Platform Notes and Troubleshooting

**[English](06-platform-notes.md)** · [中文](../zh-CN/06-platform-notes.md)

| | |
|---|---|
| **Author** | **Lei Meng** |
| **Email** | **evangel2022@163.com** |

---

## What has been verified, and what has not

Before troubleshooting, know the boundary. This project's evidence covers a narrow set of
environments, and it says so rather than implying broad compatibility.

### Verified

| Environment | Detail |
|---|---|
| Windows 11 (build 26300), native | Intel Core i5-14600KF, single socket, hypervisor present |
| Ubuntu 20.04.6 LTS on **WSL2** | kernel `6.18.58.1-microsoft-standard-WSL2` |

Both binaries build, run, and pass the full 301-check regression suite in those environments.

### Not verified

| Environment | Status |
|---|---|
| AMD processors | never tested; AMD-specific cache/topology leaves not implemented |
| Bare-metal Linux | never tested |
| Multi-socket systems | never tested |
| Hybrid P/E-core classification | CPUID leaf `0x1A` not decoded |
| Container environments | untested |
| Windows 10 or earlier | untested |
| Guest where the hypervisor-present bit is clear | only exercised by an injected test build |
| Non-WSL2 Linux distributions | untested |

If you run TinyCPU in one of these and see something wrong, that is useful information — please report
it with the output of `--report`.

---

## Windows notes

### Running

```bat
tinycpu.exe
```

No installation, no DLLs, no runtime. The binary imports only `KERNEL32.dll` (16 functions).

### SmartScreen

The binary is **not code-signed**. On first run Windows may show:

> *Windows protected your PC*

This is expected for an unsigned executable. Choose **More info → Run anyway**, and verify the
SHA-256 first if you downloaded it:

```powershell
Get-FileHash .\tinycpu.exe -Algorithm SHA256
```

### Console requirements

The TUI needs a real console window. If you launch from a shell that redirects output, TinyCPU detects
this and prints plain text instead of starting the TUI.

Some third-party terminals (particularly older or minimal ones) do not implement the Win32 console
input records the TUI uses. If the TUI does not respond to keys, run it in the native Windows console
(`cmd.exe` or Windows Terminal) — or use `--cli`.

### Export path

The TUI's Export page writes to the path configured at build time. The CLI switches let you choose
any path you like:

```bat
tinycpu.exe --export-txt C:\Users\you\Desktop\report.txt
```

### Exit codes

`cmd.exe` and PowerShell expose the process exit code, not a message. To check an export:

```powershell
.\tinycpu.exe --export-txt report.txt
$LASTEXITCODE     # 0 = written, 1 = exists, 2 = bad path
```

---

## Linux notes

### Running

```bash
chmod +x tinycpu
./tinycpu
```

The binary is **statically linked** — no libc, no interpreter, no shared libraries. It runs on any
x86-64 Linux kernel without satisfying a dependency graph.

### Verify the static guarantee yourself

```bash
file tinycpu            # "statically linked"
readelf -l tinycpu | grep -c INTERP      # 0
nm -u tinycpu | wc -l                    # 0
```

### WSL2 specifics

TinyCPU has only been tested on WSL2, and WSL2 is a virtual machine. Two consequences matter:

1. **Topology and cache figures describe the guest.** WSL2 masks CPUID leaf `0x1F` and presents its own
   virtual topology. On the test machine, native Windows reported 20 logical processors while WSL2
   reported 32 — from the same physical CPU.
2. **TinyCPU labels this.** Every affected page carries the line
   `NOTE: hypervisor present - figures describe the guest, not the silicon.`

Do not read a WSL2 topology number as a property of the physical machine.

### Terminal requirements

The TUI needs a terminal that reports its size. Over SSH, in `screen`, or under any standard
`xterm`-compatible terminal, this works. If size reporting fails, use `--cli`.

### Export path

Linux uses the relative name `tinycpu-report.txt` by default, resolved against the current directory.
The CLI switches take any path:

```bash
./tinycpu --export-txt /tmp/report.txt
```

---

## Common errors with reproducible causes

These have been reproduced and their causes confirmed.

### Export returns 1

**Cause:** the target file already exists. Both platforms use exclusive create.

```text
$ ./tinycpu --export-txt report.txt
$ echo $?
1
```

**Fix:** delete/rename the file, or choose a different path. The existing file is untouched either
way.

### Export returns 2

**Cause:** the directory does not exist, the path was empty, or the path argument was omitted.

```text
$ ./tinycpu --export-txt nodir/sub/x.txt
$ echo $?
2
$ ./tinycpu --export-txt
$ echo $?
2
```

**Fix:** create the directory first, or pass a valid path.

### `--help` prints CPU information

**Cause:** TinyCPU has no `--help` switch. Unrecognised arguments are ignored.

**Fix:** this is expected. See [Tutorial 2](02-cli-usage.md) — the switch table is the help text.

### Linux: `Permission denied`

**Cause:** the file is not executable.

**Fix:** `chmod +x tinycpu`.

### Linux: `cannot execute binary file: Exec format error`

**Cause:** wrong architecture — the file is x86-64 and you are on another architecture, or the download
was corrupted.

**Fix:** download the x86-64 build for your platform and verify its SHA-256.

### TUI shows plain text instead of the interface

**Cause:** no real terminal is attached (output is redirected or piped). This is by design — it is how
TinyCPU stays usable in scripts.

**Fix:** run it directly in a terminal window, or accept the text output.

### TUI does not respond to keys

**Cause:** the terminal window lacks focus, or the terminal does not deliver the input records the TUI
expects.

**Fix:** click the window to focus it. If keys still do not work, use `--cli`.

### Garbled terminal after quitting

**Cause:** the process was killed rather than exited normally (for example with `Ctrl+C` in an
unusual state, or a force-kill). Console restore happens on the normal quit path.

**Fix:** run `reset` in that terminal. If you can reproduce this on a *normal* `Q` quit, that is a
genuine defect — please report it, because console restore is covered by the test suite.

### Values differ from another machine

**Cause:** not an error. Different CPUs, different operating systems, and different virtualization
states all produce different outputs — and the report states which environment it observed.

**Fix:** none needed. Read the `Environment`, `Virtualisation` and `DATA PROVENANCE` sections to
interpret the difference.

---

## Reporting a problem

Include the output of:

```bash
./tinycpu --report > tinycpu-report.txt
```

That file contains the CPU identity, the OS, the virtualization state, the full capability matrix and
the raw CPUID evidence — everything needed to understand what the tool saw.

Also state:

* which binary you ran (Windows or Linux) and its SHA-256,
* your CPU model,
* your OS version,
* whether you were on bare metal, a VM, or WSL2.

Please do **not** include unrelated files from your system.

---

## Next

* [README](../../../README.md) — full feature documentation
* [Tutorial 4 — Capability interpretation](04-capability-interpretation.md) — understanding what you saw

---

**Author:** Lei Meng · **Email:** evangel2022@163.com
