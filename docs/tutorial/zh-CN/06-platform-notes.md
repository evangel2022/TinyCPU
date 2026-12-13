# 教程 6 —— 平台说明与故障排查

**[English](../en/06-platform-notes.md)** · 中文

| | |
|---|---|
| **作者** | **Lei Meng（孟磊）** |
| **邮箱** | **evangel2022@163.com** |

---

## 已验证与未验证的范围

排查之前，请先了解边界。本项目的证据仅覆盖有限的环境，并如实说明这一点，而不会暗示广泛兼容性。

### 已验证

| 环境 | 详情 |
|---|---|
| Windows 11（build 26300），原生 | Intel Core i5-14600KF，单路，存在虚拟化 |
| Ubuntu 20.04.6 LTS，运行于 **WSL2** | 内核 `6.18.58.1-microsoft-standard-WSL2` |

在上述环境中，两个平台的二进制文件均能构建、运行，并通过全部 301 项回归检查。

### 未验证

| 环境 | 状态 |
|---|---|
| AMD 处理器 | 从未测试；AMD 专用缓存/拓扑叶子未实现 |
| 裸机 Linux | 从未测试 |
| 多路系统 | 从未测试 |
| 混合架构 P/E 核分类 | 未解码 CPUID 叶子 `0x1A` |
| 容器环境 | 未测试 |
| Windows 10 及更早版本 | 未测试 |
| hypervisor-present 位为 0 的客户机 | 仅由注入测试构建验证 |
| 非 WSL2 的 Linux 发行版 | 未测试 |

如果你在以上某一环境中运行 TinyCPU 并发现问题，那是有价值的信息 —— 请附上 `--report` 的输出进行报告。

---

## Windows 说明

### 运行

```bat
tinycpu.exe
```

无需安装、无 DLL、无运行时。该二进制仅导入 `KERNEL32.dll`（16 个函数）。

### SmartScreen

二进制文件**未做代码签名**。首次运行时 Windows 可能显示：

> *Windows 已保护你的电脑*

对未签名可执行文件而言这是正常现象。选择 **更多信息 → 仍要运行**；如果你是从网络下载的，请先校验
SHA-256：

```powershell
Get-FileHash .\tinycpu.exe -Algorithm SHA256
```

### 控制台要求

TUI 需要真实控制台窗口。若你从重定向输出的 shell 启动，TinyCPU 会检测到并输出纯文本而非启动 TUI。

部分第三方终端（尤其老旧或精简的终端）不实现 TUI 所使用的 Win32 控制台输入记录。若 TUI 不响应按键，
请在原生 Windows 控制台（`cmd.exe` 或 Windows Terminal）中运行 —— 或使用 `--cli`。

### 导出路径

TUI 导出页写入构建时配置的路径。命令开关可让你指定任意路径：

```bat
tinycpu.exe --export-txt C:\Users\you\Desktop\report.txt
```

### 退出码

`cmd.exe` 与 PowerShell 暴露的是进程退出码，而非消息。检查导出结果：

```powershell
.\tinycpu.exe --export-txt report.txt
$LASTEXITCODE     # 0 = 已写入，1 = 已存在，2 = 路径无效
```

---

## Linux 说明

### 运行

```bash
chmod +x tinycpu
./tinycpu
```

该二进制为**静态链接** —— 无 libc、无解释器、无共享库。它可在任意 x86-64 Linux 内核上运行，无需满足
依赖图。

### 自行验证静态链接保证

```bash
file tinycpu            # "statically linked"
readelf -l tinycpu | grep -c INTERP      # 0
nm -u tinycpu | wc -l                    # 0
```

### WSL2 特殊性

TinyCPU 仅在 WSL2 上测试过，而 WSL2 本身是一台虚拟机。有两点后果需要注意：

1. **拓扑与缓存数值描述的是客户机。**WSL2 屏蔽了 CPUID 叶子 `0x1F`，并呈现其自身的虚拟拓扑。在测试机
   上，原生 Windows 报告 20 个逻辑处理器，而 WSL2 报告 32 个 —— 来自同一颗物理 CPU。
