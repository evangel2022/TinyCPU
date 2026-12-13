; =============================================================================
; TinyCPU - capability.inc
; -----------------------------------------------------------------------------
; P5 three-layer capability model, instruction-set dependency rules, and the
; CPUID leaf metadata tables.
;
; This header is pure definitions: no code, no platform dependency. It is
; included by the shared detection core and by every presentation layer, so
; Windows and Linux consume exactly the same model.
;
; -----------------------------------------------------------------------------
; THREE-LAYER MODEL
; -----------------------------------------------------------------------------
; Every capability is reported at three distinct layers. The layers answer
; different questions and MUST NOT be collapsed into one boolean:
;
;   L1 HARDWARE SUPPORT   "Does the silicon implement this instruction set?"
;                         Source: a CPUID feature bit only. No OS involvement.
;                         A capability whose source leaf is not reachable is
;                         NOT_AVAILABLE (the CPU declares no such leaf).
;
;   L2 OS ENABLEMENT      "Has the running OS enabled the architectural state
;                         this instruction set requires?"
;                         Source: the CPUID OS-visible state bit (OSXSAVE) plus
;                         XCR0 where applicable. For GPR-only instruction sets
;                         that need no extra state, this layer is NOT_AVAILABLE
;                         because no OS arbitration exists - not "supported".
;
;   L3 APP USABILITY      "May THIS application legally execute these
;                         instructions right now?"
;                         Derived from L1 AND L2 by the rule table below.
;
; -----------------------------------------------------------------------------
; TRACEABILITY CONTRACT
; -----------------------------------------------------------------------------
; Each capability stores its raw evidence, not just the final verdict:
;   * the source leaf and subleaf that were actually queried
;   * the bit index and the raw register word read from CPUID
;   * the XCR0 value actually observed (for the AVX family)
;   * the gate flags that were applied
; so any reported status can be re-derived from recorded inputs. See CAP_*
; offsets and tc_cap_check (capability.asm) for the derivation.
; =============================================================================

; -----------------------------------------------------------------------------
; Capability identifiers. Order is stable and is used for table indexing.
; -----------------------------------------------------------------------------
%define CAP_MMX         0
%define CAP_SSE         1
%define CAP_SSE2        2
%define CAP_SSE3        3
%define CAP_SSSE3       4
%define CAP_SSE41       5
%define CAP_SSE42       6
%define CAP_AESNI       7
%define CAP_POPCNT      8
%define CAP_AVX         9
%define CAP_AVX2        10
%define CAP_FMA         11
%define CAP_BMI1        12
%define CAP_BMI2        13
%define CAP_COUNT       TC_CAP_COUNT   ; authoritative value lives in shared.inc

; -----------------------------------------------------------------------------
; struct tc_cap  -- 56 bytes per capability
;
; Every field is deliberately explicit so a report can print the reasoning and
; an auditor can re-derive the status by hand.
;
; P5.2: CAP_L2_REASON added at offset 48. It exists because the four status
; tokens cannot distinguish THREE structurally different facts that all map to
; L2 = NOT_AVAILABLE:
;
;   (a) no OS arbitration exists at all            -> L2R_NO_OS_GATE
;   (b) an OS gate exists but ring 3 cannot read
;       the control registers that carry it        -> L2R_UNOBSERVABLE_PRIV
;   (c) the OS gate is normal, transient, and
;       managed by the OS through #NM/lazy save    -> L2R_TRANSIENT_OS_MANAGED
;
; Collapsing (a) and (b) into one token was the P5 defect: it asserted "there is
; no OS gate" for SSE/MMX/AES-NI, which the Intel SDM and AMD APM both refute.
; The status token is unchanged; only the recorded reason is now correct.
;
; Size grew 48 -> 56 (52 rounded up to 8-byte alignment). Every consumer uses
; the CAP_SIZE symbol, and shared.inc's TC_CAPS_BYTES is updated in lockstep.
; -----------------------------------------------------------------------------
%define CAP_ID          0   ; dword  CAP_* identifier
%define CAP_L1          4   ; dword  hardware-support status (ST_*)
%define CAP_L2          8   ; dword  os-enablement status   (ST_*)
%define CAP_L3          12  ; dword  app-usability status   (ST_*)
%define CAP_LEAF        16  ; dword  source CPUID leaf actually queried
%define CAP_SUBLEAF     20  ; dword  source CPUID subleaf actually queried
%define CAP_REG         24  ; dword  CAPREG_* register holding the bit
%define CAP_BIT         28  ; dword  bit index inside that register
%define CAP_RAW         32  ; dword  raw register value read (0 if not read)
%define CAP_FLAGS       36  ; dword  CAPF_* gate flags that were applied
%define CAP_XCR0        40  ; dword  low 32 bits of XCR0 actually observed
%define CAP_OS_REQ      44  ; dword  OSREQ_* what the SPEC says is gated
%define CAP_L2_REASON   48  ; dword  L2R_* why L2 has the value it has
%define CAP_SIZE        TC_CAP_SIZE    ; 56 (authoritative value in shared.inc)

