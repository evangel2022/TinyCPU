; =============================================================================
; TinyCPU - topo.inc
; -----------------------------------------------------------------------------
; Shared CPU topology / cache / hypervisor data model (P6-B).
;
; DESIGN RULE THAT DRIVES EVERYTHING HERE
;   A status is NEVER encoded as a value. A missing cache level, a real zero
;   (0 ways), and "detection failed" must be three different states, so every
;   record carries an explicit status dword alongside its numbers, and the
;   numbers are only meaningful when the status says they were observed.
;
;   Concretely: TCP_ST_DETECTED means "these fields came from CPUID"; the value
;   0 in a field is then a real measured zero. Any other status means the value
;   fields are undefined and MUST NOT be displayed as numbers.
;
; LAYERING
;   cpuid_provider  -> raw EAX/EBX/ECX/EDX for (leaf, subleaf)   [SEAM]
;   topo_collect.c  -> walks subleaves, applies bounds, fills records
;   report/tui      -> presentation only, no CPUID access
;
;   The provider seam is what makes the whole thing injectable: the test suite
;   links a table-driven double in place of the real provider and drives every
;   error branch without touching hardware. The real provider is the ONLY one
;   that ever reads the CPU, and the test double is compiled out of release
;   builds (see TCP_USE_TEST_DOUBLE below).
; =============================================================================

; -----------------------------------------------------------------------------
; Status vocabulary (shared by topology, cache and hypervisor)
; -----------------------------------------------------------------------------
%define TCP_ST_NOT_CHECKED   0   ; never probed
%define TCP_ST_DETECTED      1   ; observed; value fields valid
%define TCP_ST_NOT_AVAILABLE 2   ; probed correctly; the CPU exposes no such info
%define TCP_ST_UNKNOWN       3   ; probe could not conclude (bounds, garbage)

; -----------------------------------------------------------------------------
; Topology level types (CPUID leaf 0x1F/0x0B, ECX[15:8])
; -----------------------------------------------------------------------------
%define TCL_INVALID   0
%define TCL_SMT       1          ; logical processors sharing a core
%define TCL_CORE      2          ; cores sharing a package (die)
%define TCL_MODULE    3          ; reserved/rare
%define TCL_TILE      4
%define TCL_DIE       5
%define TCL_UNKNOWN   6          ; a type value we do not recognise

; Which CPUID leaf produced the topology.
%define TCS_LEAF_1F   1
%define TCS_LEAF_0B   2
%define TCS_NONE      0

; -----------------------------------------------------------------------------
; Cache types (CPUID leaf 0x04, EAX[4:0]). 0 terminates the enumeration.
; -----------------------------------------------------------------------------
%define TCC_NONE        0
%define TCC_DATA        1
%define TCC_INSTRUCTION 2
%define TCC_UNIFIED     3
%define TCC_UNKNOWN     4        ; a non-zero type we do not recognise

; -----------------------------------------------------------------------------
; Hypervisor info status (extends the P6-A ENVV_* classes; P6-A types reused)
; -----------------------------------------------------------------------------
%define TCH_NOT_CHECKED   0
%define TCH_DETECTED      1      ; namespace readable, vendor identified
%define TCH_NOT_DETECTED  2      ; hypervisor-present bit clear (NOT "bare metal")
%define TCH_HV_UNIDENT    3      ; bit set, vendor signature unusable
%define TCH_UNKNOWN       4      ; could not probe within safe bounds

; -----------------------------------------------------------------------------
; Limits. Every array write is bounded by these; the collectors never index
; past them regardless of what CPUID returns.
; -----------------------------------------------------------------------------
%define TCP_MAX_TOPO_LEVELS 16   ; subleafs walked for one topology leaf
%define TCP_MAX_TOPO_ROWS   16   ; recorded level entries (spec: 5 meaningful)
%define TCP_MAX_CACHE_ROWS  16   ; spec allows 0x04 subleafs up to ~10
%define TCP_MAX_HV_LEAVES   8    ; whitelisted hypervisor leaves

