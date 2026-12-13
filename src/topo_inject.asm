; =============================================================================
; TinyCPU - topo_inject.asm
; -----------------------------------------------------------------------------
; TEST DOUBLE for the CPUID provider. NEVER linked into a release binary.
;
; It exports the same symbol `tc_prov_cpuid` as the real provider, answering
; from a table the test supplies at link time (tests/topo_inject_stub.asm)
; instead of executing CPUID. That makes branches real hardware will not
; produce on demand - a missing 0x1F, an all-zero walk, an unknown level type,
; duplicate subleafs, an unrecognised cache type, an implausible hypervisor
; bound - deterministic and repeatable.
;
; THREE INDEPENDENT GUARDS AGAINST REACHING A RELEASE BUILD
;   1. Assembly is REFUSED unless TCP_BUILD_TEST_DOUBLE is defined (%error
;      below), so an accidental reference cannot pull this file in.
;   2. Both this file and topo_cpuid.asm export `tc_prov_cpuid`, so linking
;      both fails with a duplicate-symbol error.
;   3. tests/p6b_topology.ps1 searches the release binary for TSTUB_MARKER and
;      declares failure if it is present.
;
; The table is parsed ONCE, lazily, on the first tc_prov_cpuid call, into a
; fixed-size array (TCP_DOUBLE_MAX entries). Parsing is deliberately small and
; only has to accept well-formed input the test script generates.
; =============================================================================

%ifndef TCP_BUILD_TEST_DOUBLE
  %error "topo_inject.asm is a TEST DOUBLE and must only be built with -DTCP_BUILD_TEST_DOUBLE. It must never enter a release binary."
%endif

bits 64
default rel

%include "shared.inc"
%include "topo.inc"

extern tstub_table

global tc_prov_cpuid

%define TCP_DOUBLE_MAX 48
%define DE_LEAF     0
%define DE_SUB      4
%define DE_EAX      8
%define DE_EBX      12
%define DE_ECX      16
%define DE_EDX      20
%define DE_SIZE     24

section .bss
alignb 16
dtbl:       resb (TCP_DOUBLE_MAX * DE_SIZE)
dcount:     resd 1
dparsed:    resd 1
dpn:        resd 1
tmp4:       resd 4

section .text

; -----------------------------------------------------------------------------
; tc_prov_cpuid : ECX = leaf, EDX = subleaf, R8 = out[4]
;   Uniform convention on both platforms (matches the existing tc_cpuid).
; -----------------------------------------------------------------------------
tc_prov_cpuid:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 56

        mov     r12d, ecx                ; leaf
        mov     r13d, edx                ; subleaf
        mov     r14, r8                  ; out pointer

        ; zero the outputs first, exactly like the real provider
        xor     eax, eax
        mov     [r14],    eax
        mov     [r14+4],  eax
        mov     [r14+8],  eax
        mov     [r14+12], eax

        call    ensure_parsed
        test    eax, eax
        jz      .done

        mov     ebx, [dcount]
        lea     rsi, [dtbl]
.scan:
        test    ebx, ebx
        jz      .done
        mov     eax, [rsi + DE_LEAF]
        cmp     eax, r12d
        jne     .next
        mov     eax, [rsi + DE_SUB]
        cmp     eax, r13d
        jne     .next
        mov     eax, [rsi + DE_EAX]
        mov     [r14],    eax
        mov     eax, [rsi + DE_EBX]
        mov     [r14+4],  eax
        mov     eax, [rsi + DE_ECX]
        mov     [r14+8],  eax
        mov     eax, [rsi + DE_EDX]
        mov     [r14+12], eax
        jmp     .done
.next:
        add     rsi, DE_SIZE
        dec     ebx
        jmp     .scan

.done:
        add     rsp, 56
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

; -----------------------------------------------------------------------------
; ensure_parsed : parse tstub_table into dtbl once. EAX = 1 on success.
;
; Grammar (whitespace between entries ignored):
;   entry := key '=' value
;   key   := 'max' | '1f' | '0b' | '04' | '1' | '40' | 'ecx' | '40r'
;          | '1f' DIGIT | '0b' DIGIT | '04' DIGIT
;   value := number [',' number]*
; -----------------------------------------------------------------------------
ensure_parsed:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        push    r14
        push    r15
        sub     rsp, 56

        cmp     dword [dparsed], 1
        je      .ok

        mov     dword [dcount], 0
        lea     rsi, [tstub_table]