2. **TinyCPU 会标注这一点。**每个受影响的页面都带有这一行：
   `NOTE: hypervisor present - figures describe the guest, not the silicon.`

请勿把 WSL2 的拓扑数值当作物理机的属性。

### 终端要求

TUI 需要能报告自身尺寸的终端。通过 SSH、在 `screen` 中，或在任何标准 `xterm` 兼容终端下均可正常工作。
若尺寸报告失败，请使用 `--cli`。

### 导出路径

Linux 默认使用相对名称 `tinycpu-report.txt`，相对于当前目录解析。命令开关可接受任意路径：

```bash
./tinycpu --export-txt /tmp/report.txt
```

---

## 有可复现原因说明的常见错误

以下问题均已复现并确认原因。

### 导出返回 1

**原因：**目标文件已存在。两个平台均使用独占创建。

```text
$ ./tinycpu --export-txt report.txt
$ echo $?
1
```

**解决：**删除/重命名该文件，或换一个路径。无论哪种方式，原有文件都不会被改动。

### 导出返回 2

**原因：**目录不存在、路径为空，或缺少路径参数。

```text
$ ./tinycpu --export-txt nodir/sub/x.txt
$ echo $?
2
$ ./tinycpu --export-txt
$ echo $?
2
```

**解决：**先创建目录，或提供有效路径。

### `--help` 输出的是 CPU 信息

**原因：**TinyCPU 没有 `--help` 开关。无法识别的参数会被忽略。

**解决：**这是预期行为。参见[教程 2](02-cli-usage.md) —— 开关表就是帮助文本。

### Linux：`Permission denied`

**原因：**文件不可执行。

**解决：**`chmod +x tinycpu`。

### Linux：`cannot execute binary file: Exec format error`

**原因：**架构不匹配 —— 该文件是 x86-64，而你的系统是其他架构；或下载已损坏。

**解决：**下载对应平台的 x86-64 构建，并校验其 SHA-256。

### TUI 显示纯文本而非界面

**原因：**未连接真实终端（输出被重定向或管道化）。这是有意设计 —— 它让 TinyCPU 在脚本中依然可用。

**解决：**在终端窗口中直接运行，或接受文本输出。

### TUI 不响应按键

**原因：**终端窗口未获得焦点，或终端不提供 TUI 所期望的输入记录。

**解决：**点击窗口使其获得焦点。若按键仍无效，请使用 `--cli`。

### 退出后终端乱码

**原因：**进程被强制终止而非正常退出（例如在异常状态下按 `Ctrl+C`，或被强制杀死）。控制台恢复发生在
正常退出路径上。

**解决：**在该终端执行 `reset`。若你在**正常**按 `Q` 退出时能复现此问题，那是真实缺陷 —— 请报告，
因为控制台恢复由测试套件覆盖。

### 数值与其他机器不同

**原因：**这不是错误。不同 CPU、不同操作系统、不同虚拟化状态都会产生不同输出 —— 报告会说明它观测到的
是哪种环境。

**解决：**无需处理。阅读 `Environment`、`Virtualisation` 与 `DATA PROVENANCE` 部分来理解差异。

---

## 报告问题

请附上以下命令的输出：

```bash
./tinycpu --report > tinycpu-report.txt
```

该文件包含 CPU 身份、操作系统、虚拟化状态、完整能力矩阵与原始 CPUID 证据 —— 理解工具所看到的一切所需
的全部信息。

同时请说明：

* 你运行的是哪个二进制（Windows 或 Linux）及其 SHA-256，
* 你的 CPU 型号，
* 你的操作系统版本，
* 你是裸机、虚拟机还是 WSL2。

请**不要**附带系统上的无关文件。

---

## 下一步

* [README](../../../README.zh-CN.md) —— 完整功能文档
* [教程 4 —— 能力解读](04-capability-interpretation.md) —— 理解你看到的结果

---

**作者：** Lei Meng · **邮箱：** evangel2022@163.com
