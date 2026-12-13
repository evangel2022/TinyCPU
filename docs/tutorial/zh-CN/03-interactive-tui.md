# 教程 3 —— 交互式 TUI

**[English](../en/03-interactive-tui.md)** · 中文

| | |
|---|---|
| **作者** | **Lei Meng（孟磊）** |
| **邮箱** | **evangel2022@163.com** |

---

## 启动

在终端窗口中不带参数运行：

```bash
./tinycpu
```

TinyCPU 会检查是否连接了真实控制台。若已连接则启动 TUI；若输出被重定向或管道化，则自动退回纯文本
报告 —— 你无需记住任何标志位。

本教程中的所有界面均截取自真实程序（终端录制后剥离 ANSI 转义序列，展示程序实际绘制的字符内容）。

---

## 布局

每个页面共享同一框架：

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6      <- 标签栏
Page Title------------------------------------------------------  <- 标题 + 分隔线
  content...
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

标签栏显示全部六个页面及其对应跳转数字。底行始终列出可用按键。

---

## 页面 1 —— 概览（Overview）

按 `1`。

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

**告诉你什么：**CPU 厂商、型号、修订版本，以及你所在的运行环境。`Environment` 行本身也是检测结果 ——
TinyCPU 在启动时读取操作系统身份，而非假定。

**预期结果：**你自己机器的身份信息。上面的数值来自测试机。

---

## 页面 2 —— 特性（Features）

按 `2`。

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
Instruction Set Capability Matrix--------------------------------------------------------
  CAPABILITY          HW (hardware)    OS (enablement)   USE (app usability)
> MMX     YES           N/A             SUPPORTED
  SSE           YES           N/A             SUPPORTED
  SSE2          YES           N/A             SUPPORTED
  SSE3          YES           N/A             SUPPORTED
  SSSE3         YES           N/A             SUPPORTED
  SSE4.1        YES           N/A             SUPPORTED
  SSE4.2        YES           N/A             SUPPORTED
  AES-NI        YES           N/A             SUPPORTED
  POPCNT        YES           N/A             SUPPORTED
  AVX           YES           YES             SUPPORTED
  AVX2          YES           YES             SUPPORTED
  FMA           YES           YES             SUPPORTED
  BMI1          YES           N/A             SUPPORTED
  BMI2          YES           N/A             SUPPORTED
HW = CPUID bit only.  OS = OS state.  USE = what this process may execute.
```

**如何阅读：**三列对应三个层级。

* **HW** —— CPUID 中该位是否置位？显示 `YES` / `NO`。
* **OS** —— 操作系统是否已启用所需状态？显示 `YES`、`NO`，或在该能力根本不存在 OS 门控时显示 `N/A`。
* **USE** —— 当前进程能否执行？始终是四个状态词之一。

注意 MMX/SSE/POPCNT/BMI 的 OS 列为 `N/A`，而 AVX 为 `YES`。这正是工具的价值所在：只有 AVX 需要一种
TinyCPU 能够实际观测到的、由操作系统启用的状态。

> **关于渲染的说明：**TUI 为了窄列显示，将分层数值压缩为 `YES` / `NO` / `N/A`。完整的四词词表
> （`SUPPORTED`、`NOT_SUPPORTED`、`NOT_AVAILABLE`、`NOT_CHECKED`）完整出现在 `--report` 与
> `--export-csv` 中。参见[教程 4](04-capability-interpretation.md)。

---

## 页面 3 —— CPUID

按 `3`。使用 `上` / `下` 滚动。

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
CPUID Explorer----------------------------------------------------------------------
     LEAF      SL   EAX        EBX        ECX        EDX
> 0x00000000  sl 0  0x0000001c  0x756e6547  0x6c65746e  0x49656e69
  0x00000001  sl 0  0x000b0671  0x0a200800  0xfffa3223  0x1f8bfbff
  0x00000004  sl 0  0x3c004121  0x02c0003f  0x0000003f  0x00000000
  ...
Only leaves within CPUID.0 / CPUID.0x80000000 max-leaf are read.
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

**告诉你什么：**CPU 声明的每个叶子的原始寄存器值。这是其他所有页面推导所依据的事实基础。

叶子 `0x00000000` 回读 `EAX=0x1c`（最大基础叶子）以及 EBX/EDX/ECX 中的厂商字节。你可以用这三个字自行
验证厂商解码。

底行是保证而非装饰：**工具不会读取超出声明最大值的内容**。

---

## 页面 4 —— 系统（System）

按 `4`。

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
System & Environment------------------------------------------------
> OS:  Ubuntu 20.04.6 LTS
  Platform:      Linux x86-64
  Environment:   Linux
  Virtualisation: Hypervisor present (CPUID.1:ECX[31]=1)
  Architecture:  x86-64 (AMD64)
  Terminal Size: 100x32 cells
  Interaction:   Interactive TUI
CPU data reflects what this process is shown, not necessarily bare metal.
Detection scope of this build:
  CPUID leaves queried : 0x0..0x0000001c  and 0x80000000..0x80000008
  Instructions used    : CPUID and, only when OSXSAVE is set, XGETBV
  Not detected         : cache/TLB, frequency, benchmark, AVX-512
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

**告诉你什么：**检测到的操作系统、平台、是否虚拟化，以及 —— 重要的是 —— **工具检测不到什么**。

在信任其他任何页面之前，请先阅读本页。在虚拟化环境下，你看到的一切都是客户机视角。

---

## 页面 5 —— 拓扑（Topology）

按 `5`。

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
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
  Sources: CPUID leaves 0x1F/0x0B, 0x04, 0x40000000. See --report for
```

