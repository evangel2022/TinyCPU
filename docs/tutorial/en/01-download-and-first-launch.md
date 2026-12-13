# Tutorial 1 — Download and First Launch

**[English](01-download-and-first-launch.md)** · [中文](../zh-CN/01-download-and-first-launch.md)

| | |
|---|---|
| **Author** | **Lei Meng** |
| **Email** | **evangel2022@163.com** |

---

## What you will do

Get TinyCPU running on your machine in under two minutes, and confirm it works.

TinyCPU is a single executable with no installer, no runtime and no dependencies. You do not need
NASM, a C compiler, .NET, Python or anything else — just the one file.

---

## Step 1 — Choose the right file

Pick the file that matches your operating system:

| Your system | File | Size |
|---|---|---|
| Windows 10/11 on a 64-bit Intel/AMD CPU | `tinycpu.exe` | 41,472 bytes |
| Any x86-64 Linux distribution | `tinycpu` | 95,816 bytes |

> These are **64-bit binaries**. They will not run on 32-bit x86 systems.

---

## Step 2 — Verify the integrity of your download

Do this before running anything you downloaded from the internet.

**Windows (PowerShell):**

```powershell
Get-FileHash .\tinycpu.exe -Algorithm SHA256
```

**Linux:**

```bash
sha256sum tinycpu
```

Compare the result against the published values:

| File | SHA-256 |
|---|---|
| `tinycpu.exe` | `BED48742D8098670BA1A9679AD6D4242F980D32B18A80F135C3CFCA6ABF82295` |
| `tinycpu` | `9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D` |

If the hash does not match, do not run the file.

---

## Step 3 — Put it somewhere and launch it

### Windows

Copy `tinycpu.exe` into any folder you like — for example your `Downloads` folder or a dedicated
`Tools` folder. Then open a terminal in that folder and run it.

```bat
tinycpu.exe
```

> **Note:** the binary is not code-signed. Windows SmartScreen may show a warning the first time you
> run it. This is expected for an unsigned executable at this stage.

### Linux

Copy the file, make it executable, and run it:

```bash
chmod +x tinycpu
./tinycpu
```

---

## Expected result

If you launched from a terminal window, TinyCPU starts its interactive TUI. You should see something
like this — this capture is from the actual program:

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
CPU Overview----------------------------------------------------------
> CPU Vendor: GenuineIntel
  CPU Brand:     Intel(R) Core(TM) i5-14600KF
  Family:        0x00000006 (8)
  Model:         0x000000b7 (8)
  Stepping:      0x00000001 (8)
  Architecture:  x86-64 (AMD64)
  CPUID:         max basic 0x1c   max ext 0x80000008
  Environment:   Ubuntu 20.04.6 LTS  /  Hypervisor present (CPUID.1:ECX[31]=1)
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

The values on your machine will differ — that is the point. TinyCPU reads them from your CPU at run
time.

Press `Q` to quit. Your terminal should be restored to its normal state.

## If you want plain text instead

If output is being piped or redirected (no real terminal attached), TinyCPU automatically prints a
32-line text report instead of starting the TUI. You can also force it:

```bash
./tinycpu --cli
```

```text
TinyCPU v0.1.0-dev
Platform: Linux x86-64
Execution Environment: Linux

CPU Vendor: GenuineIntel
CPU Brand: Intel(R) Core(TM) i5-14600KF
...
MMX: SUPPORTED
SSE: SUPPORTED
...
```

---

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| Windows: SmartScreen blocks the file | Expected for an unsigned binary. Choose *More info → Run anyway*, or verify the SHA-256 first. |
| Linux: `Permission denied` | Run `chmod +x tinycpu` first. |
| Linux: `cannot execute binary file: Exec format error` | You downloaded the wrong architecture, or are running on a 32-bit system. These are x86-64 binaries. |
| Nothing appears / garbage characters | You are probably running in a terminal that does not report a size. Use `--cli` to force plain text. |
| TUI looks broken after quitting | Run `reset` in the same terminal. If this persists reproducibly, please report it — console restore is a tested behaviour. |

---

## Next

* [Tutorial 2 — CLI usage](02-cli-usage.md) — every switch, verified
* [Tutorial 3 — Interactive TUI](03-interactive-tui.md) — all six pages

---

**Author:** Lei Meng · **Email:** evangel2022@163.com
