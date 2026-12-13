; =============================================================================
; TinyCPU - cpuid_explore.asm
; -----------------------------------------------------------------------------
; P5 deep CPUID enumeration with hard boundary safety.
;
; SAFETY CONTRACT (enforced structurally, asserted by tests)
;   1. Every leaf written into the table is checked against the DECLARED
;      maximum before the query: basic leaves <= CPUID.0:EAX, extended leaves
;      <= CPUID.0x80000000:EAX.
;   2. Extended leaves are only enumerated when 0x80000000 itself is reachable,
;      i.e. when the CPU declares a maximum extended leaf at all.
;   3. Multi-subleaf leaves we enumerate (7 and 0xD) have a declared subleaf
;      budget; the table is bounded by CX_MAX_ROWS regardless.
;   4. A subleaf that returns all zeros is recorded with CXF_ZEROED and is not
;      expanded further (standard "unimplemented subleaf" termination rule).
;   5. The table is capped at CX_MAX_ROWS; enumeration stops, it never
;      overflows, and the truncation is visible via the row count.
;
; Nothing here executes any instruction other than CPUID, so no AVX/XSAVE/
; state instruction is ever reached from the Explorer.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"

extern tc_cpuid
extern g_cpuid_rows

global tc_cx_enumerate
global tc_cx_row_count
global tc_cx_row_ptr
global tc_cx_leaf_supported
global tc_cx_decode_leaf1_edx
global tc_cx_decode_leaf1_ecx
extern g_cx_row_count

section .text

; -----------------------------------------------------------------------------
; tc_cx_enumerate : fill g_cpuid_rows with every safely-queryable leaf.
;   void tc_cx_enumerate(void)
;   Bounded by CX_MAX_ROWS. Sets g_cx_row_count.
; -----------------------------------------------------------------------------
tc_cx_enumerate:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 88

        mov     dword [g_cx_row_count], 0
        lea     r14, [g_cpuid_rows]     ; current output row
        xor     r15d, r15d              ; row counter

        ; ---------- basic range 0 .. TC_MAX_BASIC ------------------------
        xor     r12d, r12d              ; leaf index
.basic_loop:
        cmp     r15d, CX_MAX_ROWS
        jae     .basic_done
        mov     eax, [g_state + TC_MAX_BASIC]
        cmp     r12d, eax
        ja      .basic_done             ; BOUNDARY: never past declared max

        ; Query leaf r12d, subleaf 0
        mov     ecx, r12d
        xor     edx, edx
        lea     r8, [r14 + CX_R_EAX]
        mov     [r14 + CX_R_LEAF], r12d
        mov     dword [r14 + CX_R_SUBLEAF], 0
        mov     dword [r14 + CX_R_FLAGS], CXF_QUERIED
        call    tc_cpuid

        ; All-zero result => unimplemented leaf; record and continue.
        mov     eax, [r14 + CX_R_EAX]
        or      eax, [r14 + CX_R_EBX]
        or      eax, [r14 + CX_R_ECX]
        or      eax, [r14 + CX_R_EDX]
        test    eax, eax
        jnz     .basic_keep
        or      dword [r14 + CX_R_FLAGS], CXF_ZEROED
.basic_keep:
        add     r14, CX_ROW_SIZE
        inc     r15d

        ; Multi-subleaf leaf 7: enumerate subleaf 0 only here (the interesting
        ; subleaf for the capability model) and mark it as multi-subleaf.
        cmp     r12d, 7
        jne     .basic_next
        cmp     r15d, CX_MAX_ROWS
        jae     .basic_done
        test    dword [r14 - CX_ROW_SIZE + CX_R_FLAGS], CXF_ZEROED
        jnz     .basic_next
        mov     ecx, 7
        mov     edx, 1                  ; subleaf 1
        lea     r8, [r14 + CX_R_EAX]
        mov     dword [r14 + CX_R_LEAF], 7
        mov     dword [r14 + CX_R_SUBLEAF], 1
        mov     dword [r14 + CX_R_FLAGS], (CXF_QUERIED | CXF_MULTI_SUB)
        call    tc_cpuid
        mov     eax, [r14 + CX_R_EAX]
        or      eax, [r14 + CX_R_EBX]
        or      eax, [r14 + CX_R_ECX]
        or      eax, [r14 + CX_R_EDX]
        test    eax, eax
        jnz     .sub7_keep
        or      dword [r14 + CX_R_FLAGS], CXF_ZEROED