**告诉你什么：**

| 行 | 含义 |
|---|---|
| `Source leaf` | 产生该拓扑的 CPUID 叶子。优先 `0x1F`；不可用时回退 `0x0B`。 |
| `LVL / TYPE / LP` | 该层级上的逻辑处理器数量 |
| `X2APIC` | 当前处理器的 x2APIC ID |
| `Cache Hierarchy` | 层级、类型与容量（KiB） |
| `Vendor 4CC` | 原始虚拟化标识符 |

**客户机警告为何重要：**本截图报告每封装 **32** 个逻辑处理器。同一台物理机在原生 Windows 下报告
**20** 个。两者都是各自环境所暴露的结果；两者都不是芯片本身。TinyCPU 会明确说明，而不是把客户机数值
当作硬件呈现。

**厂商字符串未被解释。**`Microsoft Hv` 仅作为证据报告。TinyCPU 不声称知道它对应哪个具体产品。

---

## 页面 6 —— 导出（Export）

按 `6`。

```text
 Overview1  Features2  CPUID3  System4  Topology5  Export6
Export Diagnostic Report--------------------------------------------------
> Action: Write plain-text diagnostic report
  Target Path:   tinycpu-report.txt
Writes a plain-text report. Existing files are never overwritten.
Select 'Action' and press Enter to write it.
Report preview (written file contains):
  + identity, 3-layer matrix, raw evidence, XSAVE block
  AVX L1 hardware  : SUPPORTED
  AVX L2 OS enabled: SUPPORTED
  AVX L3 usable    : SUPPORTED
  XCR0             : 0x00000007
Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit
```

**导出方法：**用 `上`/`下` 选中 `Action`（默认第一项），按 `Enter`。文件将写入页面显示的路径。

**覆盖保护：**如果文件已存在，导出会被**拒绝**，状态行会说明原因。你原有的文件绝不会被改动。若要重新
导出，请删除它或更改目标文件名。

详见[教程 5](05-deep-report-and-export.md)。

---

## 键盘参考

| 按键 | 动作 |
|---|---|
| `上` / `下` | 在当前页面内移动选择项 |
| `左` / `右` | 上一页 / 下一页，循环 |
| `Tab` | 下一页 |
| `Shift+Tab` | 上一页 |
| `1`–`6` | 直接跳转到指定页面 |
| `Enter` | 执行所选动作 |
| `R` | 重新执行检测（从睡眠恢复后有用） |
| `F1` | 帮助浮层 |
| `Esc` | 返回概览页 |
| `Q` | 退出并恢复终端 |

### 调整窗口大小

随时调整终端大小都可以 —— TUI 会按新尺寸重绘。

如果窗口太小无法绘制页面，TinyCPU 会显示尺寸过小警告，而不会输出乱码。放大窗口后页面恢复。

### 空闲行为

TUI 阻塞等待键盘输入，空闲时 CPU 占用约 0%。它不会忙轮询。

---

## 安全退出

按 `Q`。TinyCPU 会恢复它改动过的控制台状态（光标、颜色、输入模式）。

如果终端在异常中断后（例如强制杀死进程）显示异常，在该终端输入 `reset` 即可恢复。控制台恢复由项目的
测试套件覆盖；若你发现可稳定复现的失败案例，请报告。

---

## 故障排查

| 现象 | 原因与解决 |
|---|---|
| 显示纯文本而非 TUI | 未连接真实终端（输出被管道化或重定向）。请在终端中直接运行，或有意使用 `--cli`。 |
| TUI 不响应按键 | 确认终端窗口已获得焦点。 |
| 页面显示小窗口警告 | 增大终端尺寸。 |
| 颜色显示异常 | TUI 使用 ANSI 颜色。请将终端设为支持颜色的配置。 |
| 退出后出现乱码 | 执行 `reset`。 |

---

## 下一步

* [教程 4 —— 能力解读](04-capability-interpretation.md)
* [教程 5 —— 深度报告与导出](05-deep-report-and-export.md)

---

**作者：** Lei Meng · **邮箱：** evangel2022@163.com
