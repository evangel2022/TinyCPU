# 教程 5 —— 深度报告与导出

**[English](../en/05-deep-report-and-export.md)** · 中文

| | |
|---|---|
| **作者** | **Lei Meng（孟磊）** |
| **邮箱** | **evangel2022@163.com** |

---

## 深度报告

```bash
./tinycpu --report
```

这是 TinyCPU 生成的最完整视图 —— 十个部分，约 125 行。它被设计为自包含的：读者无需任何其他文档，即可
理解这颗 CPU 能做什么，以及工具无法确定什么。

### 十个部分

```text
# IDENTITY                       CPU、操作系统、内核、虚拟化
# THREE-LAYER CAPABILITY MATRIX  14 项能力在 L1/L2/L3 上的表现及原因
# RAW EVIDENCE                   每个判定的 CPUID 来源
# XSAVE / AVX STATE EVIDENCE     XCR0 与 AVX 各层
# RULE INTEGRITY                 证明没有能力被遗漏分类
# CPU TOPOLOGY                   层级、逻辑处理器、x2APIC id
# CACHE HIERARCHY                层级、类型、容量、几何、共享
# HYPERVISOR                     状态、present 位、最大叶子、厂商 4CC
# DATA PROVENANCE                MEASURED / DERIVED / UNKNOWN / UNOBSERVABLE / NOT_VERIFIED
# DETECTION LIMITS               工具无法告知你的内容
```

### 为什么它值得信任

三个特性使这份报告区别于典型的 CPU 规格转储：

1. **每个判定都附带来源。**RAW EVIDENCE 部分显示每一行背后的确切叶子、subleaf、寄存器、位号与原始
   寄存器值。你可以手工重新推导任何 L1 判定。
2. **它声明自己无法知道什么。**DETECTION LIMITS 列出了特权寄存器、客户机范围内的数值以及未被解释的
   厂商字符串。
3. **它证明自身的完整性。**RULE INTEGRITY 报告每一项能力是否都被实际分类。

---

## 导出为文本文件

```bash
./tinycpu --export-txt report.txt
```

**预期结果：**文件被创建，退出码 `0`，控制台无输出。

```text
$ ./tinycpu --export-txt report.txt
$ echo $?
0
$ wc -l report.txt
6763 report.txt
```

文本导出内容与 `--report` 打印的内容**完全一致** —— 相同的部分、相同的证据、相同的措辞。它是通过将同一
报告代码的输出重定向到文件产生的，因此二者绝不会出现偏差。

---

## 导出为 CSV

```bash
./tinycpu --export-csv report.csv
```

**预期结果：**文件被创建，退出码 `0`。

### 结构

七个部分，每部分以 `# SECTION,<名称>` 标记开头，随后是固定列名表头：

```csv
# SECTION,environment
key,os,kernel,virtualization
os,Ubuntu 20.04.6 LTS,6.18.58.1-microsoft-standard-WSL2,Hypervisor present (CPUID.1:ECX[31]=1)

# SECTION,capabilities
capability,source,raw,L1_status,L2_status,L3_status,L2_reason,os_requirement
MMX,1:0,529267711,SUPPORTED,NOT_AVAILABLE,SUPPORTED,TRANSIENT_OS_MANAGED,MMX_STATE
SSE,1:0,529267711,SUPPORTED,NOT_AVAILABLE,SUPPORTED,UNOBSERVABLE_PRIVILEGED,XMM_STATE
...

# SECTION,topology
status,level,type,logical_processors,shift,x2apic_id,scope
DETECTED,0,SMT,2,1,5,guest
DETECTED,1,CORE,32,5,5,guest

# SECTION,cache
status,level,type,size_bytes,ways,line_size,shared_by,size_status
DETECTED,1,DATA,49152,12,64,1,MEASURED
DETECTED,1,INSTRUCTION,32768,8,64,1,MEASURED
DETECTED,2,UNIFIED,2097152,16,64,1,MEASURED
DETECTED,3,UNIFIED,25165824,12,64,31,MEASURED

# SECTION,hypervisor
state,present_bit,max_leaf,vendor_4cc
DETECTED,1,1073741835,Microsoft Hv

# SECTION,integrity
metric,cap_unset_count,cap_rule_errors
rule_integrity,0,0

# SECTION,limitations
limitation,explanation
privileged_registers,"CR0/CR4 gate bits are not readable from user mode; ..."
guest_topology,"under a hypervisor the topology and cache figures describe the guest, ..."
hypervisor_vendor,the vendor 4CC is raw evidence and is not interpreted as a VM product
```