; -----------------------------------------------------------------------------
; struct tc_topo_row  -- one topology level from 0x1F or 0x0B
; -----------------------------------------------------------------------------
%define TT_LEVEL       0    ; dword  subleaf index this level was read from
%define TT_TYPE_RAW    4    ; dword  ECX[15:8] exactly as returned
%define TT_TYPE        8    ; dword  TCL_* normalised (TCL_UNKNOWN if not recognised)
%define TT_LP_COUNT    12   ; dword  ECX[7:0]  logical processors at this level
%define TT_SHIFT       16   ; dword  EAX[4:0]  shift for the "previous level" field
%define TT_APIC_ID     20   ; dword  EDX        x2APIC id of THIS logical processor
%define TT_RAW_EAX     24   ; dword  raw evidence, always kept
%define TT_RAW_EBX     28
%define TT_RAW_ECX     32
%define TT_RAW_EDX     36
%define TT_FLAGS       40   ; dword  TTF_*
%define TT_SIZE        44

%define TTF_TERMINATOR 0x01 ; this row is the terminating all-zero subleaf
%define TTF_REPEAT   0x02   ; identical to the previous level (loop guard fired)
%define TTF_CLAMPED  0x04   ; walk stopped because TCP_MAX_TOPO_LEVELS was hit
%define TTF_BADTYPE  0x08   ; unrecognised level type

; -----------------------------------------------------------------------------
; struct tc_topo  -- whole topology picture
; -----------------------------------------------------------------------------
%define TP_STATE       0    ; dword TCP_ST_*
%define TP_SOURCE      4    ; dword TCS_LEAF_1F / TCS_LEAF_0B / TCS_NONE
%define TP_ROWS        8    ; dword number of valid rows
%define TP_SMT_LP      12   ; dword logical processors per core   (0 = not known)
%define TP_CORE_LP     16   ; dword logical processors per package
%define TP_SOCKET_LP   20   ; dword logical processors per socket
%define TP_APIC_ID     24   ; dword this logical processor's x2APIC id
%define TP_FLAGS       28   ; dword TPF_*
%define TP_FIRST_ROW   32   ; rows begin here
%define TP_ROW_BYTES   (TCP_MAX_TOPO_ROWS * TT_SIZE)
%define TP_SIZE        (TP_FIRST_ROW + TP_ROW_BYTES)

%define TPF_SMT      0x01   ; an SMT level was found
%define TPF_CORE     0x02   ; a CORE level was found
%define TPF_DIE      0x04
%define TPF_TERMINATED 0x08 ; walk ended on the all-zero terminator
%define TPF_CLAMPED  0x10   ; walk hit the hard subleaf cap
%define TPF_VIRTUAL  0x20   ; running under a hypervisor: numbers are the GUEST's
%define TPF_FALLBACK 0x40   ; 0x1F unavailable, used 0x0B

; -----------------------------------------------------------------------------
; struct tc_cache_row -- one cache instance from leaf 0x04
; -----------------------------------------------------------------------------
%define TC_SUBLEAF     0    ; dword  which 0x04 subleaf
%define TC_TYPE_RAW    4    ; dword  EAX[4:0] as returned
%define TC_TYPE        8    ; dword  TCC_* normalised
%define TC_LEVEL       12   ; dword  EAX[7:5]
%define TC_SELF_INIT   16   ; dword  EAX[8]   self initializing
%define TC_FULLY_ASSOC 20   ; dword  EAX[9]   fully associative
%define TC_MAX_LP      24   ; dword  EAX[25:14] max logical processors sharing
%define TC_LINE_SIZE   28   ; dword  EBX[11:0] + 1 -> bytes
%define TC_PARTITIONS  32   ; dword  EBX[21:12] + 1
%define TC_WAYS        36   ; dword  EBX[31:22] + 1
%define TC_SETS        40   ; dword  ECX + 1
%define TC_SIZE_BYTES  48   ; qword  computed total, 0 if not computable
%define TC_RAW_EAX     56   ; dword  raw evidence
%define TC_RAW_EBX     60
%define TC_RAW_ECX     64
%define TC_RAW_EDX     68
%define TC_FLAGS       72   ; dword  TCF_*
%define TC_SIZE        80

