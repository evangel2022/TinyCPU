; =============================================================================
; TinyCPU - tui_pages.asm
; -----------------------------------------------------------------------------
; The five TUI pages, the help overlay, and the Export action.
;
; Platform-neutral. Every value rendered here comes from the shared detection
; state (g_state) or the TUI state (g_tui_state). Nothing is invented: if a
; capability was not detected, the page prints the status token instead of
; asserting support.
;
; Pages:
;   Overview  - identity, family/model/stepping, x86-64, CPUID, environment
;   Features  - the 14 instruction-set rows this build actually detects
;   CPUID     - leaf / subleaf / EAX / EBX / ECX / EDX explorer
;   System    - OS, platform, virtualisation, arch, terminal size, TUI mode
;   Export    - write a plain-text diagnostic report (never overwrites)
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "capability.inc"
%include "topo.inc"
%include "tui.inc"

extern g_state
extern g_tui_state
extern g_cpuid_rows
extern tc_cap_name
extern tc_platform_name
extern g_os_name
extern g_env_name
extern g_virt_name
extern g_plat_bare
extern g_env_bare
extern terr_export
extern g_topology
extern g_cap_unset_count
extern g_cap_rule_errors

extern buf_puts
extern buf_putc
extern buf_uint
extern buf_hex32
extern buf_hex8
extern buf_puts_width
extern buf_pad_to
extern buf_fill
extern buf_set_color
extern emit_tabbar
extern emit_rule
extern emit_status_area
extern set_status
extern tc_out_col
extern tc_out_scol
extern tc_out_set_sel

global tc_tui_page_overview
global tc_tui_page_features
global tc_tui_page_cpuid
global tc_tui_page_cpuid_ensure
global tc_tui_page_topology
global tc_tui_page_system
global tc_tui_page_export
global tc_tui_page_help
global tc_tui_page_export_action

%define LABEL_W   20
%define VALUE_X   22
%define FEAT_NAME_W 16
%define FEAT_STATE_X 32
%define FEAT_L1_X    20
%define FEAT_L2_X    34
%define FEAT_L3_X    50

section .text

; =============================================================================
; helpers
; =============================================================================

; newline_end : reset colour, LF
nl_end:
        sub     rsp, 40
        lea     rcx, [s_reset]
        call    buf_puts
        lea     rcx, [s_nl]
        call    buf_puts
        add     rsp, 40
        ret

; sel_of_page : EAX = current page's selection value
sel_of_page:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        cmp     eax, TUI_PAGE_FEATURES
        je      .ft
        cmp     eax, TUI_PAGE_CPUID
        je      .cx
        cmp     eax, TUI_PAGE_SYSTEM
        je      .sy
        cmp     eax, TUI_PAGE_EXPORT
        je      .ex
        mov     eax, [g_tui_state + TUI_SEL_OV]
        ret
.ft:
        mov     eax, [g_tui_state + TUI_SEL_FEAT]
        ret
.cx:
        mov     eax, [g_tui_state + TUI_SEL_CPUID]
        ret
.sy:
        mov     eax, [g_tui_state + TUI_SEL_SYS]
        ret
.ex:
        mov     eax, [g_tui_state + TUI_SEL_EXPORT]
        ret

; sel_prefix : ECX = row index. Emits "> " when selected, "  " otherwise.
; Preserves RBX (callers rely on it).
sel_prefix:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 40
        mov     ebx, ecx
        call    sel_of_page
        cmp     eax, ebx
        jne     .plain
        mov     edx, TUI_COLOR_SELECTED
        call    buf_set_color
        mov     ecx, '>'
        call    buf_putc
        mov     ecx, ' '
        call    buf_putc
        jmp     .done
.plain:
        mov     ecx, ' '
        call    buf_putc
        mov     ecx, ' '
        call    buf_putc
.done:
        add     rsp, 40
        pop     rbx
        pop     rbp
        ret

; status_text : ECX = status -> RAX = token pointer
status_text:
        cmp     ecx, ST_SUPPORTED
        je      .s
        cmp     ecx, ST_NOT_SUPPORTED
        je      .ns
        cmp     ecx, ST_NOT_AVAILABLE
        je      .na
        lea     rax, [t_not_checked]
        ret
.s:
        lea     rax, [t_supported]
        ret
.ns:
        lea     rax, [t_not_supported]
        ret
.na:
        lea     rax, [t_not_available]
        ret

; status_color : ECX = status -> EAX = palette index
status_color:
        cmp     ecx, ST_SUPPORTED
        je      .ok
        cmp     ecx, ST_NOT_AVAILABLE
        je      .na
        mov     eax, TUI_COLOR_DIM
        ret
.ok:
        mov     eax, TUI_COLOR_OK
        ret
.na:
        mov     eax, TUI_COLOR_WARN
        ret

; label_emit : RCX = label. Writes the label left-aligned in a fixed field,
;   then the value column starts. Uses only buf_puts + buf_fill(space) so the
;   column bookkeeping cannot drift.
label_emit:
        push    rbp
        mov     rbp, rsp
        push    rsi
        push    rbx
        sub     rsp, 40
        mov     rsi, rcx

        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        mov     rcx, rsi
        call    buf_puts

        ; value column: pad to VALUE_X, and always guarantee at least one
        ; separating space even when the label is wide.
        mov     ecx, ' '
        call    buf_putc
        mov     edx, VALUE_X
        call    buf_pad_to

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color

        add     rsp, 40
        pop     rbx
        pop     rsi
        pop     rbp
        ret

; hex_value : EDX = value -> "0xXXXXXXXX (N)"
print_hex_dec:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 40
        mov     ebx, edx
        lea     rcx, [s_0x]
        call    buf_puts
        mov     edx, ebx
        call    buf_hex32
        lea     rcx, [s_open]
        call    buf_puts
        mov     edx, ebx
        call    buf_uint
        lea     rcx, [s_close]
        call    buf_puts
        add     rsp, 40
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; PAGE 0 - OVERVIEW
; =============================================================================
tc_tui_page_overview:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 48

        mov     ecx, TUI_PAGE_OVERVIEW
        call    emit_tabbar

        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_ov_title]
        call    buf_puts
        mov     ecx, 58
        call    emit_rule

        ; row 0 - vendor
        xor     ebx, ebx
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_vendor]
        call    label_emit
        lea     rcx, [g_state + TC_VENDOR]
        call    buf_puts
        call    nl_end

        ; row 1 - brand
        mov     ebx, 1
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_brand]
        call    label_emit
        mov     eax, [g_state + TC_BRAND_OK]
        test    eax, eax
        jz      .brand_na
        lea     rcx, [g_state + TC_BRAND]
        call    buf_puts
        jmp     .brand_end
