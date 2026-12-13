# 教程 1 —— 下载与首次运行

**[English](../en/01-download-and-first-launch.md)** · 中文

| | |
|---|---|
| **作者** | **Lei Meng（孟磊）** |
| **邮箱** | **evangel2022@163.com** |

---

## 本教程目标

在两分钟内让 TinyCPU 在你的机器上跑起来，并确认它工作正常。

TinyCPU 是单个可执行文件，无安装程序、无运行时依赖。你不需要 NASM、C 编译器、.NET、Python 或任何
其他东西 —— 只需要这一个文件。

---

## 步骤 1 —— 选择正确的文件

根据你的操作系统选择：

| 你的系统 | 文件 | 大小 |
|---|---|---|
| Windows 10/11（64 位 Intel/AMD CPU） | `tinycpu.exe` | 41,472 字节 |
| 任意 x86-64 Linux 发行版 | `tinycpu` | 95,816 字节 |

> 这些是 **64 位二进制文件**，无法在 32 位 x86 系统上运行。

---

## 步骤 2 —— 校验下载文件的完整性

在运行任何从互联网下载的文件之前，请先做这一步。

**Windows（PowerShell）：**

```powershell
Get-FileHash .\tinycpu.exe -Algorithm SHA256
```

**Linux：**

```bash
sha256sum tinycpu
```

将结果与下列发布值比对：

| 文件 | SHA-256 |
|---|---|
| `tinycpu.exe` | `BED48742D8098670BA1A9679AD6D4242F980D32B18A80F135C3CFCA6ABF82295` |
| `tinycpu` | `9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D` |

如果哈希不匹配，请不要运行该文件。

---

## 步骤 3 —— 放置并启动

### Windows

将 `tinycpu.exe` 复制到任意文件夹（例如"下载"文件夹或专门的 `Tools` 目录），然后在该文件夹中打开终端
并运行：

```bat
tinycpu.exe
```

> **注意：**二进制文件未做代码签名。首次运行时 Windows SmartScreen 可能弹出警告。对于当前阶段的未签名
> 可执行文件而言，这是正常现象。

### Linux

复制文件、赋予执行权限并运行：

```bash
chmod +x tinycpu
./tinycpu
```

---

## 预期结果

如果你从终端窗口启动，TinyCPU 会进入交互式 TUI。你应当看到类似下面的界面 —— 以下截取自真实程序：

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

你机器上的数值会不一样 —— 这正是重点。TinyCPU 是在运行时从你的 CPU 读取这些值的。

按 `Q` 退出。终端应恢复正常状态。

## 如果你想要纯文本

如果输出被管道或重定向（没有连接真实终端），TinyCPU 会自动输出 32 行文本报告而不会启动 TUI。你也可以
强制指定：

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

## 故障排查

| 现象 | 原因与解决 |
|---|---|
| Windows：SmartScreen 拦截 | 未签名二进制文件的正常现象。选择 *更多信息 → 仍要运行*，或先校验 SHA-256。 |
| Linux：`Permission denied` | 先执行 `chmod +x tinycpu`。 |
| Linux：`cannot execute binary file: Exec format error` | 架构不匹配，或系统为 32 位。这些是 x86-64 二进制文件。 |
| 没有任何显示 / 出现乱码 | 可能是终端未正确报告尺寸。使用 `--cli` 强制纯文本输出。 |
| 退出后 TUI 显示异常 | 在同一终端执行 `reset`。若可稳定复现，请报告 —— 控制台恢复是经过测试的行为。 |

---

## 下一步

* [教程 2 —— 命令行用法](02-cli-usage.md) —— 每个开关，均已验证
* [教程 3 —— 交互式 TUI](03-interactive-tui.md) —— 全部六个页面

---

**作者：** Lei Meng · **邮箱：** evangel2022@163.com
