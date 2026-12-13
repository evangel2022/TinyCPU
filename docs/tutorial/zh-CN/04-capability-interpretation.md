# 教程 4 —— 能力解读

**[English](../en/04-capability-interpretation.md)** · 中文

| | |
|---|---|
| **作者** | **Lei Meng（孟磊）** |
| **邮箱** | **evangel2022@163.com** |

---

## 为什么单一"是/否"不够

问"这颗 CPU 是否支持 AVX2"，简单工具会读取一个 CPUID 位然后回答"是"。但对**你的进程**而言，即使机器
该位已置位，这个答案也可能是错的。

一条指令能够执行，必须同时满足三件事：

1. **CPU** 必须物理实现该特性。
2. **操作系统**必须已启用所需的处理器状态。
3. **你的进程**在当前上下文中必须被允许使用它。

TinyCPU 将这三者报告为三个层级 —— L1、L2、L3 —— 并给出每一层的证据。

---

## 三个层级

| 层级 | 名称 | 回答的问题 | 判定依据 |
|---|---|---|---|
| **L1** | 硬件支持 | 芯片是否实现该特性？ | CPUID 支持位 |
| **L2** | 操作系统启用 | 操作系统是否已启用所需状态？ | `CR0`/`CR4` 门控，AVX 另需 `XCR0` |
| **L3** | 应用可用性 | 当前进程现在能否执行？ | 由 L1 与 L2 推导 |

### 一个具体例子

考虑两台机器：

* **A** —— CPU 支持 AVX，操作系统已启用。L1=SUPPORTED，L2=SUPPORTED，L3=SUPPORTED。
* **B** —— CPU 支持 AVX，但操作系统未启用 XSAVE 状态。L1=SUPPORTED，L2=NOT_AVAILABLE，
  L3=NOT_SUPPORTED。

两颗 CPU 都"支持 AVX"。但只有一台能运行你的 AVX 代码。扁平化报告无法区分二者，TinyCPU 可以。

---

## 四个状态值

每项能力的每一层都用且仅用四个词之一报告。这四个词构成完整词表 —— TinyCPU 从不发明第五个。

| 状态 | 含义 |
|---|---|
| **`SUPPORTED`** | 该层条件已满足 |
| **`NOT_SUPPORTED`** | 该层条件明确未满足 |
| **`NOT_AVAILABLE`** | 该层不适用于此能力，或不存在此类信息 |
| **`NOT_CHECKED`** | 未执行检测 |

### 三者并不相同，混淆它们是真实的缺陷

最需要区分的：

> **`NOT_AVAILABLE` 不表示不支持，`NOT_CHECKED` 也不表示不支持。**

* **`NOT_AVAILABLE`** 表示"此概念在此处不适用"。对 MMX、POPCNT、BMI1 和 BMI2 而言，不存在需要启用的
  OS 管理状态，因此 L2 为 `NOT_AVAILABLE` —— 该层本就不存在，而非失败。
* **`NOT_CHECKED`** 表示"我们没执行检查"。它描述的是**工具**的状态，而非 **CPU** 的状态。
* **`NOT_SUPPORTED`** 是唯一表示"这不会工作"的值。

如果你在构建兼容性检查，只有 `NOT_SUPPORTED` 应被视为失败。其余两者应视为"该层无信息"。

---

## 阅读证据

每项能力都附带证据。来自 `--report`：

```text
# RAW EVIDENCE (source of every verdict above)
--------------------------------------------------------------------------
CAP        SOURCE          REG   BIT       RAW VALUE  OS-REQ (spec)
MMX       0x00000001:0    EDX   bit 23  raw 0x1f8bfbff    MMX_STATE(EM/TS)
SSE       0x00000001:0    EDX   bit 25  raw 0x1f8bfbff    XMM_STATE(EM/OSFXSR)
POPCNT    0x00000001:0    ECX   bit 23  raw 0xfffa3223    NONE
AVX       0x00000001:0    ECX   bit 28  raw 0xfffa3223    XSAVE(OSXSAVE+XCR0)
```

每一列都可独立核查：

| 列 | 含义 |
|---|---|
| `SOURCE` | 读取的是哪个 CPUID 叶子与 subleaf |
| `REG` | 哪个寄存器（EAX/EBX/ECX/EDX）承载该位 |
| `BIT` | 该寄存器内的位号 |
| `RAW VALUE` | 实际返回的寄存器值 |
| `OS-REQ (spec)` | **规范**规定该能力受何种门控 |

你可以自行验证任何 L1 判定：取 `RAW VALUE`，右移 `BIT` 位，取最低位。这正是 TinyCPU 所做的。

---

## L2 原因码

由于 L2 常常无法直接测量，TinyCPU 记录 L2 取值**为什么**是这样。

| 原因码 | 含义 |
|---|---|
| `NO_OS_GATE` | 完全不存在操作系统仲裁（仅使用通用寄存器的指令集） |
| `TRANSIENT_OS_MANAGED` | `CR0.TS` 惰性保存类 —— 正常 OS 状态，自动恢复 |
| `UNOBSERVABLE_PRIVILEGED` | 门控真实存在，但用户态无法读取 |
| `MEASURED` | 门控状态已被实际观测 |
| `LEAF_ABSENT` | CPU 未声明该 CPUID 叶子 |
| `NOT_CHECKED` | 未执行检测 |

### 为什么 `UNOBSERVABLE_PRIVILEGED` 才是诚实的答案

门控位 `CR0.EM`、`CR0.TS`、`CR4.OSFXSR` 与 `CR0.MP` 属于**特权寄存器**。用户态进程无法读取它们。任何
声称在用户态"测量"了这些位的工具，要么在说谎，要么读的是别的东西。