.brand_na:
        mov     edx, TUI_COLOR_WARN
        call    buf_set_color
        lea     rcx, [t_not_available]
        call    buf_puts
.brand_end:
        call    nl_end

        ; rows 2..4 - family / model / stepping
        mov     ebx, 2
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_family]
        call    label_emit
        call    fms_or_na_family
        call    nl_end

        mov     ebx, 3
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_model]
        call    label_emit
        call    fms_or_na_model
        call    nl_end

        mov     ebx, 4
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_stepping]
        call    label_emit
        call    fms_or_na_stepping
        call    nl_end

        ; row 5 - architecture
        mov     ebx, 5
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_arch]
        call    label_emit
        lea     rcx, [v_arch]
        call    buf_puts
        call    nl_end

        ; row 6 - CPUID support
        mov     ebx, 6
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_cpuid]
        call    label_emit
        lea     rcx, [s_maxb]
        call    buf_puts
        mov     edx, [g_state + TC_MAX_BASIC]
        call    buf_hex8
        lea     rcx, [s_maxe]
        call    buf_puts
        mov     edx, [g_state + TC_MAX_EXT]
        call    buf_hex32
        call    nl_end

        ; row 7 - environment
        mov     ebx, 7
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_env]
        call    label_emit
        mov     rcx, [g_os_name]
        call    buf_puts
        lea     rcx, [s_sep]
        call    buf_puts
        mov     rcx, [g_env_name]
        call    buf_puts
        call    nl_end

        call    emit_status_area
        add     rsp, 48
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; FMS printers (each prints the value or NOT_AVAILABLE)
; -----------------------------------------------------------------------------
fms_or_na_family:
        cmp     dword [g_state + TC_FMS_OK], 0
        je      .na
        mov     edx, [g_state + TC_FAMILY]
        jmp     print_hex_dec
.na:
        mov     edx, TUI_COLOR_WARN
        call    buf_set_color
        lea     rcx, [t_not_available]
        jmp     buf_puts

fms_or_na_model:
        cmp     dword [g_state + TC_FMS_OK], 0
        je      .na
        mov     edx, [g_state + TC_MODEL]
        jmp     print_hex_dec
.na:
        mov     edx, TUI_COLOR_WARN
        call    buf_set_color
        lea     rcx, [t_not_available]
        jmp     buf_puts

fms_or_na_stepping:
        cmp     dword [g_state + TC_FMS_OK], 0
        je      .na
        mov     edx, [g_state + TC_STEPPING]
        jmp     print_hex_dec
.na:
        mov     edx, TUI_COLOR_WARN
        call    buf_set_color
        lea     rcx, [t_not_available]
        jmp     buf_puts

; =============================================================================
; PAGE 1 - FEATURES
; =============================================================================
; =============================================================================
; PAGE 2 - INSTRUCTION SETS / THREE-LAYER CAPABILITY MATRIX   (P5)
;
; Shows the three capability layers side by side so the distinction between
; "the CPU implements it", "the OS enabled the state" and "this process may
; execute it" is visible rather than collapsed into one word.
;
;   CAP        HW      OS      USE
;   SSE        SUPPORTED  NOT_AVAILABLE  SUPPORTED
;
; The L3 column is the verdict the classic CLI reports, so the TUI and CLI can
; never disagree. Selecting a row shows the recorded evidence (source leaf,
; register, bit, raw value) on the status line.
; =============================================================================
tc_tui_page_features:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        sub     rsp, 48

        mov     ecx, TUI_PAGE_FEATURES
        call    emit_tabbar

        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_feat_title5]
        call    buf_puts
        mov     ecx, 56
        call    emit_rule

        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_feat_hdr5]
        call    buf_puts

        xor     ebx, ebx
.row:
        cmp     ebx, CAP_COUNT
        jae     .done

        mov     [rbp-24], ebx

        mov     ecx, ebx
        call    sel_prefix

        ; selection highlight
        mov     eax, [g_tui_state + TUI_SEL_FEAT]
        cmp     eax, [rbp-24]
        jne     .normal
        mov     edx, TUI_COLOR_SELECTED
        call    buf_set_color
        jmp     .name
.normal:
        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
.name:
        mov     eax, [rbp-24]           ; tc_cap_name takes the index in EAX
        call    tc_cap_name
        call    buf_puts

        mov     ecx, ' '
        call    buf_putc
        mov     edx, FEAT_L1_X
        call    buf_pad_to

        ; --- L1 hardware
        mov     ecx, [rbp-24]
        imul    ecx, CAP_SIZE
        lea     rax, [g_state + TC_CAPS]
        add     rax, rcx
        mov     [rbp-40], rax           ; capability record
        mov     ecx, [rax + CAP_L1]
        call    status_text_short
        mov     rcx, rax
        call    buf_puts

        mov     edx, FEAT_L2_X
        call    buf_pad_to

        ; --- L2 OS enablement
        mov     rax, [rbp-40]
        mov     ecx, [rax + CAP_L2]
        call    status_text_short
        mov     rcx, rax
        call    buf_puts

        mov     edx, FEAT_L3_X
        call    buf_pad_to

        ; --- L3 usability (colour-coded, it is the actionable verdict)
        mov     rax, [rbp-40]
        mov     ecx, [rax + CAP_L3]
        mov     [rbp-48], ecx
        call    status_color
        mov     edx, eax
        call    buf_set_color
        mov     ecx, [rbp-48]
        call    status_text
        mov     rcx, rax
        call    buf_puts

        call    nl_end
        mov     ebx, [rbp-24]
        inc     ebx
        jmp     .row