完整真实样例：[`docs/assets/tutorial/export-sample.csv`](../../assets/tutorial/export-sample.csv)。

> **`x2apic_id` 每次运行都会变化。**它是你的进程恰好被调度到的那个逻辑处理器的标识符，因此每次导出都
> 不同。它不是机器的属性。行**数量**与 `logical_processors` 数值是稳定的。

### 状态绝不与数值混用

对任何要基于 CSV 编写脚本的人而言，这是最重要的一点：

* 能力行包含**三个状态列**外加 `L2_reason`。状态始终是词，绝不是数字。
* 缓存行包含 `size_status` 列。无法计算的容量会让数值单元格**留空**，并置 `size_status=undefined`；
  计算出的容量则置 `size_status=MEASURED`。
* 拓扑行仅在检测成功时出现；否则仅有一行承载失败状态。

**因此，空白单元格表示"未计算"，绝不是"零"。**

---

## 覆盖保护 —— 已验证

两个导出开关都拒绝覆盖已存在的文件。这由操作系统强制执行，而非可能产生竞态的应用层检查：

* Windows 使用 `CreateFileW(..., CREATE_NEW, ...)`
* Linux 使用 `open(path, O_WRONLY|O_CREAT|O_EXCL, 0644)`

### 演示

```text
$ ./tinycpu --export-txt report.txt     # 第一次写入
$ echo $?
0

$ ./tinycpu --export-txt report.txt     # 第二次写入
$ echo $?
1
```

第一次写入的文件保持**逐字节不变**。你可以自行验证：

```bash
sha256sum report.txt
./tinycpu --export-txt report.txt
sha256sum report.txt     # 与之前完全相同
```

### 再次导出

删除或重命名已存在的文件，或选择其他路径：

```bash
rm report.txt
./tinycpu --export-txt report.txt
```

---

## 错误处理 —— 已验证的退出码

| 情况 | 退出码 | 说明 |
|---|---|---|
| 文件已写入 | `0` | — |
| 文件已存在 | `1` | 被拒绝，原有文件未被改动 |
| 目录不存在 | `2` | 路径无效 |
| 缺少路径参数 | `2` | 路径无效 |

已验证：

```text
$ ./tinycpu --export-txt nodir/sub/x.txt
$ echo $?
2

$ ./tinycpu --export-txt
$ echo $?
2

$ ./tinycpu --export-txt ""
$ echo $?
2
```

**成功调用但写入零字节同样被视为失败**（内部为 `3`，经由写入路径暴露），因此静默的部分写入不会被误认为
成功。

---

## 从 TUI 导出

按 `6` 打开导出页面。

```text
Export Diagnostic Report--------------------------------------------------
> Action: Write plain-text diagnostic report
  Target Path:   tinycpu-report.txt
Writes a plain-text report. Existing files are never overwritten.
Select 'Action' and press Enter to write it.
```

选中 `Action` 并按 `Enter`。状态行会报告结果 —— 成功，或文件已存在时的拒绝。

TUI 写入页面显示的配置路径；命令开关则写入你指定的任意位置。

---

## 实用配方

### 把报告附到工单或邮件中

```bash
./tinycpu --report > machine-report.txt
```

### 将能力表导入电子表格

```bash
./tinycpu --export-csv caps.csv
```

然后在 Excel、LibreOffice 或任意 CSV 读取器中打开 `caps.csv`。`# SECTION,` 行标记表格边界。

### 在脚本中检查机器能否运行 AVX2

```bash
./tinycpu --export-csv /tmp/c.csv && \
  awk -F, '$1=="AVX2" && $2~/:0$/ { print $5 }' <(sed -n '/# SECTION,capabilities/,/# SECTION,topology/p' /tmp/c.csv)
```

第五个字段是 `L3_status`。只有 `SUPPORTED` 表示当前进程可以执行 AVX2。

### 从无法直接访问的机器收集证据

```bash
./tinycpu --report > evidence.txt
```

审计该机器能力所需的一切都在这一个文件中。

---

## 故障排查

| 现象 | 原因与解决 |
|---|---|
| 导出返回 `1` | 目标文件已存在。删除/重命名它，或另选路径。 |
| 导出返回 `2` | 目录不存在，或漏写了路径。 |
| CSV 中某些列为空 | 这是有意设计：空白表示"未计算"。请查看相邻的 `size_status`。 |
| 报告与同事的不一致 | CPU、操作系统或虚拟化状态不同 —— 报告本身会说明是哪一种。 |

---

## 下一步

* [教程 6 —— 平台说明与故障排查](06-platform-notes.md)

---

**作者：** Lei Meng · **邮箱：** evangel2022@163.com
