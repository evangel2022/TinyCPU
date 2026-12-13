# TinyCPU

**面向 x86-64 Windows 与 Linux 的零依赖 CPU 诊断控制台 —— 完全使用 NASM 汇编语言编写。**

<sub>**[English](README.md)** · 中文</sub>

| | |
|---|---|
| **作者** | **Lei Meng（孟磊）** |
| **邮箱** | **evangel2022@163.com** |
| **版本** | `v0.1.0-dev`（预发布版本，P6-D 已完成） |
| **许可证** | **[Apache License 2.0](LICENSE)** —— 参见[许可证](#许可证) |

---

## TinyCPU 是什么

TinyCPU 是一个单文件 CPU 诊断工具。它回答一个多数同类工具不会回答的问题：**不仅是"这颗 CPU 是否支持
AVX2"，而是"当前这个进程现在能否真正执行 AVX2，以及为什么"。**

它把每一项指令集能力拆成三个独立层级来报告 —— 硬件支持、操作系统启用、应用可用性 —— 并给出每个判定的
原始 CPUID 证据。

整个程序完全使用 x86-64 NASM 汇编语言编写，**不链接 C 运行库，也不依赖 libc**：

* **Windows** —— PE32+ 可执行文件，唯一导入模块是 `KERNEL32.dll`。
* **Linux** —— 静态链接的 ELF64 可执行文件，无解释器、无动态段、无共享库依赖。

无需安装，复制一个文件即可运行。

---

## 核心能力

| 能力 | 说明 |
|---|---|
| **CPU 身份** | 厂商、品牌字符串、Family/Model/Stepping、CPUID 最大叶子 |
| **CPUID 探索** | 枚举声明最大范围内的全部叶子，包含原始 EAX/EBX/ECX/EDX |
| **三层能力分析** | 针对 14 项指令集，依次判断硬件支持 → 操作系统启用 → 应用可用性 |
| **OS 状态证据** | 每个判定都附带原始寄存器值、leaf:subleaf、寄存器名、位号以及可机读的原因码 |
| **拓扑识别** | 通过 CPUID 叶子 `0x1F`（不可用时回退 `0x0B`）枚举 SMT / 核心 / 封装层级 |
| **缓存识别** | 由 CPUID 叶子 `0x04` 计算 L1/L2/L3 的类型、容量、路数、行大小与共享数 |
| **虚拟化检测** | 在安全门控下检测 CPUID 虚拟化命名空间并识别厂商 |
| **交互式 TUI** | 六个页面，完整键盘导航、窗口缩放处理，空闲 CPU 占用接近零 |
| **命令行** | 稳定的 32 行摘要，外加四种详细诊断视图 |
| **TXT 与 CSV 导出** | 可分享的报告，且绝不会覆盖已存在的文件 |

---

## 功能详解

### CPU 身份与 CPUID 探索

TinyCPU 从 `CPUID.0` 读取厂商字符串，从 `CPUID.0x80000002–4` 读取品牌字符串，并从 `CPUID.1` 解码
Family/Model/Stepping。随后枚举**CPU 自身声明的最大叶子范围内**的全部基础叶子和扩展叶子 —— 它绝不越过
该边界探测，因为越界读取 CPUID 属于未定义行为。

### 三层能力分析

每一项指令集都按三个层级评估：

| 层级 | 回答的问题 | 判定方式 |
|---|---|---|
| **L1 — 硬件支持** | 这颗 CPU 是否具备该特性？ | CPUID 支持位 |
| **L2 — 操作系统启用** | 操作系统是否已提供所需状态？ | `CR0`/`CR4` 门控位，AVX 另需 `XGETBV` |
| **L3 — 应用可用性** | **当前进程**现在能否执行？ | 由 L1 与 L2 按既定规则推导 |

这种分层正是本产品的核心。一颗 CPU 可能在 L1 报告 `SUPPORTED`，而操作系统在 L2 尚未开启相应状态，
导致 L3 实际不可用 —— 只显示扁平"是/否"的工具无法体现这一点。

### OS 状态语义与证据报告

部分门控位是**特权级**的。`CR0.EM`、`CR0.TS`、`CR4.OSFXSR` 与 `CR0.MP` 在用户态无法读取。TinyCPU
因此不会假装测量它们：它陈述架构层面的门控规则，并将原因标记为 `UNOBSERVABLE_PRIVILEGED`。只有 AVX
层级是真正**实测**的 —— 通过在安全门控下执行 `XGETBV`。

原因码明确且稳定：

| 原因码 | 含义 |
|---|---|
| `NO_OS_GATE` | 不存在操作系统仲裁（仅使用通用寄存器的指令集） |
| `TRANSIENT_OS_MANAGED` | `CR0.TS` 惰性保存类 —— 正常 OS 状态，通过 `#NM` + `CLTS` 恢复 |
| `UNOBSERVABLE_PRIVILEGED` | 门控真实存在，但用户态无法读取 |
| `MEASURED` | 通过 `XCR0` 实际观测到门控状态 |
| `LEAF_ABSENT` | CPU 未声明该 CPUID 叶子 |
| `NOT_CHECKED` | 未执行检测 |

### CPU 拓扑与缓存识别

拓扑信息来自 CPUID 叶子 `0x1F`（扩展拓扑），当 `0x1F` 不可用时回退到 `0x0B`。每一层级通过遍历
subleaf 直到全零终止符来枚举，并设有硬上限，确保异常 CPUID 绝不会引发无限循环。

缓存信息来自叶子 `0x04`，容量按文档公式
`(路数+1) × (分区数+1) × (行大小+1) × (组数+1)` 计算，采用 64 位运算，并拒绝溢出与物理上不可能的数值。

### 虚拟化检测及其边界

TinyCPU **仅在 `CPUID.1:ECX[31]` 置位时**才读取 CPUID 虚拟化命名空间，且只读取基础叶子 `0x40000000`。
它报告检测状态、present 位、虚拟化最大叶子以及原始厂商 4CC 标识。

它**不会**把该厂商字符串解释为具体的虚拟化产品。`Microsoft Hv` 被作为标识符报告，而不会被解读成
"你正在 WSL2 容器内的 Hyper-V 上运行"。该推断留给你自行完成。

### 命令行与交互式 TUI

在终端中不带参数运行即进入交互式 TUI。带任意开关运行则输出纯文本，便于管道与重定向。

### 详细 TXT 与 CSV 报告

两种格式均采用独占创建语义：已存在的文件会被**拒绝**，绝不会被覆盖。CSV 使用稳定的列名，并将状态与
数值严格分离，因此空白单元格绝不会被误认为"实测为零"。

---

## 界面截图

以下截图全部取自实际发布的二进制文件（真实 TUI 的终端录制，已剥离 ANSI 转义序列），没有任何伪造。

**概览页（Overview）**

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

**能力矩阵（特性页 Features）**

```text
Instruction Set Capability Matrix--------------------------------------------------------
  CAPABILITY          HW (hardware)    OS (enablement)   USE (app usability)
> MMX     YES           N/A             SUPPORTED
  SSE           YES           N/A             SUPPORTED
  ...
  AVX           YES           YES             SUPPORTED
  AVX2          YES           YES             SUPPORTED
  FMA           YES           YES             SUPPORTED
HW = CPUID bit only.  OS = OS state.  USE = what this process may execute.
```

**拓扑页（Topology）**

```text
Topology, Cache & Hypervisor----------------------------------------------------------------
  NOTE: hypervisor present - figures describe the guest, not the silicon.
Source leaf           CPUID 0x0B (V1 fallback)
  LVL TYPE        LP  X2APIC
  0   SMT        2  0000000a
  1   CORE        32  0000000a
Logical per core 2 logical processors
Logical per pkg  32 logical processors
Cache Hierarchy----------------------------------------------------------------
  1   DATA        48 KiB
  1   INSTRUCTION        32 KiB
  2   UNIFIED        2048 KiB
  3   UNIFIED        24576 KiB
Hypervisor----------------------------------------------------------------
State            DETECTED
Vendor 4CC       Microsoft Hv
Integrity        0 unset / 0
```

更多页面与完整截图：[`docs/assets/tutorial/`](docs/assets/tutorial/)。

---

## 支持的平台与已验证环境

### 架构

仅支持 `x86-64`。这些是 64 位二进制文件，无法在 32 位 x86 系统上运行。

### 实际验证过的内容

| 项目 | 已验证值 |
|---|---|
| CPU | Intel Core i5-14600KF（Raptor Lake，family 6，model 0xB7，stepping 1） |
| Windows | Windows 11，build 26300，原生运行（存在虚拟化） |
| Linux | Ubuntu 20.04.6 LTS，运行于 **WSL2**，内核 `6.18.58.1-microsoft-standard-WSL2` |
| 插槽数 | 单路 |

**已验证：** 在上述环境中，两个平台的二进制文件均能构建、运行并通过完整回归测试。

### 尚未验证的内容

在陌生环境中使用 TinyCPU 前，请先阅读本节。

* **AMD 处理器** —— 从未测试。AMD 缓存叶子 `0x8000001D` 与拓扑叶子 `0x8000001E` **尚未实现**；
  在 AMD CPU 上，缓存部分将报告 `NOT_AVAILABLE`。
* **裸机 Linux** —— 从未测试（仅有 WSL2 环境可用）。
* **多路（多插槽）系统** —— 从未测试。
* **混合架构 P/E 核分类** —— 未解码 CPUID 叶子 `0x1A`，因此核心会被计数但不会分类。
* **容器环境** —— 未测试。
* **Windows 11 以外的版本** —— 未测试。
* **hypervisor-present 位为 0 的客户机** —— 该分支仅由注入测试构建验证，真实硬件从未触发。

TinyCPU **不**声称具备通用 CPU 兼容性。它只报告运行所在机器上实际观测到的内容，并明确标注无法观测的部分。

---

## 下载与运行

TinyCPU 每个平台只有一个文件，无需安装程序，也无任何依赖。

### Windows x86-64

```
tinycpu.exe            41,472 字节
SHA-256  BED48742D8098670BA1A9679AD6D4242F980D32B18A80F135C3CFCA6ABF82295
```

### Linux x86-64

```
tinycpu                95,816 字节
SHA-256  9BAAC2B9EC4317D068305D8E71642349B8CA4772C7270AEFD81095FC773EA04D
```

**Windows** —— 将 `tinycpu.exe` 复制到任意位置，然后在终端中运行：

```bat
tinycpu.exe
```

**Linux** —— 复制文件、赋予执行权限并运行：

```bash
chmod +x tinycpu
./tinycpu
```

**校验下载文件：**

```bash
# Linux
sha256sum tinycpu

# Windows PowerShell
Get-FileHash .\tinycpu.exe -Algorithm SHA256
```

> **注意：** 二进制文件未做代码签名。Windows SmartScreen 可能在首次运行未签名可执行文件时发出警告 ——
> 这在项目当前阶段属正常现象。

---

## 命令行用法

TinyCPU 识别十个开关。不带任何开关运行时，若有终端则进入交互式 TUI，否则退回到纯文本输出。

| 开关 | 输出 |
|---|---|
| *（无）* | 若连接真实终端则进入交互式 TUI，否则输出经典报告 |
| `--cli`、`-c`、`--no-tui`、`--plain` | 强制输出经典 32 行纯文本报告 |
| `--report` | 完整深度诊断报告（10 个部分） |
| `--cpuid` | 原始 CPUID 叶子转储 |
| `--features` | 指令集依赖关系分析 |
| `--topology` | 拓扑、缓存与虚拟化详情 |
| `--export-txt <路径>` | 将深度报告写入文本文件 |
| `--export-csv <路径>` | 将结构化表格写入 CSV 文件 |

> **不存在 `--help` 开关。** 无法识别的参数会被忽略，并输出经典报告。这是经实际验证的行为，
> 而非文档遗漏 —— 参见[教程 2](docs/tutorial/zh-CN/02-cli-usage.md)。

### 退出码

| 退出码 | 含义 |
|---|---|
| `0` | 成功（导出时表示文件已写入） |
| `1` | 导出被拒绝 —— 目标文件已存在 |
| `2` | 导出失败 —— 路径无效或缺少路径参数 |

### 已验证的示例

```bash
# 经典纯文本摘要（32 行）
./tinycpu --cli

# 完整深度报告
./tinycpu --report

# 原始 CPUID 转储
./tinycpu --cpuid

# 导出文本报告（若 report.txt 已存在则失败）
./tinycpu --export-txt report.txt

# 导出 CSV
./tinycpu --export-csv report.csv
```

`--features` 的真实输出：

```text
TinyCPU v0.1.0-dev - Instruction Set Dependency Analysis

# DEPENDENCY RULES
--------------------------------------------------------------------------
CAP      SOURCE       BIT MASK     USABILITY
--------------------------------------------------------------------------
MMX      0x00000001:0   0x00800000  SUPPORTED
SSE      0x00000001:0   0x02000000  SUPPORTED
...
```

完整输出记录：[`docs/assets/tutorial/cli-*.txt`](docs/assets/tutorial/)。

---

## TUI 用法与键盘操作

在终端窗口中不带参数启动即可。

### 页面

| 按键 | 页面 | 内容 |
|---|---|---|
| `1` | **概览 Overview** | CPU 身份、架构、运行环境 |
| `2` | **特性 Features** | 三层能力矩阵 |
| `3` | **CPUID** | 可滚动的原始叶子/subleaf 转储 |
| `4` | **系统 System** | 操作系统、平台、虚拟化、检测范围 |
| `5` | **拓扑 Topology** | 拓扑层级、缓存层次、虚拟化信息 |
| `6` | **导出 Export** | 将报告写入配置的路径 |

### 操作

| 按键 | 动作 |
|---|---|
| `上` / `下` | 在页面内移动选择项 |
| `左` / `右` | 上一页 / 下一页（循环） |
| `Tab` | 下一页 |
| `Shift+Tab` | 上一页 |
| `1`–`6` | 直接跳转到指定页面 |
| `Enter` | 执行所选动作 |
| `R` | 重新执行检测 |
| `F1` | 帮助浮层 |
| `Esc` | 返回概览页 |
| `Q` | 退出（恢复终端状态） |

TUI 空闲时 CPU 占用约为 0% —— 它阻塞等待控制台输入，而非忙轮询。

---

## TXT 与 CSV 导出

两种导出方式：

**从命令行** —— 仅当文件不存在时才会创建：

```bash
./tinycpu --export-txt report.txt
./tinycpu --export-csv report.csv
```

**从 TUI** —— 进入页面 `6`，选择 *Action*，按 `Enter`。报告将写入该页显示的路径。

### 覆盖保护

两个平台均使用独占创建语义（Windows 为 `CREATE_NEW`，Linux 为 `O_EXCL`）。若目标已存在，导出会被
**拒绝**，且原有文件保持逐字节不变：

```text
$ ./tinycpu --export-txt report.txt     # 第一次
$ echo $?
0
$ ./tinycpu --export-txt report.txt     # 第二次
$ echo $?
1
```

如需重新导出，请删除或重命名该文件。

### CSV 内容

包含七个使用稳定列名的部分 —— `environment`、`capabilities`、`topology`、`cache`、`hypervisor`、
`integrity`、`limitations`。状态列始终与数值列分离，因此空白数值单元格表示"未计算"，绝不表示"零"。

真实样例：[`docs/assets/tutorial/export-sample.csv`](docs/assets/tutorial/export-sample.csv)。

---

## 技术架构

### 源码结构

```text
src/
  cpuid.asm            CPUID 指令封装、XGETBV
  cpuid_explore.asm    有界叶子/subleaf 枚举
  cpu_info.asm         厂商、品牌、Family/Model/Stepping
  features.asm         指令集检测、AVX/XGETBV 安全门控
  cap_table.asm        14 项能力定义及其规则
  capability.asm       三层推导引擎
  topo_collect.asm     拓扑 / 缓存 / 虚拟化采集
  topo_cpuid.asm       拓扑层的真实 CPUID 提供者
  environ_hv.asm       虚拟化检测门控
  win_environ.asm      Windows 操作系统版本检测
  linux_environ.asm    Linux 发行版与内核检测
  report.asm           经典 32 行报告
  report5.asm          三层矩阵与证据格式化器
  report6.asm          深度诊断报告
  report_topo.asm      拓扑 / 缓存 / 虚拟化视图
  export6.asm          TXT 与 CSV 导出
  tui.asm, tui_pages.asm, tui.inc     交互式 TUI
  win_*.asm, linux_*.asm              平台后端
  shared.inc, capability.inc, topo.inc, environ.inc, tui.inc
```

### 运行时依赖说明

| 平台 | 依赖结论 |
|---|---|
| Windows | 仅 `KERNEL32.dll` —— 导入 16 个函数，**无 CRT**，无 MSVCRT/UCRT/VCRuntime |
| Linux | 静态 ELF64 —— `PT_INTERP` 为 0、无动态段、未定义符号 0、重定位 0 |

Windows 二进制导入的函数：`GetStdHandle`、`GetLastError`、`Sleep`、
`GetNumberOfConsoleInputEvents`、`GetConsoleMode`、`SetConsoleMode`、`ReadConsoleInputW`、
`GetConsoleScreenBufferInfo`、`WriteConsoleW`、`CreateFileW`、`WriteFile`、`CloseHandle`、
`ExitProcess`、`GetCommandLineW`、`GetModuleHandleW`、`GetProcAddress`。

### AVX 安全门控

如果 CPU/操作系统未声明 `OSXSAVE`，执行 `XGETBV` 会触发 `#UD` —— 直接杀死进程。TinyCPU 只在确认
`CPUID.1:ECX[27]` 后才会执行 `XGETBV`，并通过故障注入证明这一点：将 `OSXSAVE` 强制置零的构建被验证为
**不会**调用 `XGETBV`、AVX/AVX2/FMA 报告为不可用，且 BMI1/BMI2 不受影响。

### 构建与测试

使用 NASM 汇编，并在不链接 C 运行库的情况下完成链接。

```powershell
# Windows
nasm -f win64 -I src/ -o build/<m>.obj src/<m>.asm
link /subsystem:console /machine:x64 /entry:tc_entry /nodefaultlib ...
```

```bash
# Linux
nasm -f elf64 -I src/ -o obj/<m>.o src/<m>.asm
ld -m elf_x86_64 -static -nostdlib --build-id=none -e _start -o tinycpu obj/*.o
```

### 持续集成

每次推送到 `main` 都会在 GitHub 托管运行器上执行
[`.github/workflows/ci.yml`](.github/workflows/ci.yml)。它**不会**部署、打标签或发布任何内容，
也**不需要**任何密钥。它会检查：

* Linux 构建能够汇编并链接，且**已发布的发布产物**仍与其记录的 SHA-256 一致
  （全新构建的哈希会被报告但不作断言 —— 其字节取决于宿主机上的汇编器与链接器版本）；
* 静态链接保证成立 —— `PT_INTERP` 为 0、未定义符号为 0；
* 每个命令行视图都产出真实内容，深度报告包含全部十个部分，且两项规则完整性计数均为 0；
* TXT/CSV 导出可用，覆盖保护仍以退出码 1 / 2 拒绝；
* **已发布的 Windows 二进制**能够运行，不包含开发者绝对路径，并通过其隐私回归检查；
* 仓库中每个 Markdown 相对链接均可解析，文档中的哈希与实际文件一致，
  历史 P6-D 二进制未被改动，且 `LICENSE` 为 Apache-2.0。

`tests/` 下依赖硬件的回归套件需要真实 Windows 控制台和特定 CPUID 行为，因此以手动方式运行，
结果记录在 `reports/` 中。

---

## 测试与验证摘要

| 测试套件 | 检查项 | 结果 |
|---|---|---|
| 平台验收（Windows） | 51 | PASS |
| 环境识别 + 规则完整性（Windows） | 20 | PASS |
| 拓扑 / 缓存 / 虚拟化（Windows） | 42 | PASS |
| CPUID 注入（Windows） | 22 | PASS |
| 深度报告 + 导出 + TUI 页（Windows） | 63 | PASS |
| TUI 真实控制台（Windows） | 34 | PASS |
| AVX 故障注入（Windows） | 8 | **PROVEN** |
| 平台验收（Linux） | 52 | PASS |
| AVX 故障注入（Linux） | 9 | **PROVEN** |
| **合计** | **301** | **301 PASS，0 FAIL** |

测试按类型标注，从不混淆：

* **RUN** —— 在真实硬件上执行发布二进制。
* **INJECT** —— 执行内含 CPUID 测试替身的专用构建，以驱动真实硬件不会按需产生的失败路径。
* **STATIC** —— 检查源码或产物文本。

详细证据：[`reports/P6-D/`](reports/P6-D/) 与 [`reports/P6-C/`](reports/P6-C/)。

---

## 已知限制

* **AMD 未测试。** AMD 专用的缓存与拓扑叶子尚未实现。
* **裸机 Linux 未测试。** 仅有 WSL2 环境可用。
* **多路系统未测试。**
* **混合架构 P/E 核未分类** —— 未解码叶子 `0x1A`。
* **在虚拟化环境中，拓扑与缓存描述的是客户机**，而非物理芯片。TinyCPU 会在每个受影响的页面上明确说明，
  而不会把客户机数值当作物理硬件呈现。
* **特权门控位不会被测量。** 用户态无法读取 `CR0`/`CR4`；工具报告架构规则并标记为
  `UNOBSERVABLE_PRIVILEGED`。
* **`0x40000000` 以上的虚拟化叶子被有意不读取。**
* **二进制文件未做代码签名。**
* **发布溯源**同时记录于 `reports/` 下的 SHA-256 清单，因此产物可在 Git 历史之外独立校验。
* **未进行长时间稳定性测试。**

完整清单：[`reports/P6-D/P6-D-KNOWN-LIMITATIONS.md`](reports/P6-D/P6-D-KNOWN-LIMITATIONS.md)。

---

## 许可证

**TinyCPU 依据 [Apache License 2.0](LICENSE) 发布。**

版权所有 (c) 2026 **Lei Meng（孟磊）**（Copyright (c) 2026 Lei Meng）

完整许可证文本位于本仓库根目录的 [`LICENSE`](LICENSE) 文件，官方标准版本发布于
<https://www.apache.org/licenses/LICENSE-2.0>。

### 这意味着什么

| 权利 | 是否授予 |
|---|---|
| 商业使用 | ✅ 允许 |
| 修改 | ✅ 允许 |
| 分发 | ✅ 允许 |
| 私人使用 | ✅ 允许 |
| 专利使用 | ✅ 允许 —— **明确的专利授权** |
| 再许可 | ✅ 允许 |
| 商标使用 | ❌ 未授予 |
| 责任 / 担保 | ❌ 不提供 |

### 你的义务

如果你分发 TinyCPU 或基于它创作的作品，你必须：

* 附带一份 Apache License 2.0 副本；
* 保留所有版权、专利、商标与署名声明；
* 说明你对修改过的文件所做的更改；
* 若有 `NOTICE` 文件则一并附带（见下文）；
* 未经许可不得使用作者商标。

### 第三方声明

TinyCPU **不包含任何第三方运行时依赖**。两个二进制文件均由本仓库自有的汇编源码构建，没有内嵌
第三方库、没有包管理清单、也没有链接第三方代码。Windows 二进制仅导入操作系统的
`KERNEL32.dll`；Linux 二进制为静态链接，不依赖任何外部库。

因此：

* **无需提供 `NOTICE` 文件**，实际也未提供 —— 因为不存在需要承载的第三方署名。这不是疏漏。
* TinyCPU 采用 Apache-2.0 **并不**意味着任何依赖是 Apache-2.0；它只是说明不存在依赖。
* Apache License 2.0 本身是 Apache Software Foundation 以其自身条款发布的文件，此处为引用，
  而非作为第三方代码打包。

### 此前的许可状态

在本次发布之前，TinyCPU 未附带任何许可证。此前所有版本均在没有明确授权的情况下发布。
Apache License 2.0 适用于本版本及后续版本；它无法追溯授予针对更早发布的、无许可证副本的权利。

---

## 文档

| 文档 | 内容 |
|---|---|
| [README.md](README.md) | English README |
| [教程 1 —— 下载与首次运行](docs/tutorial/zh-CN/01-download-and-first-launch.md) | 快速上手 |
| [教程 2 —— 命令行用法](docs/tutorial/zh-CN/02-cli-usage.md) | 每个开关，均已验证 |
| [教程 3 —— 交互式 TUI](docs/tutorial/zh-CN/03-interactive-tui.md) | 全部六个页面与按键 |
| [教程 4 —— 能力解读](docs/tutorial/zh-CN/04-capability-interpretation.md) | 三层模型详解 |
| [教程 5 —— 深度报告与导出](docs/tutorial/zh-CN/05-deep-report-and-export.md) | TXT 与 CSV 流程 |
| [教程 6 —— 平台说明与故障排查](docs/tutorial/zh-CN/06-platform-notes.md) | Windows、Linux、常见错误 |

英文教程：[`docs/tutorial/en/`](docs/tutorial/en/)。

发布交付报告：[`reports/FINAL-RELEASE/FINAL-DELIVERY-REPORT.md`](reports/FINAL-RELEASE/FINAL-DELIVERY-REPORT.md)。

---

## 作者与联系方式

**Lei Meng（孟磊）**
**邮箱：evangel2022@163.com**

欢迎通过以上邮箱提交缺陷报告、提出问题或咨询许可证事宜。

---

<sub>TinyCPU `v0.1.0-dev` · 预发布版本 · 中文 README · [English](README.md)</sub>