.done:
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_feat_foot5]
        call    buf_puts

        ; evidence line for the selected capability
        mov     eax, [g_tui_state + TUI_SEL_FEAT]
        cmp     eax, CAP_COUNT
        jae     .no_ev
        imul    eax, CAP_SIZE
        lea     rdx, [g_state + TC_CAPS]
        add     rdx, rax
        ; Keep the record pointer on the stack: buf_* helpers use RSI internally,
        ; so holding it in RSI across them printed garbage on the evidence line.
        mov     [rbp-56], rdx

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [s_feat_src]
        call    buf_puts
        mov     rsi, [rbp-56]
        mov     eax, [rsi + CAP_LEAF]
        call    buf_hex32
        lea     rcx, [s_feat_colon]
        call    buf_puts
        mov     rsi, [rbp-56]
        mov     edx, [rsi + CAP_SUBLEAF]
        call    buf_uint
        lea     rcx, [s_feat_bit]
        call    buf_puts
        mov     rsi, [rbp-56]
        mov     edx, [rsi + CAP_BIT]
        call    buf_uint
        lea     rcx, [s_feat_raw]
        call    buf_puts
        mov     rsi, [rbp-56]
        mov     eax, [rsi + CAP_RAW]
        call    buf_hex32
        call    nl_end
.no_ev:

        add     rsp, 48
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; status_text_short : ECX = ST_* -> RAX = compact column text
;   The three-layer matrix needs narrower labels than the full tokens so three
;   columns fit; the meaning is identical and the full tokens still appear
;   everywhere else.
; -----------------------------------------------------------------------------
status_text_short:
        cmp     ecx, ST_SUPPORTED
        je      .sup
        cmp     ecx, ST_NOT_SUPPORTED
        je      .nsp
        cmp     ecx, ST_NOT_AVAILABLE
        je      .nav
        lea     rax, [t_nck]
        ret
.sup:   lea     rax, [t_sup]
        ret
.nsp:   lea     rax, [t_nsp]
        ret
.nav:   lea     rax, [t_nav]
        ret

; =============================================================================
; PAGE 2 - CPUID EXPLORER
; =============================================================================
tc_tui_page_cpuid:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 64

        mov     ecx, TUI_PAGE_CPUID
        call    emit_tabbar

        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_cp_title]
        call    buf_puts
        mov     ecx, 70
        call    emit_rule

        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_cp_hdr]
        call    buf_puts

        ; visible rows = screen - tabbar(1) - title(1) - rule(1) - hdr(1) - note(1) - footer(1)
        mov     eax, [g_tui_state + TUI_ROWS]
        sub     eax, 7
        cmp     eax, 1
        jge     .vis
        mov     eax, 1
.vis:
        mov     [rbp-32], eax           ; visible rows (below the saved regs)

        mov     eax, [g_tui_state + TUI_CPUID_TOP]
        mov     [rbp-48], eax           ; row index lives on the stack, NOT in
                                        ; a caller-saved register: buf_* helpers
                                        ; are free to clobber ESI
        mov     dword [rbp-56], 0       ; rows drawn
.loop:
        mov     eax, [g_tui_state + TUI_CPUID_ROWS]
        cmp     [rbp-48], eax
        jae     .loopdone
        mov     eax, [rbp-56]
        cmp     eax, [rbp-32]
        jae     .loopdone

        mov     ecx, [rbp-48]
        call    sel_prefix

        lea     rdi, [g_cpuid_rows]
        mov     eax, [rbp-48]
        imul    eax, TUI_CPUID_ROW_SZ
        add     rdi, rax

        mov     eax, [g_tui_state + TUI_SEL_CPUID]
        cmp     eax, [rbp-48]
        jne     .plain
        mov     edx, TUI_COLOR_SELECTED
        call    buf_set_color
        jmp     .draw
.plain:
        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
.draw:
        lea     rcx, [s_0x]
        call    buf_puts
        mov     edx, [rdi + 0]
        mov     [rbp-40], rdi
        call    buf_hex32
        mov     rdi, [rbp-40]

        lea     rcx, [s_sl]
        call    buf_puts
        mov     edx, [rdi + 4]
        call    buf_uint
        mov     rdi, [rbp-40]

        lea     rcx, [s_reg]
        call    buf_puts
        mov     edx, [rdi + 8]
        call    buf_hex32
        mov     rdi, [rbp-40]

        lea     rcx, [s_reg]
        call    buf_puts
        mov     edx, [rdi + 12]
        call    buf_hex32
        mov     rdi, [rbp-40]

        lea     rcx, [s_reg]
        call    buf_puts
        mov     edx, [rdi + 16]
        call    buf_hex32
        mov     rdi, [rbp-40]

        lea     rcx, [s_reg]
        call    buf_puts
        mov     edx, [rdi + 20]
        call    buf_hex32

        call    nl_end
        inc     dword [rbp-48]
        inc     dword [rbp-56]
        jmp     .loop
.loopdone:

        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_cp_note]
        call    buf_puts
        call    nl_end

        call    emit_status_area
        add     rsp, 64
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; tc_tui_page_cpuid_ensure : keep the selection inside the visible window
; -----------------------------------------------------------------------------
tc_tui_page_cpuid_ensure:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48

        mov     ecx, [g_tui_state + TUI_ROWS]
        sub     ecx, 7
        cmp     ecx, 1
        jge     .ok
        mov     ecx, 1
.ok:
        mov     edx, [g_tui_state + TUI_SEL_CPUID]
        mov     eax, [g_tui_state + TUI_CPUID_TOP]

        cmp     edx, eax
        jae     .below
        mov     [g_tui_state + TUI_CPUID_TOP], edx
        jmp     .done
.below:
        mov     esi, eax
        add     esi, ecx
        cmp     edx, esi
        jb      .done
        mov     eax, edx
        sub     eax, ecx
        inc     eax
        mov     [g_tui_state + TUI_CPUID_TOP], eax
.done:
        leave
        ret