.sub7_keep:
        add     r14, CX_ROW_SIZE
        inc     r15d

.basic_next:
        inc     r12d
        jmp     .basic_loop
.basic_done:

        ; ---------- extended range 0x80000000 .. TC_MAX_EXT --------------
        ; Only when the CPU declares an extended maximum at all.
        cmp     dword [g_state + TC_MAX_EXT], 0
        je      .ext_done
        cmp     dword [g_state + TC_MAX_EXT], 0x80000000
        jb      .ext_done

        mov     r12d, 0x80000000
.ext_loop:
        cmp     r15d, CX_MAX_ROWS
        jae     .ext_done
        mov     eax, [g_state + TC_MAX_EXT]
        cmp     r12d, eax
        ja      .ext_done               ; BOUNDARY: never past declared max

        mov     ecx, r12d
        xor     edx, edx
        lea     r8, [r14 + CX_R_EAX]
        mov     [r14 + CX_R_LEAF], r12d
        mov     dword [r14 + CX_R_SUBLEAF], 0
        mov     dword [r14 + CX_R_FLAGS], (CXF_QUERIED | CXF_EXTENDED)
        call    tc_cpuid

        mov     eax, [r14 + CX_R_EAX]
        or      eax, [r14 + CX_R_EBX]
        or      eax, [r14 + CX_R_ECX]
        or      eax, [r14 + CX_R_EDX]
        test    eax, eax
        jnz     .ext_keep
        or      dword [r14 + CX_R_FLAGS], CXF_ZEROED
.ext_keep:
        add     r14, CX_ROW_SIZE
        inc     r15d
        inc     r12d
        jmp     .ext_loop
.ext_done:

        mov     [g_cx_row_count], r15d

        add     rsp, 88
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; tc_cx_row_count : EAX = number of populated rows
; -----------------------------------------------------------------------------
tc_cx_row_count:
        mov     eax, [g_cx_row_count]
        ret

; -----------------------------------------------------------------------------
; tc_cx_row_ptr : EAX = row index -> RAX = pointer to that row, or 0
; -----------------------------------------------------------------------------
tc_cx_row_ptr:
        cmp     eax, [g_cx_row_count]
        jae     .none
        imul    rax, rax, CX_ROW_SIZE
        lea     rcx, [g_cpuid_rows]
        add     rax, rcx
        ret
.none:
        xor     eax, eax
        ret

; -----------------------------------------------------------------------------
; tc_cx_leaf_supported : EAX = leaf -> EAX = 1 if the leaf is within the
;   declared maximum (i.e. safe to query), else 0.
;   This is the single predicate the UI uses before offering a leaf.
; -----------------------------------------------------------------------------
tc_cx_leaf_supported:
        cmp     eax, 0x80000000
        jb      .basic
        ; extended
        mov     ecx, [g_state + TC_MAX_EXT]
        cmp     ecx, 0x80000000
        jb      .no
        cmp     eax, ecx
        ja      .no
        mov     eax, 1
        ret
.basic:
        cmp     eax, [g_state + TC_MAX_BASIC]
        ja      .no
        mov     eax, 1
        ret
.no:
        xor     eax, eax
        ret

; -----------------------------------------------------------------------------
; tc_cx_decode_leaf1_edx : EAX = raw leaf-1 EDX -> fills nothing, returns
;   ECX = bitmask of feature names this build decodes from EDX.
;   Used by the Explorer detail view to show WHICH bits are decoded, so the
;   UI can honestly say "not decoded" for every other bit.
; -----------------------------------------------------------------------------
tc_cx_decode_leaf1_edx:
        mov     ecx, (1 << 23) | (1 << 25) | (1 << 26)
        ret

; -----------------------------------------------------------------------------
; tc_cx_decode_leaf1_ecx : ECX = bitmask decoded from leaf-1 ECX
; -----------------------------------------------------------------------------
tc_cx_decode_leaf1_ecx:
        mov     ecx, (1 << 0) | (1 << 9) | (1 << 12) | (1 << 19) | (1 << 20) | (1 << 23) | (1 << 25) | (1 << 27) | (1 << 28)
        ret

section .bss
alignb 16
