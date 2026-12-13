; =============================================================================
; TinyCPU - tests/p6b_driver.asm
; -----------------------------------------------------------------------------
; INJECTION DRIVER for the P6-B collectors. TEST-ONLY; never in dist/.
;
; Links the REAL production collector (src/topo_collect.asm) against the
; table-driven CPUID double (src/topo_inject.asm) and prints one compact
; key=value line describing the resulting struct.
;
; INPUT
;   A fixed file  build\p6b\inj\table.txt :
;       line 1 = case keyword     (topo | cache | hv)
;       line 2 = the table, ';'-separated
;   Table entries:
;       max=<n>                      -> TC_MAX_BASIC
;       1f=<0|1>   1fN=<a,b,c,d>     -> leaf 0x1F presence / subleaf N
;       0b=<0|1>   0bN=<a,b,c,d>     -> leaf 0x0B
;       04=<0|1>   04N=<a,b,c,d>     -> leaf 0x04
;       1=<0|1>    ecx=<n>           -> leaf 1 presence / ECX (bit31 = hv)
;       40=<0|1>   40r=<a,b,c,d>     -> leaf 0x40000000
;
; Using a file removes the need for an argv parser in the driver; the parser is
; test scaffolding and a subtle bug in it would waste far more time than the
; file read. All offsets are absolute (no `default rel`) so label order does not
; matter.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "environ.inc"
%include "topo.inc"

extern tcp_double_table
extern tcp_double_count
extern tc_topo_collect
extern tc_cache_collect
extern tc_hv_collect

extern GetStdHandle
extern WriteFile
extern ExitProcess

extern case_key
extern case_table

global p6b_start
global g_state
global g_topology
global g_environ

section .bss
alignb 16
g_state:     resb TC_STATE_SIZE
g_environ:   resb ENV_SIZE
g_topology:  resb TG_SIZE
outbuf:      resb 8192
outpos:      resd 1
nw:          resd 1
fbytes:      resd 1
filebuf:     resb 8192
kwbuf:       resb 64
tblbuf:      resb 8192
pathw:       resb 512
tmp_vals:    resd 4
zero_vals:   resd 4

section .text

p6b_start:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 96

        mov     dword [outpos], 0
        mov     dword [tcp_double_count], 0
        mov     dword [g_state + TC_MAX_BASIC], 0

        ; The case keyword and the CPUID table are BAKED INTO this build by
        ; tests/p6b_inject.ps1, which writes a small data stub and assembles it
        ; with the driver. That removes all file I/O and argument parsing from
        ; the driver - both were the source of misalignment bugs that produced
        ; plausible-looking garbage, which is worse than a hard failure.
        lea     rsi, [case_table]
        lea     rdi, [tblbuf]
.copy:
        mov     al, [rsi]
        mov     [rdi], al
        test    al, al
        jz      .copied
        inc     rsi
        inc     rdi
        jmp     .copy
.copied:

        call    parse_table

        ; emit the parsed table size so a parser bug is obvious rather than
        ; silently producing plausible-looking numbers
        lea     rcx, [k_entries]
        call    put_str
        mov     eax, [tcp_double_count]
        call    put_dec

        mov     al, [case_key]
        cmp     al, 't'
        je      .case_topo
        cmp     al, 'c'
        je      .case_cache
        cmp     al, 'h'
        je      .case_hv
        jmp     .finish

.case_topo:
        call    tc_topo_collect
        call    emit_topo
        jmp     .finish
.case_cache:
        call    tc_cache_collect
        call    emit_cache
        jmp     .finish
.case_hv:
        call    tc_hv_collect
        call    emit_hv

.finish:
        mov     ecx, 10
        call    put_chr
        call    flush
        xor     ecx, ecx
        call    ExitProcess
; read_table : read table.txt into filebuf. EAX = 1 on success.
; ---------------------------------------------------------------------------

; ---------------------------------------------------------------------------
; parse_table : tblbuf -> tcp_double_table
; ---------------------------------------------------------------------------
parse_table:
        push    rbx
        push    rsi
        push    rdi
        push    r12
        push    r13
        lea     rsi, [tblbuf]
.next_entry:
.trim:
        mov     al, [rsi]
        test    al, al
        jz      .pdone
        cmp     al, ';'
        je      .trimadv
        cmp     al, ' '
        je      .trimadv
        jmp     .have_key
.trimadv:
        inc     rsi
        jmp     .trim
.have_key:
        mov     rdi, rsi