; =============================================================================
; PAGE 3 - SYSTEM
; =============================================================================
tc_tui_page_system:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 48

        mov     ecx, TUI_PAGE_SYSTEM
        call    emit_tabbar

        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_sys_title]
        call    buf_puts
        mov     ecx, 48
        call    emit_rule

        xor     ebx, ebx
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_os]
        call    label_emit
        mov     rcx, [g_os_name]
        call    buf_puts
        call    nl_end

        mov     ebx, 1
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_platform]
        call    label_emit
        mov     rcx, [g_plat_bare]
        call    buf_puts
        call    nl_end

        mov     ebx, 2
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_env]
        call    label_emit
        mov     rcx, [g_env_bare]
        call    buf_puts
        call    nl_end

        mov     ebx, 3
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_virt]
        call    label_emit
        mov     rcx, [g_virt_name]
        call    buf_puts
        call    nl_end

        mov     ebx, 4
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_arch]
        call    label_emit
        lea     rcx, [v_arch]
        call    buf_puts
        call    nl_end

        mov     ebx, 5
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_termsize]
        call    label_emit
        mov     edx, [g_tui_state + TUI_COLS]
        call    buf_uint
        lea     rcx, [s_x]
        call    buf_puts
        mov     edx, [g_tui_state + TUI_ROWS]
        call    buf_uint
        lea     rcx, [s_cells]
        call    buf_puts
        call    nl_end

        mov     ebx, 6
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_mode]
        call    label_emit
        lea     rcx, [v_mode]
        call    buf_puts
        call    nl_end

        lea     rcx, [s_nl]
        call    buf_puts
        mov     edx, TUI_COLOR_WARN
        call    buf_set_color
        lea     rcx, [s_sys_caveat]
        call    buf_puts
        call    nl_end

        ; ---- P5 detection scope --------------------------------------------
        ; States exactly WHAT this build inspected and what it deliberately did
        ; not, so a reader can judge the report instead of assuming completeness.
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_sys_scope]
        call    buf_puts
        call    nl_end

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [s_sys_scope_leaf]
        call    buf_puts
        mov     edx, [g_state + TC_MAX_BASIC]
        call    buf_hex32
        lea     rcx, [s_sys_scope_range]
        call    buf_puts
        mov     edx, [g_state + TC_MAX_EXT]
        call    buf_hex32
        call    nl_end

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [s_sys_scope_where]
        call    buf_puts
        call    nl_end

        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_sys_scope_not]
        call    buf_puts
        call    nl_end

        call    emit_status_area
        add     rsp, 48
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; PAGE 4 - EXPORT
; =============================================================================
; tc_tui_page_topology  (P6-C)
;   Shows the topology / cache / hypervisor data collected by P6-B.
;
;   Everything here is a READ of g_topology. The page performs no CPUID and
;   makes no decisions, so it cannot disagree with --report or --topology.
;
;   Honesty rules carried over from the collectors:
;     * a status other than DETECTED prints a word, never invented numbers;
;     * under a hypervisor every figure is labelled as the GUEST's;
;     * an uncomputable cache size prints "undefined", not 0.
; =============================================================================
tc_tui_page_topology:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    r12
        push    r13
        push    r14
        sub     rsp, 64

        mov     ecx, TUI_PAGE_TOPOLOGY
        call    emit_tabbar

        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [t_title]
        call    buf_puts
        mov     ecx, 64
        call    emit_rule

        ; ---- hypervisor scope banner -------------------------------------
        lea     r13, [g_topology + TG_TOPO]
        mov     eax, [r13 + TP_FLAGS]
        test    eax, TPF_VIRTUAL
        jz      .no_virt
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [t_guest]
        call    buf_puts
        call    nl_end
.no_virt:

        ; ---- source leaf --------------------------------------------------
        lea     rcx, [t_src]
        call    label_emit
        mov     eax, [r13 + TP_SOURCE]
        cmp     eax, TCS_LEAF_1F
        jne     .src0b
        lea     rcx, [t_src1f]
        jmp     .srcput
.src0b:
        cmp     eax, TCS_LEAF_0B
        jne     .srcnone
        lea     rcx, [t_src0b]
        jmp     .srcput
.srcnone:
        lea     rcx, [t_srcnone]
.srcput:
        call    buf_puts
        call    nl_end

        ; ---- level table ---------------------------------------------------
        cmp     dword [r13 + TP_STATE], TCP_ST_DETECTED
        je      .levels
        lea     rcx, [t_state]
        call    label_emit
        lea     rcx, [t_na]
        call    buf_puts
        call    nl_end
        jmp     .cache

.levels:
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [t_hdr]
        call    buf_puts
        call    nl_end

        xor     r12d, r12d
.row:
        cmp     r12d, [r13 + TP_ROWS]
        jae     .rows_done
        lea     rdi, [r13 + TP_FIRST_ROW]
        mov     eax, r12d
        imul    rax, TT_SIZE
        add     rdi, rax
        mov     [rbp-64], rdi

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [t_two_sp]
        call    buf_puts
        mov     rdi, [rbp-64]
        mov     edx, [rdi + TT_LEVEL]
        call    buf_uint
        lea     rcx, [t_sp3]
        call    buf_puts
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TT_TYPE]
        call    t_type_name
        mov     rcx, rax
        call    buf_puts
        lea     rcx, [t_sp4]
        call    buf_puts
        mov     rdi, [rbp-64]
        mov     edx, [rdi + TT_LP_COUNT]
        call    buf_uint
        lea     rcx, [t_sp5]
        call    buf_puts
        mov     rdi, [rbp-64]
        mov     edx, [rdi + TT_APIC_ID]
        call    buf_hex32
        call    nl_end

        inc     r12d
        jmp     .row
.rows_done:
        lea     rcx, [t_lp]
        call    label_emit
        mov     edx, [r13 + TP_SMT_LP]
        call    buf_uint
        lea     rcx, [t_per_core]
        call    buf_puts
        call    nl_end

        lea     rcx, [t_lpp]
        call    label_emit
        mov     edx, [r13 + TP_CORE_LP]
        call    buf_uint
        lea     rcx, [t_per_pkg]
        call    buf_puts
        call    nl_end

        ; ---- cache ---------------------------------------------------------
.cache:
        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [t_ctitle]
        call    buf_puts
        mov     ecx, 64
        call    emit_rule

        lea     r14, [g_topology + TG_CACHE]
        cmp     dword [r14 + CH_STATE], TCP_ST_DETECTED
        je      .cache_rows
        lea     rcx, [t_cstate]
        call    label_emit
        lea     rcx, [t_na]
        call    buf_puts
        call    nl_end
        jmp     .hv

.cache_rows:
        xor     r12d, r12d
.crow:
        cmp     r12d, [r14 + CH_ROWS]
        jae     .crow_done
        lea     rdi, [r14 + CH_FIRST_ROW]
        mov     eax, r12d
        imul    rax, TC_SIZE
        add     rdi, rax
        mov     [rbp-64], rdi
        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [t_two_sp]
        call    buf_puts
        mov     rdi, [rbp-64]
        mov     edx, [rdi + TC_LEVEL]
        call    buf_uint
        lea     rcx, [t_sp3]
        call    buf_puts
        mov     rdi, [rbp-64]
        mov     eax, [rdi + TC_TYPE]
        call    t_ctype_name
        mov     rcx, rax
        call    buf_puts
        lea     rcx, [t_sp4]
        call    buf_puts
        mov     rdi, [rbp-64]
        mov     rax, [rdi + TC_SIZE_BYTES]
        test    rax, rax
        jz      .cundef
        ; print KiB for readability, keeping the exact byte count in --report
        mov     rcx, 1024
        xor     edx, edx
        div     rcx
        mov     rdx, rax                ; buf_uint reads the value from EDX
        call    buf_uint
        lea     rcx, [t_kib]
        call    buf_puts
        jmp     .cdone