TinyCPU 陈述架构层面的门控规则，并标记为 `UNOBSERVABLE_PRIVILEGED`。它告诉你规则怎么说，并承认自己
无法观测当前值。

### 为什么 `MEASURED` 只出现在 AVX 上

对 AVX 而言，门控状态存储在 `XCR0` 中，而 `XCR0` **可以**通过 `XGETBV` 从用户态读取 —— 前提是 CPU
声明了 `OSXSAVE`。因此 AVX 是 TinyCPU 唯一报告真实测量结果的家族。

若 `OSXSAVE` 未置位，执行 `XGETBV` 会触发 `#UD`（杀死进程），因此 TinyCPU 只在确认 `CPUID.1:ECX[27]`
后才执行它。这已通过测试套件中的故障注入证明：强制 `OSXSAVE` 为零的构建经验证绝不会调用 `XGETBV`。

---

## 四条推导规则

TinyCPU 使用恰好四条规则由 L1、L2 推导 L3。这些规则由 `--features` 与 `--report` 输出。

| 规则 | 适用能力 | L3 | 原因码 |
|---|---|---|---|
| **R1 — 仅通用寄存器** | POPCNT、BMI1、BMI2 | `L3 = L1` | `NO_OS_GATE` |
| **R3 — MMX 状态** | MMX | `L3 = L1` | `TRANSIENT_OS_MANAGED` |
| **R4 — XMM 状态** | SSE、SSE2、SSE3、SSSE3、SSE4.1、SSE4.2、AES-NI | `L3 = L1` | `UNOBSERVABLE_PRIVILEGED` |
| **R2 — AVX 状态** | AVX、AVX2、FMA | `L3 = L1 ∧ OSXSAVE ∧ (XCR0 & 0x6) == 0x6` | `MEASURED` |

### 为什么 MMX 与 SSE 是不同规则

它们受不同条件门控：

* **MMX** 涉及 MM/x87 状态。受 `CR0.EM` 与 `CR0.TS` 门控，**不受** `CR4.OSFXSR` 门控。
* **SSE** 涉及 XMM 状态。受 `CR0.EM`、`CR4.OSFXSR` **以及** `CR0.TS` 门控。

`CR4.OSFXSR` 仅适用于 **XMM 寄存器操作**。把两者都归为"无 OS 门控" —— 某些工具正是这样做的 —— 对二者
而言都是错误的。

### 为什么 AES-NI 遵循 SSE 规则

AES-NI 操作 XMM 寄存器，因此其门控即为 SSE 门控，而非某种独特机制。

---

## 实例解析：一行代表什么

```text
MMX             SUPPORTED       NOT_AVAILABLE   SUPPORTED       TRANSIENT_OS_MANAGED
```

从左到右阅读：

1. **`SUPPORTED`** —— MMX 位（CPUID.1:EDX[23]）已置位。
2. **`NOT_AVAILABLE`** —— 本工具无法查询 MMX 的 OS 管理状态。这**不**意味着 MMX 不可用。
3. **`SUPPORTED`** —— 由 `L3 = L1` 推导，因此当前进程可以执行 MMX。
4. **`TRANSIENT_OS_MANAGED`** —— 原因：MMX 属于 `CR0.TS` 惰性保存类，由操作系统透明管理。

---

## 实例解析：AVX 且 OS 门控关闭

```text
AVX             SUPPORTED       NOT_AVAILABLE   NOT_SUPPORTED   MEASURED
```

1. **`SUPPORTED`** —— CPU 具备 AVX。
2. **`NOT_AVAILABLE`** —— `OSXSAVE` 未置位，无法读取 `XCR0`。操作系统尚未启用该状态。
3. **`NOT_SUPPORTED`** —— AVX 规则要求通过 XCR0 检查，而它未通过。
4. **`MEASURED`** —— XCR0 确实被查询过；该答案是测量结果，而非猜测。

**这正是你的 AVX 代码会因非法指令而崩溃的情形**，即使 CPU"支持 AVX"。

---

## 完整性检查

`--report` 包含：

```text
# RULE INTEGRITY
--------------------------------------------------------------------------
  Capabilities with unassigned L2_REASON : 0
  Unrecognised rule dispatch errors     : 0
  Integrity verdict                     : consistent
```

* 第一个数字统计从未获得规则的能力数量，必须为 **0**。
* 第二个统计规则 id 未被识别的能力数量，必须为 **0**。
* 若任一为非零，判定将显示 `INCONSISTENT`，此时不应信任矩阵。

它的存在是为了让"新增能力却缺少对应规则"无法悄悄表现为一个自信的答案。

---

## 实用建议

| 如果你看到 | 那么 |
|---|---|
| 所需能力 `L3 = SUPPORTED` | 可以安全使用 |
| `L3 = NOT_SUPPORTED` 而 `L1 = SUPPORTED` | CPU 具备但环境不允许 —— 应修复 OS/运行时那一侧 |
| `L3 = NOT_SUPPORTED` 且 `L1 = NOT_SUPPORTED` | CPU 确实不具备 —— 走降级代码路径 |
| `L2 = NOT_AVAILABLE` | 不存在适用的 OS 门控概念；应看 L3 而非 L2 |
| 任何位置出现 `NOT_CHECKED` | 重新执行检测（TUI 中按 `R`） |

---

## 下一步

* [教程 5 —— 深度报告与导出](05-deep-report-and-export.md)
* [教程 6 —— 平台说明与故障排查](06-platform-notes.md)

---

**作者：** Lei Meng · **邮箱：** evangel2022@163.com