.findeq:
        mov     al, [rdi]
        test    al, al
        jz      .pdone
        cmp     al, '='
        je      .got_eq
        cmp     al, ';'
        je      .to_next
        inc     rdi
        jmp     .findeq
.got_eq:
        mov     r12, rdi
        sub     r12, rsi                ; key length
        inc     rdi                     ; value pointer

        ; ---- "max" ----------------------------------------------------------
        cmp     r12, 3
        jne     .n_max
        cmp     byte [rsi], 'm'
        jne     .n_max
        call    parse_num
        mov     [g_state + TC_MAX_BASIC], eax
        jmp     .to_next

.n_max:
        ; key of form <2ch><digit> : 1fN / 0bN / 04N
        cmp     r12, 3
        jne     .n_two
        mov     al, [rsi]
        mov     ah, [rsi+1]
        movzx   r13d, byte [rsi+2]
        sub     r13d, '0'
        cmp     r13d, 0
        jb      .n_two
        cmp     r13d, 9
        ja      .n_two
        cmp     al, '1'
        jne     .n_0b
        cmp     ah, 'f'
        jne     .n_two
        mov     ebx, 0x1F
        jmp     .n_sl
.n_0b:
        cmp     al, '0'
        jne     .n_04
        cmp     ah, 'b'
        jne     .n_04chk
        mov     ebx, 0x0B
        jmp     .n_sl
.n_04chk:
        cmp     ah, '4'
        jne     .n_two
        mov     ebx, 4
        jmp     .n_sl
.n_04:
        cmp     al, '0'
        jne     .n_two
        cmp     ah, '4'
        jne     .n_two
        mov     ebx, 4
.n_sl:
        ; read four numbers into tmp_vals
        call    parse_num
        mov     [tmp_vals], eax
        call    skip_comma
        call    parse_num
        mov     [tmp_vals+4], eax
        call    skip_comma
        call    parse_num
        mov     [tmp_vals+8], eax
        call    skip_comma
        call    parse_num
        mov     [tmp_vals+12], eax
        jmp     .store4

.n_two:
        ; "ecx" special
        cmp     r12, 3
        jne     .n_40r
        cmp     byte [rsi], 'e'
        jne     .n_40r
        cmp     byte [rsi+1], 'c'
        jne     .n_40r
        cmp     byte [rsi+2], 'x'
        jne     .n_40r
        call    parse_num
        mov     [tmp_vals], eax
        mov     [tmp_vals+4], eax
        mov     [tmp_vals+8], eax
        mov     [tmp_vals+12], eax
        mov     ebx, 1
        mov     r13d, 0
        jmp     .store4

.n_40r:
        cmp     r12, 3
        jne     .n_presence
        cmp     byte [rsi], '4'
        jne     .n_presence
        cmp     byte [rsi+1], '0'
        jne     .n_presence
        cmp     byte [rsi+2], 'r'
        jne     .n_presence
        call    parse_num
        mov     [tmp_vals], eax
        call    skip_comma
        call    parse_num
        mov     [tmp_vals+4], eax
        call    skip_comma
        call    parse_num
        mov     [tmp_vals+8], eax
        call    skip_comma
        call    parse_num
        mov     [tmp_vals+12], eax
        mov     ebx, 0x40000000
        mov     r13d, 0
        jmp     .store4

.n_presence:
        ; "<2ch>=0|1" : value 0 -> store a zeroed leaf entry; 1 -> nothing
        cmp     r12, 2
        jne     .to_next
        mov     al, [rsi]
        mov     ah, [rsi+1]
        mov     ebx, -1
        cmp     al, '1'
        jne     .p_0b
        cmp     ah, 'f'
        jne     .p_one
        mov     ebx, 0x1F
        jmp     .p_do
.p_one:
        mov     ebx, 1
        jmp     .p_do
.p_0b:
        cmp     al, '0'
        jne     .p_40
        cmp     ah, 'b'
        jne     .p_04
        mov     ebx, 0x0B
        jmp     .p_do
.p_04:
        cmp     ah, '4'
        jne     .to_next
        mov     ebx, 4
        jmp     .p_do
.p_40:
        cmp     al, '4'
        jne     .to_next
        cmp     ah, '0'
        jne     .to_next
        mov     ebx, 0x40000000
.p_do:
        cmp     ebx, -1
        je      .to_next
        call    parse_num
        test    eax, eax
        jnz     .to_next                ; "1" -> real CPUID would answer; leave it
        ; value 0 -> record a zeroed entry so the double answers all-zero
        mov     dword [tmp_vals], 0
        mov     dword [tmp_vals+4], 0
        mov     dword [tmp_vals+8], 0
        mov     dword [tmp_vals+12], 0
        xor     r13d, r13d