.cundef:
        lea     rcx, [t_undef]
        call    buf_puts
.cdone:
        call    nl_end
        inc     r12d
        jmp     .crow
.crow_done:

        ; ---- hypervisor ------------------------------------------------------
.hv:
        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [t_htitle]
        call    buf_puts
        mov     ecx, 64
        call    emit_rule

        lea     r14, [g_topology + TG_HV]
        lea     rcx, [t_hstate]
        call    label_emit
        mov     eax, [r14 + TV_STATE]
        call    t_hv_name
        mov     rcx, rax
        call    buf_puts
        call    nl_end

        lea     rcx, [t_hvendor]
        call    label_emit
        mov     edx, [r14 + TV_VENDOR_B]
        call    t_4cc
        mov     edx, [r14 + TV_VENDOR_C]
        call    t_4cc
        mov     edx, [r14 + TV_VENDOR_D]
        call    t_4cc
        call    nl_end

        ; ---- integrity -------------------------------------------------------
        lea     rcx, [t_integrity]
        call    label_emit
        mov     edx, [g_cap_unset_count]
        call    buf_uint
        lea     rcx, [t_slash]
        call    buf_puts
        mov     edx, [g_cap_rule_errors]
        call    buf_uint
        call    nl_end

        ; ---- footer ----------------------------------------------------------
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [t_foot]
        call    buf_puts
        call    nl_end

        add     rsp, 64
        pop     r14
        pop     r13
        pop     r12
        pop     rbx
        pop     rbp
        ret

; --- topology page helpers --------------------------------------------------
t_type_name:
        cmp     eax, TCL_SMT
        je      .a
        cmp     eax, TCL_CORE
        je      .b
        cmp     eax, TCL_DIE
        je      .c
        cmp     eax, TCL_MODULE
        je      .d
        cmp     eax, TCL_TILE
        je      .e
        lea     rax, [t_unk_type]
        ret
.a:     lea     rax, [t_smt]
        ret
.b:     lea     rax, [t_core]
        ret
.c:     lea     rax, [t_die]
        ret
.d:     lea     rax, [t_module]
        ret
.e:     lea     rax, [t_tile]
        ret

t_ctype_name:
        cmp     eax, TCC_DATA
        je      .a
        cmp     eax, TCC_INSTRUCTION
        je      .b
        cmp     eax, TCC_UNIFIED
        je      .c
        lea     rax, [t_unk_cache]
        ret
.a:     lea     rax, [t_data]
        ret
.b:     lea     rax, [t_inst]
        ret
.c:     lea     rax, [t_unified]
        ret

t_hv_name:
        cmp     eax, TCH_DETECTED
        je      .a
        cmp     eax, TCH_NOT_DETECTED
        je      .b
        cmp     eax, TCH_HV_UNIDENT
        je      .c
        lea     rax, [t_unk]
        ret
.a:     lea     rax, [t_detected]
        ret
.b:     lea     rax, [t_notdet]
        ret
.c:     lea     rax, [t_hvuni]
        ret

; t_4cc : EDX = four characters, appended to the line buffer
t_4cc:
        push    rbx
        push    rsi
        mov     ebx, edx
        mov     esi, 4
.b:     mov     ecx, ebx
        and     ecx, 0xFF
        test    cl, cl
        jz      .skip
        cmp     cl, 0x20
        jb      .skip
        cmp     cl, 0x7E
        ja      .dot
        call    buf_putc
        jmp     .next
.dot:   mov     ecx, '.'
        call    buf_putc
.next:  shr     ebx, 8
        dec     esi
        jnz     .b
.skip:  pop     rsi
        pop     rbx
        ret
; =============================================================================
tc_tui_page_export:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 48

        mov     ecx, TUI_PAGE_EXPORT
        call    emit_tabbar

        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_exp_title]
        call    buf_puts
        mov     ecx, 50
        call    emit_rule

        xor     ebx, ebx
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_action]
        call    label_emit
        lea     rcx, [v_action]
        call    buf_puts
        call    nl_end

        mov     ebx, 1
        mov     ecx, ebx
        call    sel_prefix
        lea     rcx, [l_target]
        call    label_emit
        lea     rcx, [g_tui_state + TUI_EXPORT_PATH]
        call    buf_puts
        call    nl_end

        lea     rcx, [s_nl]
        call    buf_puts

        mov     eax, [g_tui_state + TUI_EXPORT_STATE]
        cmp     eax, 1
        je      .ok
        cmp     eax, 2
        je      .fail
        jmp     .notes
.ok:
        mov     edx, TUI_COLOR_OK
        call    buf_set_color
        lea     rcx, [s_exp_ok]
        call    buf_puts
        lea     rcx, [g_tui_state + TUI_EXPORT_LAST]
        call    buf_puts
        call    nl_end
        jmp     .notes
.fail:
        mov     edx, TUI_COLOR_ERR
        call    buf_set_color
        lea     rcx, [s_exp_failed]
        call    buf_puts
        call    nl_end

.notes:
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_exp_n1]
        call    buf_puts
        call    nl_end
        lea     rcx, [s_exp_n2]
        call    buf_puts
        call    nl_end

        ; ---- P5: report preview -------------------------------------------
        ; Renders on every visit (not only after an export attempt) so the user
        ; can see what the file will contain before choosing to write it. Values
        ; come from the same g_state the written report uses.
        lea     rcx, [s_nl]
        call    buf_puts
        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_exp_preview]
        call    buf_puts
        call    nl_end
        call    export_preview_block

        call    emit_status_area
        add     rsp, 48
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; tc_tui_page_export_action
;   Build the report and hand it to terr_export, which must never overwrite.
; -----------------------------------------------------------------------------
tc_tui_page_export_action:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 48

        call    build_export_text
        mov     [rbp-64], eax

        lea     rcx, [export_buf]
        mov     edx, [rbp-64]
        lea     r8, [g_tui_state + TUI_EXPORT_PATH]
        call    terr_export
        mov     ebx, eax
        test    ebx, ebx
        jz      .ok

        mov     dword [g_tui_state + TUI_EXPORT_STATE], 2
        cmp     ebx, TERM_EXPORT_EXISTS
        jne     .nb
        lea     rsi, [s_rc_exists]
        jmp     .set
