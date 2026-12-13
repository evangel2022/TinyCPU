# 教程 2 —— 命令行用法

**[English](../en/02-cli-usage.md)** · 中文

| | |
|---|---|
| **作者** | **Lei Meng（孟磊）** |
| **邮箱** | **evangel2022@163.com** |

---

## 关于"帮助"输出

TinyCPU **没有 `--help` 开关**。这是当前构建经实际验证的行为，不是文档遗漏。

如果你传入 `--help`、`-h`、`--version`、`-v` 或任何其他无法识别的参数，TinyCPU 会**忽略它并输出
经典的 32 行报告**：

```bash
$ ./tinycpu --help
TinyCPU v0.1.0-dev
Platform: Linux x86-64
Execution Environment: Linux
...
$ echo $?
0
```

因此下面的开关表**就是**帮助文本。每一项都已针对发布二进制实际执行，并记录了输出。

---

## 完整开关列表

| 开关 | 输出 | 行数 |
|---|---|---|
| *（无）* | 若连接真实终端则进入交互式 TUI，否则输出经典报告 | — |
| `--cli` | 经典纯文本报告 | 32 |
| `-c` | 同 `--cli` | 32 |
| `--no-tui` | 同 `--cli` | 32 |
| `--plain` | 同 `--cli` | 32 |
| `--report` | 深度诊断报告，共 10 个部分 | 125 |
| `--cpuid` | 原始 CPUID 叶子转储 | 46 |
| `--features` | 指令集依赖关系分析 | 31 |
| `--topology` | 拓扑、缓存与虚拟化详情 | 31 |
| `--export-txt <路径>` | 将深度报告写入文件 | — |
| `--export-csv <路径>` | 将结构化表格写入 CSV 文件 | — |

行数取自测试机上的 Linux 构建；实际行数随 CPU 暴露的 CPUID 叶子与条目数量而变化。

---

## 1. 经典报告

**四个开关做同一件事** —— 强制输出纯文本而非 TUI：`--cli`、`-c`、`--no-tui`、`--plain`。

```bash
./tinycpu --cli
```

```text
TinyCPU v0.1.0-dev
Platform: Linux x86-64
Execution Environment: Linux

CPU Vendor: GenuineIntel
CPU Brand: Intel(R) Core(TM) i5-14600KF
Family: 0x00000006 (6)
Model: 0x000000b7 (183)
Stepping: 0x00000001 (1)

CPUID Max Leaf (Basic): 0x0000001c (28)
CPUID Max Leaf (Extended): 0x80000008 (2147483656)

Instruction Set:
MMX: SUPPORTED
SSE: SUPPORTED
...
BMI2: SUPPORTED
```

**预期结果：**恰好 32 行 ASCII 文本，无 ANSI 颜色码，退出码 `0`。该输出与项目最初 P1 版本逐字节相同，
可作为回归检查基准。

**适用场景：**管道传给 `grep`、保存到文件，或在会破坏颜色的终端上阅读。

---

## 2. 深度诊断报告

```bash
./tinycpu --report
```

这是 TinyCPU 提供的最完整单一视图，包含十个部分：

```text
# IDENTITY
# THREE-LAYER CAPABILITY MATRIX
# RAW EVIDENCE (source of every verdict above)
# XSAVE / AVX STATE EVIDENCE
# RULE INTEGRITY
# CPU TOPOLOGY
# CACHE HIERARCHY
# HYPERVISOR
# DATA PROVENANCE
# DETECTION LIMITS
```

真实输出节选：

```text
# RULE INTEGRITY
--------------------------------------------------------------------------
  Capabilities with unassigned L2_REASON : 0   (g_cap_unset_count; ...)
  Unrecognised rule dispatch errors     : 0   (g_cap_rule_errors; ...)
  Integrity verdict                     : consistent
```

```text
# CPU TOPOLOGY
--------------------------------------------------------------------------
  Source leaf   : CPUID leaf 0x0B (V1 fallback; 0x1F unavailable)
  !! Hypervisor present: these figures describe the GUEST, not the silicon.

LVL  TYPE                LP-COUNT  SHIFT  X2APIC-ID
0    SMT            2           1         0x00000008
1    CORE           32          5         0x00000008

  Logical processors per core    : 2
  Logical processors per package : 32
```

**预期结果：**退出码 `0`，约 125 行。

**完整性部分为何重要：**如果将来新增某项能力却没有配套规则，`unassigned L2_REASON` 计数将变为非零，
判定会显示 `INCONSISTENT`。工具不会悄无声息地报告一项它并不理解的能力。

---

## 3. 原始 CPUID 转储