; CAP_REG values: which CPUID output register the feature bit lives in.
%define CAPREG_EAX      0
%define CAPREG_EBX      1
%define CAPREG_ECX      2
%define CAPREG_EDX      3
%define CAPREG_NONE     4   ; no register: capability has no CPUID bit

; CAP_FLAGS bits: which gates participated in the verdict. Recording these is
; what makes the dependency rules auditable rather than implied.
%define CAPF_LEAF_PRESENT   0x0001  ; source leaf was within the declared max
%define CAPF_BIT_TESTED     0x0002  ; the feature bit was actually read
%define CAPF_OSXSAVE_GATE   0x0004  ; verdict depends on CPUID.1:ECX[27]
%define CAPF_XCR0_GATE      0x0008  ; verdict depends on XCR0 (XGETBV executed)
%define CAPF_XGETBV_RUN     0x0010  ; XGETBV(0) was executed for this run
%define CAPF_AVX_STATE_GATE 0x0020  ; verdict depends on AVX usability
%define CAPF_NO_OS_GATE     0x0040  ; GPR-only: no OS state arbitration exists
%define CAPF_LEAF7_SUBLEAF  0x0080  ; leaf 7 was queried at subleaf 0

; -----------------------------------------------------------------------------
; struct tc_xstate -- raw AVX/XSAVE evidence, one block
; -----------------------------------------------------------------------------
%define XS_OSXSAVE      0   ; dword  1 if CPUID.1:ECX[27] was set (raw bit)
%define XS_XCR0_LO      4   ; dword  low 32 bits of XCR0
%define XS_XCR0_EXEC    8   ; dword  1 = XGETBV was executed
%define XS_SSE_STATE    12  ; dword  XCR0[1] : SSE state enabled by OS
%define XS_YMM_STATE    16  ; dword  XCR0[2] : AVX (YMM) state enabled by OS
%define XS_AVX_OS_EN    20  ; dword  (XCR0 & 0x6) == 0x6
%define XS_AVX_USABLE   24  ; dword  HW && OSXSAVE && OS_EN
%define XS_SIZE         32

; -----------------------------------------------------------------------------
; XCR0 bit definitions (Intel SDM Vol.1, 13.3 "XSAVE Feature Enumeration";
; XCR0 bit positions are architectural XSAVE feature bits).
; -----------------------------------------------------------------------------
%define XCR0_SSE        0x2     ; bit 1 - SSE/XMM state
%define XCR0_YMM        0x4     ; bit 2 - AVX/YMM (and upper XMM halves)
%define XCR0_AVX_MASK   0x6     ; bits 1+2 must BOTH be set for AVX to work

; -----------------------------------------------------------------------------
; CPUID leaf identifiers used by the metadata tables.
; -----------------------------------------------------------------------------
%define LEAF_1          0x00000001
%define LEAF_7          0x00000007
%define LEAF_EXT_MAX    0x80000000
%define LEAF_EXT_1      0x80000001