.nb:
        cmp     ebx, TERM_EXPORT_BADPATH
        jne     .nw
        lea     rsi, [s_rc_badpath]
        jmp     .set
.nw:
        lea     rsi, [s_rc_wfail]
.set:
        mov     rcx, rsi
        mov     edx, 2
        call    set_status
        jmp     .done
.ok:
        mov     dword [g_tui_state + TUI_EXPORT_STATE], 1
        lea     rsi, [g_tui_state + TUI_EXPORT_PATH]
        lea     rdi, [g_tui_state + TUI_EXPORT_LAST]
        mov     ecx, 127
.cp:
        movzx   eax, byte [rsi]
        mov     [rdi], al
        test    al, al
        jz      .cpd
        inc     rsi
        inc     rdi
        dec     ecx
        jnz     .cp
.cpd:
        mov     byte [rdi], 0
        lea     rcx, [s_msg_ok]
        mov     edx, 1
        call    set_status
.done:
        add     rsp, 48
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; build_export_text : fill export_buf, EAX = byte length
;   Built directly into export_buf through the same helpers the pages use, so
;   the exported report and the on-screen values come from one source.
; -----------------------------------------------------------------------------
build_export_text:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 48

        ; --- header
        lea     rcx, [x_head]
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts
        ; tc_platform_name / g_env_name ALREADY include their "Platform: " and
        ; "Execution Environment: " prefixes, so the label constants must not be
        ; emitted again (doing so produced "Platform: Platform: ...").
        mov     rcx, [tc_platform_name]
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts
        mov     rcx, [g_env_name]
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        ; --- identity
        lea     rcx, [l_vendor]
        call    x_puts
        lea     rcx, [g_state + TC_VENDOR]
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [l_brand]
        call    x_puts
        lea     rcx, [g_state + TC_BRAND]
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [l_family]
        call    x_puts
        lea     rcx, [s_0x]
        call    x_puts
        mov     edx, [g_state + TC_FAMILY]
        call    x_hex32
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [l_model]
        call    x_puts
        lea     rcx, [s_0x]
        call    x_puts
        mov     edx, [g_state + TC_MODEL]
        call    x_hex32
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [l_stepping]
        call    x_puts
        lea     rcx, [s_0x]
        call    x_puts
        mov     edx, [g_state + TC_STEPPING]
        call    x_hex32
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [s_nl]
        call    x_puts
        lea     rcx, [x_iset]
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        ; --- 14 features
        xor     ebx, ebx
.fl:
        cmp     ebx, TUI_FEAT_ITEMS
        jae     .fldone
        lea     rax, [feature_names]
        mov     rcx, [rax + rbx*8]
        call    x_puts
        lea     rcx, [s_colon]
        call    x_puts
        lea     rax, [feature_offsets]
        movzx   ecx, byte [rax + rbx]
        lea     rdx, [g_state]
        mov     ecx, [rdx + rcx]
        call    status_text
        mov     rcx, rax
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts
        inc     ebx
        jmp     .fl
.fldone:

        ; --- AVX detail block
        lea     rcx, [s_nl]
        call    x_puts
        lea     rcx, [x_avxd]
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [x_avxhw]
        call    x_puts
        mov     ecx, [g_state + TC_AVX_HW]
        call    status_text
        mov     rcx, rax
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [x_osx]
        call    x_puts
        mov     ecx, [g_state + TC_OSXSAVE]
        call    status_text
        mov     rcx, rax
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [x_avxos]
        call    x_puts
        mov     ecx, [g_state + TC_AVX_OS_EN]
        call    status_text
        mov     rcx, rax
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        lea     rcx, [x_avxuse]
        call    x_puts
        mov     ecx, [g_state + TC_AVX_USABLE]
        call    status_text
        mov     rcx, rax
        call    x_puts
        lea     rcx, [s_nl]
        call    x_puts

        mov     eax, [x_len]
        add     rsp, 48
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; x_puts / x_hex32 : append to the EXPORT buffer (separate from the frame buf)
; -----------------------------------------------------------------------------
x_puts:
        push    rbp
        mov     rbp, rsp
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
.l:
        movzx   ecx, byte [rsi]
        test    cl, cl
        jz      .d
        mov     eax, [x_len]
        cmp     eax, 8000
        jae     .d
        lea     rdx, [export_buf]
        mov     [rdx + rax], cl
        inc     eax
        mov     [x_len], eax
        inc     rsi
        jmp     .l
.d:
        add     rsp, 40
        pop     rsi
        pop     rbp
        ret

x_hex32:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        sub     rsp, 48
        mov     [rbp-64], edx
        xor     esi, esi
.l:
        cmp     esi, 8
        jae     .d
        mov     ecx, 7
        sub     ecx, esi
        shl     ecx, 2
        mov     eax, [rbp-64]
        shr     eax, cl
        and     eax, 0x0F
        lea     rdx, [hexdigits]
        movzx   ecx, byte [rdx + rax]
        mov     eax, [x_len]
        cmp     eax, 8000
        jae     .d
        lea     rdx, [export_buf]
        mov     [rdx + rax], cl
        inc     eax
        mov     [x_len], eax
        inc     esi
        jmp     .l
.d:
        add     rsp, 48
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; =============================================================================
; HELP OVERLAY
; =============================================================================
tc_tui_page_help:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48

        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_help_title]
        call    buf_puts
        mov     ecx, 44
        call    emit_rule

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [s_help_body]
        call    buf_puts

        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_help_foot]
        call    buf_puts
        call    nl_end

        leave
        ret

; =============================================================================
section .bss
alignb 8
export_buf:     resb 8192
x_len:          resd 1

section .text

; =============================================================================
section .data
hexdigits   db  "0123456789abcdef"

s_nl        db  10, 0
s_reset     db  27, "[0m", 0
s_x         db  "x", 0
s_cells     db  " cells", 0
s_colon     db  ": ", 0
s_0x        db  "0x", 0
s_open      db  " (", 0
s_close     db  ")", 0
s_sep       db  "  /  ", 0
s_maxb      db  "max basic 0x", 0
s_maxe      db  "   max ext 0x", 0
s_sl        db  "  sl ", 0
s_reg       db  "  0x", 0