.store4:
        mov     eax, [tcp_double_count]
        cmp     eax, 64
        jae     .to_next
        lea     r10, [tcp_double_table]
        imul    rcx, rax, 24
        add     r10, rcx
        mov     [r10], ebx
        mov     [r10+4], r13d
        mov     eax, [tmp_vals]
        mov     [r10+8], eax
        mov     eax, [tmp_vals+4]
        mov     [r10+12], eax
        mov     eax, [tmp_vals+8]
        mov     [r10+16], eax
        mov     eax, [tmp_vals+12]
        mov     [r10+20], eax
        inc     dword [tcp_double_count]
        jmp     .to_next

.to_next:
        mov     al, [rsi]
        test    al, al
        jz      .pdone
        cmp     al, ';'
        je      .tns
        inc     rsi
        jmp     .to_next
.tns:   inc     rsi
        jmp     .next_entry
.pdone:
        pop     r13
        pop     r12
        pop     rdi
        pop     rsi
        pop     rbx
        ret

skip_comma:
        cmp     byte [rdi], ','
        jne     .sc
        inc     rdi
.sc:    ret

; parse_num : RDI = text -> EAX = value, RDI advanced
parse_num:
        push    rbx
        xor     eax, eax
        cmp     byte [rdi], '0'
        jne     .dec
        mov     al, [rdi+1]
        cmp     al, 'x'
        je      .hex
        cmp     al, 'X'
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
        jbe     .hacc2
        cmp     bl, 'a'
        jb      .hu
        cmp     bl, 'f'
        ja      .fin
        sub     ebx, 'a' - 10
        jmp     .hacc
.hu:
        cmp     bl, 'A'
        jb      .fin
        cmp     bl, 'F'
        ja      .fin
        sub     ebx, 'A' - 10
.hacc:
        shl     eax, 4
        add     eax, ebx
        inc     rdi
        jmp     .hl
.hacc2:
        sub     ebx, '0'
        shl     eax, 4
        add     eax, ebx
        inc     rdi
        jmp     .hl
.fin:
        pop     rbx
        ret

; ===========================================================================
; EMIT: topology
; ===========================================================================
emit_topo:
        push    rbx
        push    r12
        lea     r13, [g_topology + TG_TOPO]
        mov     eax, [r13 + TP_STATE]
        call    emit_state
        lea     rcx, [k_src]
        call    put_str
        mov     eax, [r13 + TP_SOURCE]
        cmp     eax, TCS_LEAF_1F
        jne     .src0b
        lea     rcx, [v_1f]
        call    put_str
        jmp     .src_done
.src0b:
        cmp     eax, TCS_LEAF_0B
        jne     .src_none
        lea     rcx, [v_0b]
        call    put_str
        jmp     .src_done
.src_none:
        lea     rcx, [v_none]
        call    put_str
.src_done:
        lea     rcx, [k_rows]
        call    put_str
        mov     eax, [r13 + TP_ROWS]
        call    put_dec
        lea     rcx, [k_term]
        call    put_str
        mov     eax, [r13 + TP_FLAGS]
        shr     eax, 3
        and     eax, 1
        call    put_dec
        lea     rcx, [k_clamp]
        call    put_str
        mov     eax, [r13 + TP_FLAGS]
        shr     eax, 4
        and     eax, 1
        call    put_dec
        ; repeat: any row flagged TTF_REPEAT
        xor     r12d, r12d
        xor     ebx, ebx
.rl:    cmp     r12d, [r13 + TP_ROWS]
        jae     .rld
        lea     rdi, [r13 + TP_FIRST_ROW]
        mov     eax, r12d
        imul    rax, TT_SIZE
        add     rdi, rax
        mov     eax, [rdi + TT_FLAGS]
        and     eax, TTF_REPEAT
        or      ebx, eax
        inc     r12d
        jmp     .rl
.rld:
        lea     rcx, [k_repeat]
        call    put_str
        xor     eax, eax
        test    ebx, ebx
        setnz   al
        call    put_dec
        ; type of row 1 (second level)
        lea     rcx, [k_type1]
        call    put_str
        cmp     dword [r13 + TP_ROWS], 2
        jb      .no_t1
        lea     rdi, [r13 + TP_FIRST_ROW]
        add     rdi, TT_SIZE
        mov     eax, [rdi + TT_TYPE]
        call    put_type
        jmp     .t_done
