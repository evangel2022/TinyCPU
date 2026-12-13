# Tutorial 5 — Deep Report and Export

**[English](05-deep-report-and-export.md)** · [中文](../zh-CN/05-deep-report-and-export.md)

| | |
|---|---|
| **Author** | **Lei Meng** |
| **Email** | **evangel2022@163.com** |

---

## The deep report

```bash
./tinycpu --report
```

This is the single most complete view TinyCPU produces — ten sections in about 125 lines. It is
designed to be self-contained: someone reading it should not need any other document to understand
what the CPU can do and what the tool could not determine.

### The ten sections

```text
# IDENTITY                       CPU, OS, kernel, virtualization
# THREE-LAYER CAPABILITY MATRIX  14 capabilities across L1/L2/L3 with reasons
# RAW EVIDENCE                   the CPUID source of every verdict
# XSAVE / AVX STATE EVIDENCE     XCR0 and the AVX layers
# RULE INTEGRITY                 proof that no capability went unclassified
# CPU TOPOLOGY                   levels, logical processors, x2APIC ids
# CACHE HIERARCHY                level, type, size, geometry, sharing
# HYPERVISOR                     state, present bit, max leaf, vendor 4CC
# DATA PROVENANCE                MEASURED / DERIVED / UNKNOWN / UNOBSERVABLE / NOT_VERIFIED
# DETECTION LIMITS               what the tool cannot tell you
```

### Why it is trustworthy

Three properties make this report different from a typical CPU spec dump:

1. **Every verdict carries its source.** The RAW EVIDENCE section shows the exact leaf, subleaf,
   register, bit and raw register value behind each row. You can re-derive any L1 verdict by hand.
2. **It states what it cannot know.** DETECTION LIMITS names the privileged registers, the
   guest-scoped figures and the uninterpreted vendor string.
3. **It proves its own completeness.** RULE INTEGRITY reports whether every capability was actually
   classified.

---

## Export to a text file

```bash
./tinycpu --export-txt report.txt
```

**Expected result:** the file is created, exit code `0`, no output on the console.

```text
$ ./tinycpu --export-txt report.txt
$ echo $?
0
$ wc -l report.txt
6763 report.txt
```

The text export contains **exactly** what `--report` prints — same sections, same evidence, same
wording. It is produced by running the same report code with its output redirected to a file, so the
two can never drift apart.

---

## Export to CSV

```bash
./tinycpu --export-csv report.csv
```

**Expected result:** the file is created, exit code `0`.

### Structure

Seven sections, each starting with a `# SECTION,<name>` marker followed by a fixed column header:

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

A full real sample: [`docs/assets/tutorial/export-sample.csv`](../../assets/tutorial/export-sample.csv).

> **`x2apic_id` changes between runs.** It is the identifier of the logical processor your process
> happened to be scheduled on, so it is different every time you export. It is not a property of the
> machine. The row *count* and the `logical_processors` values are stable.

### Status is never mixed with value

This is the most important property of the CSV for anyone scripting against it:

* Capability rows have **three status columns** plus `L2_reason`. Status is a word, never a number.
* Cache rows have a `size_status` column. A size that could not be computed leaves the numeric cell
  **blank** and sets `size_status=undefined`. A computed size sets `size_status=MEASURED`.
* Topology rows appear only when detection succeeded; otherwise a single row carries the failure
  status.

**A blank cell therefore means "not computed", never "zero".**

---

## Overwrite protection — verified

Both export switches refuse to overwrite an existing file. This is enforced by the operating system,
not by a check that could race:

* Windows uses `CreateFileW(..., CREATE_NEW, ...)`
* Linux uses `open(path, O_WRONLY|O_CREAT|O_EXCL, 0644)`

### Demonstrated

```text
$ ./tinycpu --export-txt report.txt     # first write
$ echo $?
0

$ ./tinycpu --export-txt report.txt     # second write
$ echo $?
1
```

The file from the first write is left **byte-for-byte unchanged**. You can verify this yourself:

```bash
sha256sum report.txt
./tinycpu --export-txt report.txt
sha256sum report.txt     # identical to before
```

### To export again

Delete or rename the existing file, or choose a different path:

```bash
rm report.txt
./tinycpu --export-txt report.txt
```

---

## Error handling — verified exit codes

| Situation | Exit code | Message |
|---|---|---|
| file written | `0` | — |
| file already exists | `1` | refused, existing file untouched |
| directory does not exist | `2` | bad path |
| path argument missing | `2` | bad path |

Verified:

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

A **successful call that writes zero bytes is also treated as a failure** (`3` internally, surfaced
through the write path), so a silent partial write cannot be mistaken for success.

---

## Exporting from the TUI

Press `6` to open the Export page.

```text
Export Diagnostic Report--------------------------------------------------
> Action: Write plain-text diagnostic report
  Target Path:   tinycpu-report.txt
Writes a plain-text report. Existing files are never overwritten.
Select 'Action' and press Enter to write it.
```

Select `Action` and press `Enter`. The status line reports the result — success, or a refusal if the
file already exists.

The TUI writes to a configured path shown on the page; the CLI switches write wherever you tell them
to.

---

## Practical recipes

### Capture a report into a ticket or email

```bash
./tinycpu --report > machine-report.txt
```

### Load the capability table into a spreadsheet

```bash
./tinycpu --export-csv caps.csv
```

Then open `caps.csv` in Excel, LibreOffice or any CSV reader. The `# SECTION,` lines mark table
boundaries.

### Check whether a machine can run AVX2, from a script

```bash
./tinycpu --export-csv /tmp/c.csv && \
  awk -F, '$1=="AVX2" && $2~/:0$/ { print $5 }' <(sed -n '/# SECTION,capabilities/,/# SECTION,topology/p' /tmp/c.csv)
```

The fifth field is `L3_status`. Only `SUPPORTED` means the process can execute AVX2.

### Collect evidence from a machine you cannot access directly

```bash
./tinycpu --report > evidence.txt
```

Everything needed to audit the machine's capabilities is in that one file.

---

## Troubleshooting

| Symptom | Cause and fix |
|---|---|
| Export returns `1` | The target file already exists. Delete/rename it or pick another path. |
| Export returns `2` | The directory does not exist, or you omitted the path. |
| CSV looks empty in some columns | That is intentional: blank means "not computed". Check the adjacent `size_status`. |
| Report differs from a colleague's | Different CPU, different OS, or different virtualization state — all of which the report itself states. |

---

## Next

* [Tutorial 6 — Platform notes and troubleshooting](06-platform-notes.md)

---

**Author:** Lei Meng · **Email:** evangel2022@163.com