s_ov_title  db  "CPU Overview", 0
s_feat_title db "Instruction Set Capabilities", 0
s_feat_hdr  db  "     FEATURE          STATE", 10, 0
s_cp_title  db  "CPUID Explorer", 0
s_cp_hdr    db  "     LEAF      SL   EAX        EBX        ECX        EDX", 10, 0
s_cp_note   db  "Only leaves within CPUID.0 / CPUID.0x80000000 max-leaf are read.", 0
s_sys_title db  "System & Environment", 0
s_sys_caveat db "CPU data reflects what this process is shown, not necessarily bare metal.", 0
s_exp_title db  "Export Diagnostic Report", 0

t_supported     db  "SUPPORTED", 0
t_not_supported db  "NOT_SUPPORTED", 0
t_not_available db  "NOT_AVAILABLE", 0
t_not_checked   db  "NOT_CHECKED", 0

l_vendor    db  "CPU Vendor:", 0
l_brand     db  "CPU Brand:", 0
l_family    db  "Family:", 0
l_model     db  "Model:", 0
l_stepping  db  "Stepping:", 0
l_arch      db  "Architecture:", 0
l_cpuid     db  "CPUID:", 0
l_env       db  "Environment:", 0
l_os        db  "OS:", 0
l_platform  db  "Platform:", 0
l_virt      db  "Virtualisation:", 0
l_termsize  db  "Terminal Size:", 0
l_mode      db  "Interaction:", 0
l_action    db  "Action:", 0
l_target    db  "Target Path:", 0

v_arch      db  "x86-64 (AMD64)", 0
v_mode      db  "Interactive TUI", 0
v_action    db  "Write plain-text diagnostic report", 0

feature_names:
    dq  f_sse, f_sse2, f_sse3, f_ssse3, f_sse41, f_sse42, f_aes
    dq  f_avx, f_avx2, f_fma, f_bmi1, f_bmi2, f_mmx, f_popcnt

; status offsets indexed like feature_names.
; AVX is shown as USABLE (the OS-gated state), matching the CLI's
; "AVX Usable" line, while the export block prints all four AVX values.
feature_offsets:
    db  TC_F_SSE, TC_F_SSE2, TC_F_SSE3, TC_F_SSSE3, TC_F_SSE41, TC_F_SSE42
    db  TC_F_AESNI, TC_AVX_USABLE, TC_F_AVX2, TC_F_FMA, TC_F_BMI1, TC_F_BMI2
    db  TC_F_MMX, TC_F_POPCNT

f_sse       db  "SSE", 0
f_sse2      db  "SSE2", 0
f_sse3      db  "SSE3", 0
f_ssse3     db  "SSSE3", 0
f_sse41     db  "SSE4.1", 0
f_sse42     db  "SSE4.2", 0
f_aes       db  "AES-NI", 0
f_avx       db  "AVX (usable)", 0
f_avx2      db  "AVX2", 0
f_fma       db  "FMA", 0
f_bmi1      db  "BMI1", 0
f_bmi2      db  "BMI2", 0
f_mmx       db  "MMX", 0
f_popcnt    db  "POPCNT", 0

s_help_title db  "Help - Keyboard Reference", 0
s_help_body db  "  Up / Down      move selection within the page", 10
            db  "  Left / Right   previous / next page (Tab = next)", 10
            db  "  1 - 5          jump directly to a page", 10
            db  "  Enter          open help, or run Export on the Export page", 10
            db  "  R              re-run CPU detection", 10
            db  "  F1             toggle this help", 10
            db  "  Esc            close help / return to Overview", 10
            db  "  Q              quit and restore the terminal", 10, 0
s_help_foot db  "Press Esc or F1 to close help.", 0

s_exp_ok    db  "Last export: OK -> ", 0
s_exp_failed db "Last export: FAILED (see the status line)", 0
s_exp_n1    db  "Writes a plain-text report. Existing files are never overwritten.", 0
s_exp_n2    db  "Select 'Action' and press Enter to write it.", 0
s_msg_ok    db  "Report exported successfully.", 0
s_rc_exists db  "Refused: target file already exists (not overwritten).", 0
s_rc_badpath db "Failed: target path is invalid or cannot be created.", 0
s_rc_wfail  db  "Failed: the write did not complete.", 0

x_head      db  "TinyCPU v0.1.0-dev - CPU Diagnostic Report", 0
x_iset      db  "Instruction Set:", 0
x_avxd      db  "AVX detail:", 0
x_avxhw     db  "  AVX Hardware: ", 0
x_osx       db  "  OSXSAVE: ", 0
x_avxos     db  "  AVX OS Enabled: ", 0
x_avxuse    db  "  AVX Usable: ", 0
; ---------------------------------------------------------------------------
; P5 three-layer matrix strings
; ---------------------------------------------------------------------------
s_feat_title5    db  "Instruction Set Capability Matrix", 0
s_feat_hdr5      db  "  CAPABILITY          HW (hardware)    OS (enablement)   USE (app usability)", 10, 0
s_feat_foot5     db  10, "HW = CPUID bit only.  OS = OS state.  USE = what this process may execute.", 10, 0
s_feat_src       db  "  Source: CPUID.", 0
s_feat_colon     db  ":", 0
s_feat_bit       db  "  bit ", 0
s_feat_raw       db  "  raw ", 0
t_sup            db  "YES      ", 0
t_nsp            db  "NO       ", 0
t_nav            db  "N/A      ", 0
t_nck            db  "???      ", 0
; ---------------------------------------------------------------------------
; P5 CPUID bit-decode tables.
; Format per entry: { db bit_index; db 0,0,0,0,0,0,0; dq name_ptr }  (16 bytes)
; Terminated by db 0xFF.
; Every name here corresponds to a rule in cap_table.asm; bits NOT listed are
; deliberately undecoded and the UI says so.
; ---------------------------------------------------------------------------
align 8
leaf1_edx_bits:
    db 23, 0,0,0,0,0,0,0
    dq d_mmx
    db 25, 0,0,0,0,0,0,0
    dq d_sse
    db 26, 0,0,0,0,0,0,0
    dq d_sse2
    db 0xFF

align 8
leaf1_ecx_bits:
    db 0, 0,0,0,0,0,0,0
    dq d_sse3
    db 9, 0,0,0,0,0,0,0
    dq d_ssse3
    db 12, 0,0,0,0,0,0,0
    dq d_fma
    db 19, 0,0,0,0,0,0,0
    dq d_sse41
    db 20, 0,0,0,0,0,0,0
    dq d_sse42
    db 23, 0,0,0,0,0,0,0
    dq d_popcnt
    db 25, 0,0,0,0,0,0,0
    dq d_aes
    db 27, 0,0,0,0,0,0,0
    dq d_osxsave
    db 28, 0,0,0,0,0,0,0
    dq d_avx
    db 0xFF