.no_t1:
        lea     rcx, [v_dash]
        call    put_str
.t_done:
        ; rows > 2 means the cap (16) was reached OR many levels
        lea     rcx, [k_nlev]
        call    put_str
        mov     eax, [r13 + TP_ROWS]
        call    put_dec
        pop     r12
        pop     rbx
        ret

; ===========================================================================
emit_cache:
        push    rbx
        push    r12
        lea     r13, [g_topology + TG_CACHE]
        mov     eax, [r13 + CH_STATE]
        call    emit_state
        lea     rcx, [k_rows]
        call    put_str
        mov     eax, [r13 + CH_ROWS]
        call    put_dec
        lea     rcx, [k_term]
        call    put_str
        mov     eax, [r13 + CH_FLAGS]
        and     eax, 1
        call    put_dec
        lea     rcx, [k_clamp]
        call    put_str
        mov     eax, [r13 + CH_FLAGS]
        shr     eax, 1
        and     eax, 1
        call    put_dec

        xor     r12d, r12d
.cl:    cmp     r12d, [r13 + CH_ROWS]
        jae     .cld
        lea     rdi, [r13 + CH_FIRST_ROW]
        mov     eax, r12d
        imul    rax, TC_SIZE
        add     rdi, rax
        ; sizeN=
        lea     rcx, [k_size]
        call    put_str
        mov     eax, r12d
        call    put_dec
        mov     ecx, '='
        call    put_chr
        mov     rax, [rdi + TC_SIZE_BYTES]
        call    put_dec64
        ; ovfN=
        lea     rcx, [k_ovf]
        call    put_str
        mov     eax, r12d
        call    put_dec
        mov     ecx, '='
        call    put_chr
        ; reload rdi (put_dec clobbers it)
        lea     rdi, [r13 + CH_FIRST_ROW]
        mov     eax, r12d
        imul    rax, TC_SIZE
        add     rdi, rax
        mov     eax, [rdi + TC_FLAGS]
        shr     eax, 2
        and     eax, 1
        call    put_dec
        inc     r12d
        jmp     .cl
.cld:
        ; type of row 0
        lea     rcx, [k_t0]
        call    put_str
        cmp     dword [r13 + CH_ROWS], 0
        je      .no_c0
        lea     rdi, [r13 + CH_FIRST_ROW]
        mov     eax, [rdi + TC_TYPE]
        call    put_ctype
        jmp     .c_done
.no_c0:
        lea     rcx, [v_dash]
        call    put_str
.c_done:
        pop     r12
        pop     rbx
        ret

; ===========================================================================
emit_hv:
        lea     r13, [g_topology + TG_HV]
        mov     eax, [r13 + TV_STATE]
        call    emit_hv_state
        lea     rcx, [k_present]
        call    put_str
        mov     eax, [r13 + TV_PRESENT_BIT]
        call    put_dec
        ; nsread: 1 if the namespace was actually consulted, i.e. TV_MAX_LEAF or
        ; TV_VENDOR_B is non-zero. The collector only writes those after the
        ; present-bit gate, so this is a faithful proxy.
        lea     rcx, [k_nsread]
        call    put_str
        mov     eax, [r13 + TV_MAX_LEAF]
        mov     edx, [r13 + TV_VENDOR_B]
        or      eax, edx
        xor     ecx, ecx
        test    eax, eax
        setnz   cl
        mov     eax, ecx
        call    put_dec
        ret

; ===========================================================================
; output primitives
; ===========================================================================
put_chr:
        mov     ecx, [outpos]
        lea     rdx, [outbuf]
        mov     [rdx + rcx], al
        inc     ecx
        mov     [outpos], ecx
        ret

put_str:
        push    rsi
        mov     rsi, rcx
.ps:    mov     al, [rsi]
        test    al, al
        jz      .pse
        call    put_chr
        inc     rsi
        jmp     .ps
.pse:   pop     rsi
        ret

put_dec:
        push    rbx
        push    rsi
        lea     rsi, [rbp-160]
        xor     ebx, ebx
        mov     ecx, 10
.pd:    xor     edx, edx
        div     ecx
        add     dl, '0'
        mov     [rsi + rbx], dl
        inc     ebx
        test    eax, eax
        jnz     .pd
.pdo:   dec     ebx
        mov     al, [rsi + rbx]
        call    put_chr
        test    ebx, ebx
        jnz     .pdo
        pop     rsi
        pop     rbx
        ret