```bash
./tinycpu --cpuid
```

```text
TinyCPU v0.1.0-dev - CPUID Deep Dump

LEAF          SL   EAX         EBX         ECX         EDX         
0x00000000    sl 0  0x0000001c  0x756e6547  0x6c65746e  0x49656e69
0x00000001    sl 0  0x000b0671  0x0a200800  0xfffa3223  0x1f8bfbff
0x00000004    sl 0  0x3c004121  0x02c0003f  0x0000003f  0x00000000
...
```

**预期结果：**从 `0x0` 到声明的最大基础叶子的全部叶子，以及从 `0x80000000` 到声明的最大扩展叶子的全部
扩展叶子。

**重要说明：**TinyCPU 绝不会读取超出 CPU 自身声明最大值的叶子。越界读取属于未定义行为，工具拒绝这样做。

**可以做什么：**解码 `0x00000000` 以查看 EBX/EDX/ECX 中的厂商字符串
（`0x756e6547` = "Genu"，`0x6c65746e` = "ntel"，`0x49656e69` = "ineI"）。

---

## 4. 指令集依赖分析

```bash
./tinycpu --features
```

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

每一行显示 **CPUID 来源**（`leaf:subleaf`）、正在测试的 **位掩码**，以及由此得出的可用性。这是"告诉我
为什么"视图。

---

## 5. 拓扑、缓存与虚拟化

```bash
./tinycpu --topology
```

```text
# CPU TOPOLOGY  (P6-B)
--------------------------------------------------------------------------
  Source leaf   : CPUID leaf 0x0B (V1 fallback; 0x1F unavailable)
  !! Hypervisor present: these figures describe the GUEST as this process sees it, not the silicon.

LVL  TYPE                LP-COUNT  SHIFT  X2APIC-ID
0    SMT            2           1         0x00000008
1    CORE           32          5         0x00000008

# CACHE HIERARCHY  (P6-B)
--------------------------------------------------------------------------
LVL  TYPE                SIZE    WAYSxLINE  SHARED-BY
1    DATA           49152B            12x64       1
1    INSTRUCTION    32768B            8x64        1
2    UNIFIED        2097152B          16x64       1
3    UNIFIED        25165824B         12x64       31

# HYPERVISOR INFO  (P6-B)
--------------------------------------------------------------------------
  State         : DETECTED
  Present bit   : CPUID.1:ECX[31] = 1
  Max HV leaf   : 0x4000000b
  Vendor (4CC)  : Microsoft Hv
```

**请仔细阅读客户机警告。**在虚拟化环境下，这些数字描述的是你所在的虚拟机，而非物理 CPU。同一台机器在
原生 Windows 下报告 20 个逻辑处理器，在 WSL2 下报告 32 个 —— 两者都"正确"，都是虚拟的。

---

## 6. 导出

```bash
./tinycpu --export-txt report.txt
./tinycpu --export-csv report.csv
```

详见[教程 5](05-deep-report-and-export.md)。

---

## 退出码 —— 已验证

| 退出码 | 含义 |
|---|---|
| `0` | 成功（所有只读视图，以及成功的导出） |
| `1` | 导出被拒绝，目标文件已存在 |
| `2` | 导出失败：路径无效，或缺少路径参数 |

只有导出开关可能返回非零值。所有只读开关均返回 `0`，包括无法识别开关被忽略的情况。

---

## 快速参考

```bash
./tinycpu                 # 终端中进入 TUI，否则输出纯文本
./tinycpu --cli           # 强制输出 32 行报告
./tinycpu --report        # 深度报告，10 个部分
./tinycpu --cpuid         # 原始 CPUID 叶子
./tinycpu --features      # 每项能力的来源与位
./tinycpu --topology      # 拓扑、缓存、虚拟化
./tinycpu --export-txt f  # 将文本报告写入 f
./tinycpu --export-csv f  # 将 CSV 报告写入 f
```

---

## 故障排查

| 现象 | 原因与解决 |
|---|---|
| `--help` 输出的是 CPU 信息而非帮助 | 不存在 `--help`。参见本页开头。 |
| 导出返回退出码 1 | 目标文件已存在。删除或重命名它，或换一个路径。 |
| 导出返回退出码 2 | 目录不存在，或忘记提供路径参数。 |
| 管道输出时仍然像 TUI | 你连接了终端。加上 `--cli` 强制纯文本。 |

---

## 下一步

* [教程 3 —— 交互式 TUI](03-interactive-tui.md)
* [教程 4 —— 能力解读](04-capability-interpretation.md)

---

**作者：** Lei Meng · **邮箱：** evangel2022@163.com