.next_entry:
        ; skip separators and spaces
        mov     al, [rsi]
        test    al, al
        jz      .finish
        cmp     al, ';'
        je      .sep
        cmp     al, ' '
        je      .sep
        cmp     al, 9
        je      .sep
        jmp     .key_start
.sep:
        inc     rsi
        jmp     .next_entry

.key_start:
        mov     r15, rsi                 ; key start
        mov     rdi, rsi
.find_eq:
        mov     al, [rdi]
        test    al, al
        jz      .finish
        cmp     al, '='
        je      .have_eq
        cmp     al, ';'
        je      .abandon
        inc     rdi
        jmp     .find_eq

.abandon:
        ; key with no '=' : skip to next ';'
.skip_to_sep:
        mov     al, [rsi]
        test    al, al
        jz      .finish
        cmp     al, ';'
        je      .sep
        inc     rsi
        jmp     .skip_to_sep

.have_eq:
        mov     r14, rdi                 ; '=' position
        sub     r14, r15                 ; key length
        inc     rdi                      ; value start

        ; ---- "max" -> TC_MAX_BASIC, no table entry -------------------------
        cmp     r14, 3
        jne     .k_2plus
        cmp     byte [r15], 'm'
        jne     .k_2plus
        cmp     byte [r15+1], 'a'
        jne     .k_2plus
        cmp     byte [r15+2], 'x'
        jne     .k_2plus
        ; RDI already points at the value; do not reload it from the stack
        ; (an earlier revision read an uninitialised slot here and crashed).
        call    num_at                   ; EAX = value, RDI advanced
        mov     [g_state + TC_MAX_BASIC], eax
        jmp     .after_entry

.k_2plus:
        ; ---- "ecx" (leaf 1 ECX) --------------------------------------------
        cmp     r14, 3
        jne     .k_sl
        cmp     byte [r15], 'e'
        jne     .k_sl
        cmp     byte [r15+1], 'c'
        jne     .k_sl
        cmp     byte [r15+2], 'x'
        jne     .k_sl
        call    num_at
        mov     [tmp4], eax
        mov     [tmp4+4], eax
        mov     [tmp4+8], eax
        mov     [tmp4+12], eax
        mov     r12d, 1                  ; leaf
        xor     r13d, r13d               ; subleaf
        jmp     .store

.k_sl:
        ; ---- "1fN" / "0bN" / "04N"  (3 chars, last a digit) ----------------
        cmp     r14, 3
        jne     .k_40r
        movzx   eax, byte [r15+2]
        sub     eax, '0'
        cmp     eax, 9
        ja      .k_40r
        mov     r13d, eax                ; subleaf
        mov     al, [r15]
        mov     dl, [r15+1]
        cmp     al, '1'
        jne     .s_0b
        cmp     dl, 'f'
        jne     .s_04
        mov     r12d, 0x1F
        jmp     .read4
.s_0b:
        cmp     al, '0'
        jne     .s_04
        cmp     dl, 'b'
        jne     .s_04chk
        mov     r12d, 0x0B
        jmp     .read4
.s_04chk:
        cmp     dl, '4'
        jne     .k_40r
        mov     r12d, 4
        jmp     .read4
.s_04:
        cmp     al, '0'
        jne     .k_40r
        cmp     dl, '4'
        jne     .k_40r
        mov     r12d, 4
.read4:
        call    num_at
        mov     [tmp4], eax
        call    skip_comma_at
        call    num_at
        mov     [tmp4+4], eax
        call    skip_comma_at
        call    num_at
        mov     [tmp4+8], eax
        call    skip_comma_at
        call    num_at
        mov     [tmp4+12], eax
        jmp     .store

.k_40r:
        ; ---- "40r" : leaf 0x40000000 registers -----------------------------
        cmp     r14, 3
        jne     .k_pres
        cmp     byte [r15], '4'
        jne     .k_pres
        cmp     byte [r15+1], '0'
        jne     .k_pres
        cmp     byte [r15+2], 'r'
        jne     .k_pres
        call    num_at
        mov     [tmp4], eax
        call    skip_comma_at
        call    num_at
        mov     [tmp4+4], eax
        call    skip_comma_at
        call    num_at
        mov     [tmp4+8], eax
        call    skip_comma_at
        call    num_at
        mov     [tmp4+12], eax
        mov     r12d, 0x40000000
        xor     r13d, r13d
        jmp     .store