%define TCF_TERMINATOR  0x01  ; the all-zero terminator row (no cache)
%define TCF_CLAMPED     0x02  ; stopped at TCP_MAX_CACHE_ROWS
%define TCF_OVERFLOW    0x04  ; size computation would overflow 64 bits
%define TCF_BADTYPE     0x08  ; unrecognised cache type
%define TCF_INVALID_LN  0x10  ; line size / partitions / ways / sets are 0 (CPU reports 0 = 1)
%define TCF_IMPLAUSIBLE 0x20  ; size exceeds any real cache; not printed as a measurement

; A real CPU cache never approaches 1 GiB. Values above this are recorded but
; flagged IMPLAUSIBLE and rendered as "undefined" rather than as a measurement,
; so a broken or hostile CPUID cannot produce a confident, wrong number.
%define TCP_CACHE_MAX_PLAUSIBLE  0x40000000   ; 1 GiB

; -----------------------------------------------------------------------------
; struct tc_cache
; -----------------------------------------------------------------------------
%define CH_STATE     0     ; dword TCP_ST_*
%define CH_ROWS      4     ; dword valid rows
%define CH_FLAGS     8     ; dword
%define CH_FIRST_ROW 16
%define CH_ROW_BYTES (TCP_MAX_CACHE_ROWS * TC_SIZE)
%define CH_SIZE      (CH_FIRST_ROW + CH_ROW_BYTES)

%define CHF_TERMINATED 0x01
%define CHF_CLAMPED    0x02
%define CHF_VIRTUAL    0x04

; -----------------------------------------------------------------------------
; struct tc_hv -- hypervisor identification (extends P6-A's gate)
; -----------------------------------------------------------------------------
%define TV_STATE       0    ; dword TCH_*
%define TV_PRESENT_BIT 4    ; dword CPUID.1:ECX[31] exactly as observed
%define TV_MAX_LEAF    8    ; dword 0x40000000:EAX as reported
%define TV_VENDOR_B    12   ; dword 0x40000000:EBX (4CC, primary identifier)
%define TV_VENDOR_C    16   ; dword :ECX
%define TV_VENDOR_D    20   ; dword :EDX
%define TV_LEAVES      24   ; dword number of whitelisted leaves recorded
%define TV_FLAGS       28   ; dword TVF_*
%define TV_FIRST_LEAF  32
%define TV_LEAF_BYTES  (TCP_MAX_HV_LEAVES * 24)
%define TV_SIZE        (TV_FIRST_LEAF + TV_LEAF_BYTES)

%define TL_LEAF     0     ; dword leaf number actually queried
%define TL_RAW_EAX  8
%define TL_RAW_EBX 12
%define TL_RAW_ECX 16
%define TL_RAW_EDX 20
%define TL_SIZE    24

%define TVF_LEAF_WHITELISTED 0x01
%define TVF_MAXLEAF_SANE     0x02
%define TVF_TRUNCATED        0x04  ; more leaves available than TCP_MAX_HV_LEAVES

; -----------------------------------------------------------------------------
; One block for everything, so callers pass a single pointer.
; -----------------------------------------------------------------------------
; Layout of the single g_topology block. Each block must be placed AFTER the
; previous one ends; an earlier revision computed TG_HV from TG_TOPO (so the
; hypervisor block overlapped the cache block) and sized TG_SIZE from
; TG_CACHE + TV_SIZE (so the cache block ran off the end of the allocation).
; That corrupted adjacent globals and was caught by an exit-status mismatch.
%define TG_TOPO      0
%define TG_CACHE     (TG_TOPO + TP_SIZE)
%define TG_HV        (TG_CACHE + CH_SIZE)
%define TG_SIZE      (TG_HV + TV_SIZE)

; -----------------------------------------------------------------------------
; Provider seam
;
; The collectors call ONLY this. A release build links topo_cpuid.asm (real
; CPUID); a test build links topo_inject.asm (table-driven double). The symbol
; name is identical so the collectors are byte-for-byte the same in both.
; -----------------------------------------------------------------------------
%ifndef TC_OWNS_TOPOBUF
extern g_topology
%endif

%ifndef TCP_OWNS_PROVIDER
extern tc_prov_cpuid
%endif