; -----------------------------------------------------------------------------
; Rule identifiers for the dependency table (capability.asm / dep_rules).
; Each rule is a named derivation that the test suite can check independently.
;
; P5.2 FOUR-RULE MODEL. The boundary between RULE_MMX_OSSTATE and
; RULE_XMM_OSSTATE is NOT the instruction-set name and NOT the register width.
; It is WHICH ARCHITECTURAL STATE THE INSTRUCTION TOUCHES, because that is what
; the vendor manuals actually gate on:
;
;   MM registers / x87 state only  -> CR0.EM (#UD), CR0.TS (#NM). CR4.OSFXSR
;                                     is NOT consulted.
;   XMM registers                  -> CR0.EM (#UD), CR4.OSFXSR=0 (#UD),
;                                     CR0.TS (#NM).
;   YMM registers                  -> additionally CR4.OSXSAVE + XCR0[1:2].
;   General-purpose registers only -> no OS state at all.
;
; INTEL EVIDENCE (SDM Vol.2A/2B per-instruction Protected-Mode exception
; entries): the OSFXSR clause is qualified "(XMM register operations only)", so
; a pure-MMX form such as MOVQ mm, m64 is not OSFXSR-gated while MOVQ xmm, m64
; is. SDM Vol.3A 12.5 lists MMX system exceptions as exactly #UD on CR0.EM and
; #NM on CR0.TS - no OSFXSR condition.
;
; AMD EVIDENCE (APM Vol.4 128-bit media instruction exception entries): the #UD
; cause is stated as "The instruction used XMM registers while CR4.OSFXSR=0",
; i.e. AMD scopes OSFXSR to XMM register use as well. AMD APM Vol.2 11.3.1
; requires CR4.OSFXSR and CR0.EM=0 for legacy SSE; Vol.3 AES exception table
; lists CR0.EM=1 and CR4.OSFXSR=0 for the AES instructions (they use XMM).
;
; Consequently MMX and the SSE family/AES-NI MUST NOT share a rule, and
; AES-NI belongs with the XMM rule because it operates on XMM registers.
; -----------------------------------------------------------------------------
%define RULE_BIT_ONLY        1  ; L3 = L1   (no OS arbitration exists)
%define RULE_AVX_STATE       2  ; L3 = L1 && AVX usable (OSXSAVE + XCR0)
%define RULE_MMX_OSSTATE     3  ; L3 = L1   (EM/TS gate; unobservable, transient)
%define RULE_XMM_OSSTATE     4  ; L3 = L1   (EM/OSFXSR gate; unobservable, hard)
; RULE_AES_GPR is RETIRED in P5.2: its name asserted AES-NI touches only
; general-purpose registers, which is false (AES-NI uses XMM). AES-NI now uses
; RULE_XMM_OSSTATE. The constant is kept only so older references fail loudly
; rather than silently aliasing a live rule value.
%define RULE_AES_GPR         99 ; RETIRED - do not use

; -----------------------------------------------------------------------------
; OS-state requirement classes. This is what the SPECIFICATIONS say is gated.
; It is distinct from L2_REASON (what we could actually observe), so a report
; can say "an OS gate is required here, and we could not observe it".
; -----------------------------------------------------------------------------
%define OSREQ_NONE           0  ; no OS arbitration exists (GPR-only sets)
%define OSREQ_MMX_STATE      1  ; CR0.EM + CR0.TS (MM/x87 state; no OSFXSR)
%define OSREQ_XMM_STATE      2  ; CR0.EM + CR4.OSFXSR (+ CR0.TS); XMM state
%define OSREQ_XSAVE          3  ; CR4.OSXSAVE + XCR0[1:2]; YMM state

; Sentinel used by the rule table's CR_DEP_ON when a capability declares no
; dependency on another capability.
%define CAP_DEP_NONE    0xFFFFFFFF

; -----------------------------------------------------------------------------
; L2 reason codes: WHY L2 holds the value it holds.
;
; These are NOT status tokens. The four status tokens (ST_SUPPORTED /
; ST_NOT_SUPPORTED / ST_NOT_AVAILABLE / ST_NOT_CHECKED) are unchanged and are
; still the only values allowed in L2/L3. A reason code never becomes a status
; and never overrides the L3 derivation.
; -----------------------------------------------------------------------------
%define L2R_UNSET                0  ; not yet assigned (must not survive build)
%define L2R_NO_OS_GATE           1  ; genuinely no OS gate (POPCNT, BMI1, BMI2)
%define L2R_UNOBSERVABLE_PRIV    2  ; gate exists; CR0/CR4 are privileged and
                                    ; cannot be read from ring 3
%define L2R_LEAF_ABSENT          3  ; source CPUID leaf outside declared range
%define L2R_TRANSIENT_OS_MANAGED 4  ; EM/TS class: normal OS state, recovered by
                                    ; the OS (#NM + CLTS); never "unsupported"
%define L2R_MEASURED             5  ; gate WAS observed, via guarded XGETBV/XCR0
%define L2R_NOT_CHECKED          6  ; detection never ran for this capability

; -----------------------------------------------------------------------------
; CAP_FLAGS additions for P5.2 (the existing bits keep their meaning).
; -----------------------------------------------------------------------------
%define CAPF_MMX_EMTS_GATE   0x0100  ; verdict rests on the EM/TS gate class
%define CAPF_XMM_OSFXSR_GATE 0x0200  ; verdict rests on the EM/OSFXSR gate class
%define CAPF_OS_REQ_RECORDED 0x0400  ; CR_OS_REQ was read and stored in CAP_OS_REQ
%define CAPF_RULE_UNKNOWN    0x0800  ; P6-A: rule id not recognised; verdict refused

; -----------------------------------------------------------------------------
; P6-A integrity results, filled by tc_cap_build.
;
;   g_cap_rule_errors : 1 if any capability hit an unrecognised rule id.
;   g_cap_unset_count : number of capabilities whose L2_REASON is still
;                       L2R_UNSET after the build. MUST be 0 for a healthy run.
;
; Both exist so that a missing rule branch can never pass silently: the detection
; layer reports it and the test suites assert on it.
; -----------------------------------------------------------------------------
%ifndef TC_OWNS_CAPINTEGRITY
extern g_cap_rule_errors
extern g_cap_unset_count
%endif

; -----------------------------------------------------------------------------
; Deep CPUID exploration
;
; The Explorer keeps a bounded, pre-computed table of (leaf, subleaf) rows that
; are safe to query: every row was proven <= the declared maximum leaf before
; it was queried. Nothing outside that table is ever passed to CPUID.
; -----------------------------------------------------------------------------
%define CX_MAX_ROWS     64      ; bounded table; nothing is queried past this
%define CX_ROW_SIZE     32      ; per row: leaf, subleaf, eax, ebx, ecx, edx, flags, pad
%define CX_R_LEAF       0
%define CX_R_SUBLEAF    4
%define CX_R_EAX        8
%define CX_R_EBX        12
%define CX_R_ECX        16
%define CX_R_EDX        20
%define CX_R_FLAGS      24
%define CX_R_PAD        28

; CX_R_FLAGS bits
%define CXF_QUERIED     0x01    ; the row was actually passed to CPUID
%define CXF_ZEROED      0x02    ; returned all zeros (unimplemented subleaf)
%define CXF_EXTENDED    0x04    ; leaf is in the extended range (>= 0x80000000)
%define CXF_MULTI_SUB   0x08    ; leaf is a multi-subleaf leaf we enumerate

; -----------------------------------------------------------------------------
; CLI argument modes, shared by the Windows and Linux entry points so both
; platforms accept exactly the same switch set.
; -----------------------------------------------------------------------------
%define ARGMODE_AUTO     0      ; decide from terminal capability (default)
%define ARGMODE_CLI      1      ; --cli / -c / --no-tui / --plain
%define ARGMODE_REPORT   2      ; --report
%define ARGMODE_CPUID    3      ; --cpuid
%define ARGMODE_FEATURES 4      ; --features
%define ARGMODE_TOPOLOGY 5      ; --topology   (P6-B, additive)
%define ARGMODE_EXPORT_TXT 6    ; --export-txt <path>  (P6-C)
%define ARGMODE_EXPORT_CSV 7    ; --export-csv <path>  (P6-C)

; P6-C export invocation: path selected on the command line. Empty means "not
; requested". 512 bytes matches the PATH buffer used by the TUI export page.
%define ARG_PATH_MAX        512

%ifndef TC_OWNS_ARGPATH
extern g_arg_export_path
%endif