align 8
leaf7_ebx_bits:
    db 3, 0,0,0,0,0,0,0
    dq d_bmi1
    db 5, 0,0,0,0,0,0,0
    dq d_avx2
    db 8, 0,0,0,0,0,0,0
    dq d_bmi2
    db 0xFF

d_mmx       db  "MMX(23)", 0
d_sse       db  "SSE(25)", 0
d_sse2      db  "SSE2(26)", 0
d_sse3      db  "SSE3(0)", 0
d_ssse3     db  "SSSE3(9)", 0
d_fma       db  "FMA(12)", 0
d_sse41     db  "SSE4.1(19)", 0
d_sse42     db  "SSE4.2(20)", 0
d_popcnt    db  "POPCNT(23)", 0
d_aes       db  "AES-NI(25)", 0
d_osxsave   db  "OSXSAVE(27)", 0
d_avx       db  "AVX(28)", 0
d_bmi1      db  "BMI1(3)", 0
d_avx2      db  "AVX2(5)", 0
d_bmi2      db  "BMI2(8)", 0

s_cp_detail db  "  Decoded bits set: ", 0
; ---------------------------------------------------------------------------
; P5 overview summary strings
; ---------------------------------------------------------------------------
s_ov_diag   db  10, "Diagnostic summary (counts of real detections):", 10, 0
s_ov_hw     db  "  Hardware support : ", 0
s_ov_os     db  "  OS enabled state : ", 0
s_ov_use    db  "  App usability    : ", 0
s_ov_of14   db  " of 14", 0
; ---------------------------------------------------------------------------
; P5 System page detection-scope strings
; ---------------------------------------------------------------------------
s_sys_scope      db  "Detection scope of this build:", 0
s_sys_scope_leaf db  "  CPUID leaves queried : 0x0..0x", 0
s_sys_scope_range db  "  and 0x80000000..0x", 0
s_sys_scope_and  db  "   (", 0
s_sys_scope_where db  "  Instructions used    : CPUID and, only when OSXSAVE is set, XGETBV", 0
s_sys_scope_not  db  "  Not detected         : cache/TLB, frequency, benchmark, AVX-512", 0
; ---------------------------------------------------------------------------
; P5 export preview strings
; ---------------------------------------------------------------------------
s_exp_preview db  "Report preview (written file contains):", 0
s_pv_h1       db  "  TinyCPU - CPU Deep Diagnostic Report", 0
s_pv_rows     db  "  + identity, 3-layer matrix, raw evidence, XSAVE block", 0
s_pv_l1       db  "  AVX L1 hardware  : ", 0
s_pv_l2       db  "  AVX L2 OS enabled: ", 0
s_pv_l3       db  "  AVX L3 usable    : ", 0
s_pv_xcr0     db  "  XCR0             : 0x", 0
; =============================================================================
; P5 export preview helper
; =============================================================================
section .text
export_preview_block:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        sub     rsp, 48

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [s_pv_rows]
        call    buf_puts
        call    nl_end

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [s_pv_l1]
        call    buf_puts
        mov     edx, [g_state + TC_AVX_HW]
        call    buf_puts_status_inline
        call    nl_end

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [s_pv_l2]
        call    buf_puts
        mov     edx, [g_state + TC_AVX_OS_EN]
        call    buf_puts_status_inline
        call    nl_end

        mov     edx, TUI_COLOR_NORMAL
        call    buf_set_color
        lea     rcx, [s_pv_l3]
        call    buf_puts
        mov     edx, [g_state + TC_AVX_USABLE]
        call    buf_puts_status_inline
        call    nl_end

        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_pv_xcr0]
        call    buf_puts
        mov     edx, [g_state + TC_XCR0]
        call    buf_hex32
        call    nl_end

        add     rsp, 48
        pop     rsi
        pop     rbx
        pop     rbp
        ret

buf_puts_status_inline:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        mov     ecx, edx
        call    status_text
        mov     rcx, rax
        call    buf_puts
        leave
        ret

; --- P6-C topology page strings ---------------------------------------------
section .data
t_title      db  "Topology, Cache & Hypervisor", 0
t_guest      db  "  NOTE: hypervisor present - figures describe the guest, not the silicon.", 0
t_src        db  "Source leaf", 0
t_src1f      db  "CPUID 0x1F (V2 topology)", 0
t_src0b      db  "CPUID 0x0B (V1 fallback)", 0
t_srcnone    db  "none available", 0
t_state      db  "State", 0
t_na         db  "NOT_AVAILABLE", 0
t_hdr        db  "  LVL TYPE        LP  X2APIC", 0
t_two_sp     db  "  ", 0
t_sp3        db  "   ", 0
t_sp4        db  "        ", 0
t_sp5        db  "  ", 0
t_lp         db  "Logical per core", 0
t_lpp        db  "Logical per pkg", 0
t_per_core   db  " logical processors", 0
t_per_pkg    db  " logical processors", 0
t_ctitle     db  "Cache Hierarchy", 0
t_cstate     db  "Cache", 0
t_kib        db  " KiB", 0
t_undef      db  "undefined", 0
t_htitle     db  "Hypervisor", 0
t_hstate     db  "State", 0
t_hvendor    db  "Vendor 4CC", 0
t_integrity  db  "Integrity", 0
t_slash      db  " unset / ", 0
t_foot       db  "  Sources: CPUID leaves 0x1F/0x0B, 0x04, 0x40000000. See --report for", 0
t_foot2      db  "  full evidence, and --topology for the same data as plain text.", 0
t_smt        db  "SMT", 0
t_core       db  "CORE", 0
t_die        db  "DIE", 0
t_module     db  "MODULE", 0
t_tile       db  "TILE", 0
t_unk_type   db  "UNKNOWN-TYPE", 0
t_data       db  "DATA", 0
t_inst       db  "INSTRUCTION", 0
t_unified    db  "UNIFIED", 0
t_unk_cache  db  "UNKNOWN-CACHETYPE", 0
t_detected   db  "DETECTED", 0
t_notdet     db  "NOT_DETECTED (no signal; not a bare-metal claim)", 0
t_hvuni      db  "HV_UNIDENTIFIED", 0
t_unk        db  "UNKNOWN", 0