.k_pres:
        ; ---- "<2ch>=0|1" : on 0 record an all-zero entry --------------------
        cmp     r14, 2
        jne     .after_entry
        mov     al, [r15]
        mov     dl, [r15+1]
        mov     r12d, -1
        cmp     al, '1'
        jne     .p_0b
        cmp     dl, 'f'
        jne     .p_one
        mov     r12d, 0x1F
        jmp     .p_do
.p_one:
        mov     r12d, 1
        jmp     .p_do
.p_0b:
        cmp     al, '0'
        jne     .p_40
        cmp     dl, 'b'
        jne     .p_04
        mov     r12d, 0x0B
        jmp     .p_do
.p_04:
        cmp     dl, '4'
        jne     .after_entry
        mov     r12d, 4
        jmp     .p_do
.p_40:
        cmp     al, '4'
        jne     .after_entry
        cmp     dl, '0'
        jne     .after_entry
        mov     r12d, 0x40000000
.p_do:
        cmp     r12d, -1
        je      .after_entry
        call    num_at
        test    eax, eax
        jnz     .after_entry             ; "1" -> leave to explicit reg entries
        ; value 0: a zeroed entry, meaning "leaf not implemented"
        mov     dword [tmp4], 0
        mov     dword [tmp4+4], 0
        mov     dword [tmp4+8], 0
        mov     dword [tmp4+12], 0
        xor     r13d, r13d

.store:
        mov     eax, [dcount]
        cmp     eax, TCP_DOUBLE_MAX
        jae     .after_entry
        lea     r10, [dtbl]
        imul    rcx, rax, DE_SIZE
        add     r10, rcx
        mov     [r10 + DE_LEAF], r12d
        mov     [r10 + DE_SUB],  r13d
        mov     eax, [tmp4]
        mov     [r10 + DE_EAX], eax
        mov     eax, [tmp4+4]
        mov     [r10 + DE_EBX], eax
        mov     eax, [tmp4+8]
        mov     [r10 + DE_ECX], eax
        mov     eax, [tmp4+12]
        mov     [r10 + DE_EDX], eax
        inc     dword [dcount]

.after_entry:
        ; advance RDI past this entry to the next ';'
.adv:
        mov     al, [rdi]
        test    al, al
        jz      .finish
        cmp     al, ';'
        je      .adv_sep
        inc     rdi
        jmp     .adv
.adv_sep:
        mov     rsi, rdi
        jmp     .next_entry

.finish:
        mov     dword [dparsed], 1
.ok:
        mov     eax, 1
        add     rsp, 56
        pop     r15
        pop     r14
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

skip_comma_at:
        cmp     byte [rdi], ','
        jne     .sc
        inc     rdi
.sc:    ret

; num_at : RDI = text -> EAX = value, RDI advanced past digits.
;   Accepts decimal and 0x-prefixed hex.
num_at:
        push    rbx
        xor     eax, eax
        cmp     byte [rdi], '0'
        jne     .dec
        mov     bl, [rdi+1]
        cmp     bl, 'x'
        je      .hex
        cmp     bl, 'X'
        je      .hex
.dec:
        xor     eax, eax
.dl:
        movzx   ebx, byte [rdi]
        cmp     bl, '0'
        jb      .fin
        cmp     bl, '9'
        ja      .fin
        imul    eax, eax, 10
        sub     ebx, '0'
        add     eax, ebx
        inc     rdi
        jmp     .dl
.hex:
        add     rdi, 2
        xor     eax, eax
.hl:
        movzx   ebx, byte [rdi]
        cmp     bl, '0'
        jb      .fin
        cmp     bl, '9'
        jbe     .hacc
        cmp     bl, 'a'
        jb      .hu
        cmp     bl, 'f'
        ja      .fin
        sub     ebx, 'a' - 10
        jmp     .hacc2
.hu:
        cmp     bl, 'A'
        jb      .fin
        cmp     bl, 'F'
        ja      .fin
        sub     ebx, 'A' - 10
.hacc2:
        shl     eax, 4
        add     eax, ebx
        inc     rdi
        jmp     .hl
.hacc:
        sub     ebx, '0'
        shl     eax, 4
        add     eax, ebx
        inc     rdi
        jmp     .hl
.fin:
        pop     rbx
        ret
