# TinyCPU P6-C — TXT / CSV Export

Markers: **FACT** · **INFERENCE** · **NOT_VERIFIED**.

---

## 1. Interface

**[FACT]**

```
tinycpu --export-txt <path>     write the deep report as text
tinycpu --export-csv <path>     write the structured tables
```

| Exit code | Meaning |
|---|---|
| **0** | file written |
| **1** | target already exists — **refused**, nothing overwritten |
| **2** | bad path, empty path, or missing argument |
| **3** | write failure (I/O error or a write that transferred zero bytes) |

**[FACT]** The TUI Export page keeps its historical default path (`tinycpu-report.txt`) and is
unchanged in behaviour. The CLI switches are additive; the classic 32-line CLI is byte-identical to
P5.2.

---

## 2. Exclusive create — the safety property that matters

**[FACT]** A silent overwrite of a user file is a FAIL condition in this phase, so creation is
exclusive by construction on both platforms:

| Platform | Primitive | Where |
|---|---|---|
| Windows | `CreateFileW(..., CREATE_NEW, ...)` | `src/win_term.asm`, `terr_export` |
| Linux | `open(path, O_WRONLY\|O_CREAT\|O_EXCL, 0644)` | `src/linux_term.asm`, `terr_export` |

**[FACT]** Tests E4/E5 and F7/F8 assert both the refusal code **and** that the existing file's
SHA-256 is unchanged afterwards. STATIC checks G5/G6 assert the primitives are present in source.

**[FACT] Partial writes are handled:** the Linux writer loops until the whole buffer is written,
retries on `EINTR`, and closes the descriptor on every path. The Windows writer checks the
`WriteFile` success flag **in a callee-saved register** and additionally rejects a "successful" write
that transferred zero bytes.

---

## 3. TXT format

**[FACT]** The TXT export is the `--report` output, exactly. It is produced by installing a capture
sink in `tc_out_puts` and running the same report code, so:

* every section, every padding decision and every NULL-terminator quirk is identical;
* there is no second formatter that could fall out of sync;
* any future report change automatically appears in the export.

**[FACT]** Verified content (test E3): `# IDENTITY`, `# RULE INTEGRITY`, `# CPU TOPOLOGY`,
`# CACHE HIERARCHY`, `# HYPERVISOR`, `# DETECTION LIMITS` all present. Size on this machine:
**6 752 bytes** (Windows), **6 763 bytes** (Linux — the platform and environment lines differ).

---

## 4. CSV format

### 4.1 Structure

**[FACT]** Seven sections, each introduced by a `# SECTION,<name>` line followed by a fixed column
header. Sections may be read independently; a consumer locates a table by its section marker rather
than by line number.

### 4.2 Schema and units

| Section | Columns | Units |
|---|---|---|
| environment | `key,os,kernel,virtualization` | text |
| capabilities | `capability,source,raw,L1_status,L2_status,L3_status,L2_reason,os_requirement` | `source` = `leaf:subleaf`, `raw` = decimal register word |
| topology | `status,level,type,logical_processors,shift,x2apic_id,scope` | counts; `scope` = `guest` \| `silicon` |
| cache | `status,level,type,size_bytes,ways,line_size,shared_by,size_status` | **bytes**, line size in **bytes** |
| hypervisor | `state,present_bit,max_leaf,vendor_4cc` | `max_leaf` decimal |
| integrity | `metric,cap_unset_count,cap_rule_errors` | counts |
| limitations | `limitation,explanation` | text |

### 4.3 Status is never a value

**[FACT] This is the core CSV requirement of C2, and it is enforced three ways:**

1. **Capabilities** carry three explicit status columns (`L1_status`, `L2_status`, `L3_status`) plus
   `L2_reason`. The status vocabulary is exactly the four permitted tokens
   (`SUPPORTED` / `NOT_SUPPORTED` / `NOT_AVAILABLE` / `NOT_CHECKED`) — never a number.
2. **Cache sizes** carry `size_status`. A size that could not be computed leaves the numeric cell
   **empty** and sets `size_status=undefined`; a computed size sets `size_status=MEASURED`. A blank
   cell is therefore unambiguous and is never zero.
3. **Topology** rows appear only when the state is `DETECTED`; otherwise the section emits a single
   row whose status column is `NOT_AVAILABLE` / `UNKNOWN` / `NOT_CHECKED`.

**[FACT] Quoting:** a field containing a comma, a double quote or a newline is quoted and its quotes
are doubled, per RFC 4180.

### 4.4 Example (verbatim, this machine)

```csv
# SECTION,environment
key,os,kernel,virtualization
os,Windows 11 (build 26300),NT 10.0.26300,Hypervisor present (CPUID.1:ECX[31]=1)

# SECTION,capabilities
capability,source,raw,L1_status,L2_status,L3_status,L2_reason,os_requirement
MMX,1:0,3217816575,SUPPORTED,NOT_AVAILABLE,SUPPORTED,TRANSIENT_OS_MANAGED,MMX_STATE
SSE,1:0,3217816575,SUPPORTED,NOT_AVAILABLE,SUPPORTED,UNOBSERVABLE_PRIVILEGED,XMM_STATE
AES-NI,1:0,4294636427,SUPPORTED,NOT_AVAILABLE,SUPPORTED,UNOBSERVABLE_PRIVILEGED,XMM_STATE
...
# SECTION,topology
status,level,type,logical_processors,shift,x2apic_id,scope
DETECTED,0,SMT,2,1,37,guest
DETECTED,1,CORE,20,7,37,guest

# SECTION,cache
status,level,type,size_bytes,ways,line_size,shared_by,size_status
DETECTED,1,DATA,49152,12,64,1,MEASURED
DETECTED,1,INSTRUCTION,32768,8,64,1,MEASURED
DETECTED,2,UNIFIED,2097152,16,64,7,MEASURED
DETECTED,3,UNIFIED,25165824,12,64,127,MEASURED

# SECTION,hypervisor
state,present_bit,max_leaf,vendor_4cc
DETECTED,1,1073741836,Microsoft Hv

# SECTION,integrity
metric,cap_unset_count,cap_rule_errors
rule_integrity,0,0

# SECTION,limitations
limitation,explanation
privileged_registers,"CR0/CR4 gate bits are not readable from user mode; L2 states the architectural gate, not a measurement"
guest_topology,"under a hypervisor the topology and cache figures describe the guest, not the physical package"
hypervisor_vendor,the vendor 4CC is raw evidence and is not interpreted as a VM product
```

**[INFERENCE]** The `raw` column lets a consumer re-derive any L1 verdict independently, and the
`size_bytes` + geometry columns let it re-derive every cache size — the CSV is auditable without the
tool.

---

## 5. Why no CRT was introduced

**[FACT]** Both writers use only the platform's own primitives: `CreateFileW` / `WriteFile` /
`CloseHandle` (already imported) on Windows, and raw `open` / `write` / `close` syscalls on Linux.
**No new dependency was added**; Windows still imports KERNEL32 only (16 functions), and Linux is
still a static ELF64 with zero dynamic objects.

---

## 6. NOT_VERIFIED

| # | Item |
|---|---|
| N1 | Writing to a filesystem that rejects `O_EXCL` (some network filesystems) — not available here |
| N2 | Behaviour when the target directory is read-only (only a non-existent directory was tested) |
| N3 | Concurrent export from two processes to the same path — the exclusive create should make exactly one succeed, but this race was not exercised |
| N4 | CSV consumption in a real spreadsheet application — the format was verified structurally and by quoting rules, not imported |