put_dec64:
        push    rbx
        push    rsi
        lea     rsi, [rbp-160]
        xor     ebx, ebx
        mov     rcx, 10
.64:    xor     edx, edx
        div     rcx
        add     dl, '0'
        mov     [rsi + rbx], dl
        inc     ebx
        test    rax, rax
        jnz     .64
.64o:   dec     ebx
        mov     al, [rsi + rbx]
        call    put_chr
        test    ebx, ebx
        jnz     .64o
        pop     rsi
        pop     rbx
        ret

emit_state:
        mov     [rbp-168], eax
        lea     rcx, [k_state]
        call    put_str
        mov     eax, [rbp-168]
        cmp     eax, TCP_ST_DETECTED
        je      .sd
        cmp     eax, TCP_ST_NOT_AVAILABLE
        je      .sna
        cmp     eax, TCP_ST_NOT_CHECKED
        je      .snc
        lea     rcx, [v_unknown]
        jmp     put_str
.sd:    lea     rcx, [v_detected]
        jmp     put_str
.sna:   lea     rcx, [v_na]
        jmp     put_str
.snc:   lea     rcx, [v_notchecked]
        jmp     put_str

emit_hv_state:
        mov     [rbp-168], eax
        lea     rcx, [k_state]
        call    put_str
        mov     eax, [rbp-168]
        cmp     eax, TCH_DETECTED
        je      .hd
        cmp     eax, TCH_NOT_DETECTED
        je      .hnd
        cmp     eax, TCH_HV_UNIDENT
        je      .hhu
        lea     rcx, [v_unknown]
        jmp     put_str
.hd:    lea     rcx, [v_detected]
        jmp     put_str
.hnd:   lea     rcx, [v_notdetected]
        jmp     put_str
.hhu:   lea     rcx, [v_hvunident]
        jmp     put_str

put_type:
        cmp     eax, TCL_SMT
        je      .ts
        cmp     eax, TCL_CORE
        je      .tc
        cmp     eax, TCL_DIE
        je      .td
        lea     rcx, [v_unknown_type]
        jmp     put_str
.ts:    lea     rcx, [v_smt]
        jmp     put_str
.tc:    lea     rcx, [v_core]
        jmp     put_str
.td:    lea     rcx, [v_die]
        jmp     put_str

put_ctype:
        cmp     eax, TCC_DATA
        je      .cd
        cmp     eax, TCC_INSTRUCTION
        je      .ci
        cmp     eax, TCC_UNIFIED
        je      .cu
        lea     rcx, [v_unknown_cache]
        jmp     put_str
.cd:    lea     rcx, [v_data]
        jmp     put_str
.ci:    lea     rcx, [v_inst]
        jmp     put_str
.cu:    lea     rcx, [v_unified]
        jmp     put_str

flush:
        sub     rsp, 40
        mov     ecx, -11
        call    GetStdHandle
        mov     rcx, rax
        lea     rdx, [outbuf]
        mov     r8d, [outpos]
        lea     r9, [nw]
        mov     qword [rsp+32], 0
        call    WriteFile
        add     rsp, 40
        ret

section .data
s_path_ascii db "build\p6b\inj\table.txt", 0

k_state  db "state=", 0
k_src    db " src=", 0
k_rows   db " rows=", 0
k_term   db " term=", 0
k_clamp  db " clamp=", 0
k_repeat db " repeat=", 0
k_type1  db " type1=", 0
k_nlev   db " nlev=", 0
k_size   db " size", 0
k_ovf    db " ovf", 0
k_t0     db " t0=", 0
k_present db " present=", 0
k_nsread db " nsread=", 0
k_entries db " entries=", 0

v_detected      db "DETECTED", 0
v_notdetected   db "NOT_DETECTED", 0
v_hvunident     db "HV_UNIDENTIFIED", 0
v_unknown       db "UNKNOWN", 0
v_na            db "NOT_AVAILABLE", 0
v_notchecked    db "NOT_CHECKED", 0
v_1f            db "0x1F", 0
v_0b            db "0x0B", 0
v_none          db "NONE", 0
v_smt           db "SMT", 0
v_core          db "CORE", 0
v_die           db "DIE", 0
v_unknown_type  db "UNKNOWN-TYPE", 0
v_data          db "DATA", 0
v_inst          db "INSTRUCTION", 0
v_unified       db "UNIFIED", 0
v_unknown_cache db "UNKNOWN-CACHETYPE", 0
v_dash          db "-", 0
v_readfail      db "READFAIL", 0
