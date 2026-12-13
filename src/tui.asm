; =============================================================================
; TinyCPU - tui.asm
; -----------------------------------------------------------------------------
; Shared TUI core: drawing primitives, output buffer, key dispatch and the
; event loop. Platform-neutral - contains NO syscall and NO WinAPI call.
;
; All terminal interaction goes through the contract declared in tui.inc:
;   terr_init / terr_restore / terr_size / terr_read_key / terr_available
;   terr_write / terr_flush / terr_export
;
; Frame strategy: each frame is built into one contiguous byte buffer and
; emitted with a single terr_write call. That keeps flicker low and turns a
; mid-frame failure into one failed write rather than a half-drawn screen.
;
; Internal calls use the Microsoft x64 register convention (RCX/RDX/R8/R9),
; matching the shared report formatter, so both platforms agree.
; =============================================================================

bits 64
default rel

%include "shared.inc"
%include "tui.inc"

extern g_state
extern g_tui_state
extern g_cpuid_rows
extern tc_cx_enumerate
extern g_cx_row_count
extern tc_cpuid
extern tc_cpu_query_max_leaves
extern tc_cpu_read_vendor
extern tc_cpu_read_brand
extern tc_cpu_decode_fms
extern tc_features_detect
extern tc_tui_page_overview
extern tc_tui_page_features
extern tc_tui_page_cpuid
extern tc_tui_page_cpuid_ensure
extern tc_tui_page_system
extern tc_tui_page_topology
extern tc_tui_page_export
extern tc_tui_page_help
extern tc_tui_page_export_action

; --- terminal contract (each platform provides these) -----------------------
extern terr_init
extern terr_restore
extern terr_size
extern terr_read_key
extern terr_write
extern terr_flush

global tc_tui_run
global tc_tui_emit
global tc_out_buf
global tc_out_len
global tc_out_col
global tc_out_scol
global tc_out_scol_set
global tc_out_set_sel
global tc_out_set_page
global tc_out_set_screen
global buf_puts
global buf_putc
global buf_uint
global buf_hex32
global buf_hex8
global buf_puts_width
global buf_pad_to
global buf_fill
global buf_set_color
global s_len
global emit_tabbar
global emit_rule
global emit_status_area
global set_status
global clear_status

; =============================================================================
section .bss
alignb 16
obuf:           resb 65536

obuf_len:       resd 1
col:            resd 1
lines:          resd 1        ; LF count emitted this frame (scroll clamp)
max_lines:      resd 1        ; allowed lines this frame (window height)
cur_fg:         resd 1
scr_rows:       resd 1
scr_cols:       resd 1
sel_idx:        resd 1
page_id:        resd 1
tsize:          resb 16
leaf_scratch:   resb 16

section .text

; =============================================================================
; ACCESSORS used by the page modules
; =============================================================================
tc_out_buf:
        lea     rax, [obuf]
        ret
tc_out_len:
        mov     eax, [obuf_len]
        ret
tc_out_col:
        mov     eax, [col]
        ret
tc_out_scol:
        mov     eax, [scr_cols]
        ret
tc_out_scol_set:
        mov     [scr_cols], ecx
        ret
tc_out_set_sel:
        mov     [sel_idx], ecx
        ret
tc_out_set_page:
        mov     [page_id], ecx
        ret
tc_out_set_screen:
        mov     [scr_rows], ecx
        mov     [scr_cols], edx
        ret

; =============================================================================
; BUFFER PRIMITIVES
; =============================================================================

buf_begin:
        mov     dword [obuf_len], 0
        mov     dword [col], 0
        mov     dword [cur_fg], -1
        mov     dword [lines], 0
        ret

; -----------------------------------------------------------------------------
; buf_putc : append one byte (CL)
;
; Also maintains the logical output column: emitting LF resets it to 0, every
; other byte advances it by one. buf_pad_to depends on this, so a newline must
; always go through here.
; -----------------------------------------------------------------------------
buf_putc:
%ifndef TC_NO_CLAMP
        ; Scroll clamp: once a frame has emitted max_lines newlines, further
        ; plain text is dropped so the console cannot scroll. Any ESC
        ; (absolute cursor placement, e.g. the pinned footer) re-opens the
        ; gate, because such writes address an existing row rather than
        ; advancing to a new one.
        cmp     cl, 27
        je      .esc
        mov     edx, [max_lines]
        test    edx, edx
        jz      .ok                     ; clamp disabled
        mov     edx, [lines]
        cmp     edx, [max_lines]
        jae     .full
        jmp     .ok
.esc:
        mov     dword [lines], 0        ; absolute addressing: reopen
.ok:
%endif
        mov     eax, [obuf_len]
        cmp     eax, 65000
        jae     .full
        lea     rdx, [obuf]
        mov     [rdx + rax], cl
        inc     eax
        mov     [obuf_len], eax
        cmp     cl, 10
        je      .newline
        inc     dword [col]
        ret
.newline:
        mov     dword [col], 0
        inc     dword [lines]
.full:
        ret

; -----------------------------------------------------------------------------
; buf_puts : append NUL-terminated string (RCX = ptr). Preserves RBX/RBP/RSI/RDI.
; -----------------------------------------------------------------------------
buf_puts:
        push    rbp
        mov     rbp, rsp
        push    rsi
        sub     rsp, 40
        mov     rsi, rcx
.loop:
        movzx   ecx, byte [rsi]
        test    cl, cl
        jz      .done
        call    buf_putc
        inc     rsi
        jmp     .loop
.done:
        add     rsp, 40
        pop     rsi
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; buf_uint : append unsigned decimal (EDX = value)
; -----------------------------------------------------------------------------
buf_uint:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     eax, edx
        lea     rsi, [rbp-32]           ; 16-byte digit scratch (descending)
        xor     ecx, ecx
        mov     ebx, 10
        test    eax, eax
        jnz     .div
        mov     ecx, '0'
        call    buf_putc
        jmp     .ret
.div:
        xor     edx, edx
        div     ebx                     ; EAX=quot EDX=rem
        add     dl, '0'
        mov     [rsi + rcx], dl
        inc     ecx
        test    eax, eax
        jnz     .div
        mov     ebx, ecx                ; EBX = digit count
.emit:
        dec     ebx
        movzx   ecx, byte [rsi + rbx]
        call    buf_putc
        test    ebx, ebx
        jnz     .emit
.ret:
        add     rsp, 40
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; buf_hexn : append EBX hex digits of EDX (internal helper)
; -----------------------------------------------------------------------------
buf_hexn:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        sub     rsp, 48
        mov     [rbp-64], edx            ; value
        xor     esi, esi                ; index
.l:
        cmp     esi, ebx
        jae     .done
        ; shift = (ebx-1-esi)*4
        mov     ecx, ebx
        dec     ecx
        sub     ecx, esi
        shl     ecx, 2
        mov     eax, [rbp-64]
        shr     eax, cl
        and     eax, 0x0F
        lea     rdx, [hexdigits]
        movzx   ecx, byte [rdx + rax]
        call    buf_putc
        inc     esi
        jmp     .l
.done:
        add     rsp, 48
        pop     rsi
        pop     rbx
        pop     rbp
        ret

buf_hex32:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        mov     ebx, 8
        call    buf_hexn
        leave
        ret

buf_hex8:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        mov     ebx, 2
        call    buf_hexn
        leave
        ret

; -----------------------------------------------------------------------------
; s_len : EAX = length of NUL-terminated string (RCX = ptr)
; -----------------------------------------------------------------------------
s_len:
        xor     eax, eax
.l:
        cmp     byte [rcx + rax], 0
        je      .d
        inc     eax
        jmp     .l
.d:
        ret

; -----------------------------------------------------------------------------
; buf_pad_to : emit spaces until column == EDX (no-op if already past)
; -----------------------------------------------------------------------------
buf_pad_to:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 40
        mov     ebx, edx
.l:
        mov     eax, [col]
        cmp     eax, ebx
        jae     .done
        mov     ecx, ' '
        call    buf_putc
        jmp     .l
.done:
        add     rsp, 40
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; buf_fill : append EDX copies of char CL
; -----------------------------------------------------------------------------
buf_fill:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        sub     rsp, 40
        mov     ebx, edx
        movzx   esi, cl
.l:
        test    ebx, ebx
        jz      .done
        mov     ecx, esi
        call    buf_putc
        dec     ebx
        jmp     .l
.done:
        add     rsp, 40
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; buf_puts_width : emit string (RCX) padded with spaces or truncated to EDX
; -----------------------------------------------------------------------------
buf_puts_width:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 40
        mov     rsi, rcx
        mov     ebx, edx                ; width
        xor     edi, edi                ; written
.w:
        cmp     edi, ebx
        jae     .done
        movzx   ecx, byte [rsi + rdi]
        test    cl, cl
        jz      .pad
        call    buf_putc
        inc     edi
        jmp     .w
.pad:
        mov     ecx, ' '
        call    buf_putc
        inc     edi
        jmp     .w                      ; re-check the width bound (NOT .pad:
                                        ; that would loop forever)
.done:
        add     rsp, 40
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; buf_set_color : emit SGR for palette EDX only when it differs from current
; -----------------------------------------------------------------------------
buf_set_color:
        cmp     edx, [cur_fg]
        je      .same
        cmp     edx, 0
        jl      .same
        mov     [cur_fg], edx
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        lea     rax, [color_sgr]
        mov     ecx, edx
        mov     rcx, [rax + rcx*8]
        call    buf_puts
        leave
        ret
.same:
        ret

; =============================================================================
; FRAME EMISSION
; =============================================================================
tc_tui_emit:

        mov     ecx, [obuf_len]
        test    ecx, ecx
        jz      .ret
        sub     rsp, 40
        lea     rcx, [obuf]
        mov     edx, [obuf_len]
        call    terr_write
        call    terr_flush
        add     rsp, 40
.ret:
        ret

; =============================================================================
; SHARED LAYOUT PIECES
; =============================================================================

; -----------------------------------------------------------------------------
; emit_tabbar : the sticky five-page title bar
; -----------------------------------------------------------------------------
emit_tabbar:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 40

        lea     rcx, [s_reset]
        call    buf_puts
        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_top]
        call    buf_puts

        xor     ebx, ebx
.tl:
        cmp     ebx, TUI_PAGE_COUNT
        jae     .tdone
        mov     eax, [page_id]
        cmp     eax, ebx
        jne     .off
        mov     edx, TUI_COLOR_SELECTED
        call    buf_set_color
        lea     rcx, [s_tab_on]
        call    buf_puts
        jmp     .name
.off:
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_tab_off]
        call    buf_puts
.name:
        lea     rax, [page_names]
        mov     rcx, [rax + rbx*8]
        call    buf_puts
        ; echo the shortcut number so the 1-5 mapping is discoverable
        lea     rax, [page_digits]
        movzx   ecx, byte [rax + rbx]
        call    buf_putc
        mov     edx, TUI_COLOR_ACCENT
        call    buf_set_color
        lea     rcx, [s_tab_gap]
        call    buf_puts
        inc     ebx
        jmp     .tl
.tdone:
        lea     rcx, [s_reset_nl]
        call    buf_puts
        mov     dword [cur_fg], -1
        add     rsp, 40
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; emit_rule : horizontal separator of width ECX using '-'
; -----------------------------------------------------------------------------
emit_rule:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 40
        mov     edx, ecx
        mov     ecx, '-'
        call    buf_fill
        lea     rcx, [s_nl]
        call    buf_puts
        leave
        ret

; -----------------------------------------------------------------------------
; emit_status_area : pinned footer (transient status + key hints)
; SC relies on absolute cursor addressing so the footer sits at the bottom
; regardless of how tall the body ended up.
; -----------------------------------------------------------------------------
emit_status_area:
        push    rbp
        mov     rbp, rsp
        push    rbx
        sub     rsp, 40

        ; row = max(1, scr_rows - 1)
        mov     eax, [scr_rows]
        dec     eax
        jns     .rok
        mov     eax, 1
.rok:
        mov     ebx, eax
        lea     rcx, [s_reset]
        call    buf_puts
        lea     rcx, [s_cup]
        call    buf_puts
        mov     edx, ebx
        call    buf_uint
        lea     rcx, [s_cup_row_end]
        call    buf_puts
        mov     dword [col], 0

        mov     eax, [g_tui_state + TUI_STATUS_KIND]
        test    eax, eax
        jz      .hints
        mov     edx, TUI_COLOR_OK
        cmp     eax, 2
        jne     .msg
        mov     edx, TUI_COLOR_ERR
.msg:
        call    buf_set_color
        lea     rcx, [g_tui_state + TUI_STATUS_MSG]
        call    buf_puts
        jmp     .eol
.hints:
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_hints]
        call    buf_puts
.eol:
        lea     rcx, [s_eol]
        call    buf_puts
        mov     dword [cur_fg], -1
        add     rsp, 40
        pop     rbx
        pop     rbp
        ret

; -----------------------------------------------------------------------------
; emit_small_warning : shown when the terminal is below TUI_MIN_COLS x ROWS
; -----------------------------------------------------------------------------
emit_small_warning:
        sub     rsp, 40
        mov     edx, TUI_COLOR_ERR
        call    buf_set_color
        lea     rcx, [s_tiny1]
        call    buf_puts
        mov     edx, [scr_cols]
        call    buf_uint
        lea     rcx, [s_xtimes]
        call    buf_puts
        mov     edx, [scr_rows]
        call    buf_uint
        lea     rcx, [s_tiny2]
        call    buf_puts
        lea     rcx, [s_nl]
        call    buf_puts
        mov     edx, TUI_COLOR_DIM
        call    buf_set_color
        lea     rcx, [s_tiny3]
        call    buf_puts
        lea     rcx, [s_nl]
        call    buf_puts
        add     rsp, 40
        ret

; =============================================================================
; STATUS MESSAGE
; -----------------------------------------------------------------------------
; set_status : RCX = message, EDX = kind (1 info, 2 error)
; -----------------------------------------------------------------------------
set_status:
        push    rbp
        mov     rbp, rsp
        push    rsi
        push    rdi
        sub     rsp, 40
        mov     rsi, rcx
        mov     [g_tui_state + TUI_STATUS_KIND], edx
        lea     rdi, [g_tui_state + TUI_STATUS_MSG]
        mov     ecx, 95
.z:
        mov     byte [rdi], 0
        inc     rdi
        dec     ecx
        jnz     .z
        lea     rdi, [g_tui_state + TUI_STATUS_MSG]
        mov     ecx, 94
.cp:
        movzx   eax, byte [rsi]
        test    al, al
        jz      .done
        mov     [rdi], al
        inc     rsi
        inc     rdi
        dec     ecx
        jnz     .cp
.done:
        add     rsp, 40
        pop     rdi
        pop     rsi
        pop     rbp
        ret

clear_status:
        mov     dword [g_tui_state + TUI_STATUS_KIND], 0
        mov     byte [g_tui_state + TUI_STATUS_MSG], 0
        ret

; =============================================================================
; CPUID ROW ENUMERATION (safe: only leaves the CPU reports as existing)
; =============================================================================

; -----------------------------------------------------------------------------
; -----------------------------------------------------------------------------
; enum_cpuid_rows : keep the TUI's CPUID table in sync with the deep Explorer.
;
; P5 replaces the previous ad-hoc enumerator (which read leaves without a
; declared-maximum check and stored the wrong registers) with the single safe
; enumerator in cpuid_explore.asm. That enumerator:
;   * never queries a leaf past the declared maximum basic/extended leaf,
;   * records leaf/subleaf/EAX/EBX/ECX/EDX plus flags per row,
;   * is bounded by CX_MAX_ROWS.
; The TUI table and the Explorer table are the same storage, so there is exactly
; one implementation of enumeration in the product.
; -----------------------------------------------------------------------------
enum_cpuid_rows:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 32
        call    tc_cx_enumerate
        mov     eax, [g_cx_row_count]
        mov     [g_tui_state + TUI_CPUID_ROWS], eax
        leave
        ret

; =============================================================================
; EVENT LOOP SUPPORT
; =============================================================================

; -----------------------------------------------------------------------------
; sel_slot : RBX = pointer to the current page's selection counter
; -----------------------------------------------------------------------------
sel_slot:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        lea     rbx, [g_tui_state + TUI_SEL_OV]
        cmp     eax, TUI_PAGE_OVERVIEW
        je      .ret
        lea     rbx, [g_tui_state + TUI_SEL_FEAT]
        cmp     eax, TUI_PAGE_FEATURES
        je      .ret
        lea     rbx, [g_tui_state + TUI_SEL_CPUID]
        cmp     eax, TUI_PAGE_CPUID
        je      .ret
        lea     rbx, [g_tui_state + TUI_SEL_SYS]
        cmp     eax, TUI_PAGE_SYSTEM
        je      .ret
        lea     rbx, [g_tui_state + TUI_SEL_EXPORT]
.ret:
        ret

; -----------------------------------------------------------------------------
; item_count : EAX = selectable item count for the active page
; -----------------------------------------------------------------------------
item_count:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        cmp     eax, TUI_PAGE_OVERVIEW
        je      .ov
        cmp     eax, TUI_PAGE_FEATURES
        je      .ft
        cmp     eax, TUI_PAGE_CPUID
        je      .cx
        cmp     eax, TUI_PAGE_SYSTEM
        je      .sy
        mov     eax, TUI_EXPORT_ITEMS
        ret
.ov:
        mov     eax, TUI_OV_ITEMS
        ret
.ft:
        mov     eax, TUI_FEAT_ITEMS
        ret
.sy:
        mov     eax, TUI_SYS_ITEMS
        ret
.cx:
        mov     eax, [g_tui_state + TUI_CPUID_ROWS]
        test    eax, eax
        jnz     .cxr
        mov     eax, 1
.cxr:
        ret

; -----------------------------------------------------------------------------
; draw_current : render the active page into the buffer and emit the frame
; -----------------------------------------------------------------------------
draw_current:
        push    rbp
        mov     rbp, rsp
        sub     rsp, 48



        inc     dword [g_tui_state + TUI_TICKS]
        call    buf_begin

        ; Re-read terminal size every frame => automatic resize handling.
        lea     rcx, [tsize]
        call    terr_size
        mov     eax, [tsize + TERM_ROWS]
        test    eax, eax
        jnz     .r_ok
        mov     eax, 24
.r_ok:
        mov     [scr_rows], eax
        mov     [g_tui_state + TUI_ROWS], eax
        mov     eax, [tsize + TERM_COLS]
        test    eax, eax
        jnz     .c_ok
        mov     eax, 80
.c_ok:
        mov     [scr_cols], eax
        mov     [g_tui_state + TUI_COLS], eax

        ; hard guard: clamp absurd sizes so arithmetic can never go negative
        cmp     dword [scr_rows], 1
        jae     .r_pos
        mov     dword [scr_rows], 1
.r_pos:
        cmp     dword [scr_cols], 1
        jae     .c_pos
        mov     dword [scr_cols], 1
.c_pos:

        ; Clamp page body output to the window height so a full-screen frame can
        ; never advance past the last row and scroll the console.
        mov     eax, [scr_rows]
        mov     [max_lines], eax

        lea     rcx, [s_clear]
        call    buf_puts

        cmp     dword [scr_cols], TUI_MIN_COLS
        jb      .tiny
        cmp     dword [scr_rows], TUI_MIN_ROWS
        jb      .tiny
        mov     dword [g_tui_state + TUI_TINY_WARN], 0
        jmp     .page

.tiny:
        mov     dword [g_tui_state + TUI_TINY_WARN], 1
        call    emit_small_warning
        jmp     .emit

.page:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        mov     [page_id], eax
        cmp     eax, TUI_PAGE_HELP
        je      .phelp
        cmp     eax, TUI_PAGE_FEATURES
        je      .p1
        cmp     eax, TUI_PAGE_CPUID
        je      .p2
        cmp     eax, TUI_PAGE_SYSTEM
        je      .p3
        cmp     eax, TUI_PAGE_TOPOLOGY
        je      .ptopo
        cmp     eax, TUI_PAGE_EXPORT
        je      .p4
        call    tc_tui_page_overview
        jmp     .emit
.p1:
        call    tc_tui_page_features
        jmp     .emit
.p2:
        call    tc_tui_page_cpuid
        jmp     .emit
.p3:
        call    tc_tui_page_system
        jmp     .emit
.ptopo:
        call    tc_tui_page_topology
        jmp     .emit
.p4:
        call    tc_tui_page_export
        jmp     .emit
.phelp:
        call    tc_tui_page_help
        jmp     .emit

.emit:
        lea     rcx, [s_reset]
        call    buf_puts
        call    tc_tui_emit
        leave
        ret

; =============================================================================
; tc_tui_run : interactive event loop
;   EAX = 0 clean quit, 1 terminal unavailable
; =============================================================================
tc_tui_run:
        push    rbp
        mov     rbp, rsp
        push    rbx
        push    rsi
        push    rdi
        sub     rsp, 64

        mov     dword [g_tui_state + TUI_CUR_PAGE], TUI_PAGE_OVERVIEW
        mov     dword [g_tui_state + TUI_PREV_PAGE], TUI_PAGE_OVERVIEW
        mov     dword [g_tui_state + TUI_RUNNING], 1
        mov     dword [g_tui_state + TUI_STATUS_KIND], 0
        mov     byte  [g_tui_state + TUI_STATUS_MSG], 0

        call    terr_init
        test    eax, eax
        jz      .init_ok
        mov     eax, 1                  ; terminal unusable; nothing changed
        jmp     .ret
.init_ok:

        call    enum_cpuid_rows

.loop:
        cmp     dword [g_tui_state + TUI_RUNNING], 0
        je      .quit


        call    draw_current

        call    terr_read_key
        mov     ebx, eax


        cmp     ebx, TUI_KEY_ERROR
        je      .quit                   ; input device failed -> clean exit
        cmp     ebx, TUI_KEY_NONE
        je      .loop
        cmp     ebx, TUI_KEY_OTHER
        je      .loop                   ; unsupported key ignored, never fatal

        call    clear_status

        cmp     ebx, TUI_KEY_Q
        je      .quit
        cmp     ebx, TUI_KEY_ESC
        je      .esc
        cmp     ebx, TUI_KEY_F1
        je      .help
        cmp     ebx, TUI_KEY_1
        jb      .nav
        cmp     ebx, TUI_KEY_6
        ja      .nav
        mov     eax, ebx
        sub     eax, TUI_KEY_1
        mov     [g_tui_state + TUI_CUR_PAGE], eax
        jmp     .loop

.nav:
        cmp     ebx, TUI_KEY_UP
        je      .up
        cmp     ebx, TUI_KEY_DOWN
        je      .down
        cmp     ebx, TUI_KEY_LEFT
        je      .left
        cmp     ebx, TUI_KEY_RIGHT
        je      .right
        cmp     ebx, TUI_KEY_TAB
        je      .right
        cmp     ebx, TUI_KEY_BACKTAB
        je      .left
        cmp     ebx, TUI_KEY_ENTER
        je      .enter
        cmp     ebx, TUI_KEY_R
        je      .redetect
        jmp     .loop

.esc:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        cmp     eax, TUI_PAGE_HELP
        jne     .esc_page
        mov     eax, [g_tui_state + TUI_PREV_PAGE]
        mov     [g_tui_state + TUI_CUR_PAGE], eax
        jmp     .loop
.esc_page:
        cmp     eax, TUI_PAGE_OVERVIEW
        je      .loop
        mov     dword [g_tui_state + TUI_CUR_PAGE], TUI_PAGE_OVERVIEW
        jmp     .loop

.help:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        cmp     eax, TUI_PAGE_HELP
        je      .loop
        mov     [g_tui_state + TUI_PREV_PAGE], eax
        mov     dword [g_tui_state + TUI_CUR_PAGE], TUI_PAGE_HELP
        jmp     .loop

.up:
        call    sel_slot
        mov     eax, [rbx]
        test    eax, eax
        jz      .loop
        dec     eax
        mov     [rbx], eax
        jmp     .after_move

.down:
        call    sel_slot
        mov     edx, [rbx]
        inc     edx
        mov     esi, edx                ; %esi = candidate
        call    item_count
        cmp     esi, eax
        jae     .loop
        mov     [rbx], esi
        jmp     .after_move

.after_move:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        cmp     eax, TUI_PAGE_CPUID
        jne     .loop
        call    tc_tui_page_cpuid_ensure
        jmp     .loop

.left:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        cmp     eax, TUI_PAGE_HELP
        je      .esc
        test    eax, eax
        jz      .wrap_last
        dec     eax
        mov     [g_tui_state + TUI_CUR_PAGE], eax
        jmp     .loop
.wrap_last:
        mov     dword [g_tui_state + TUI_CUR_PAGE], TUI_PAGE_COUNT - 1
        jmp     .loop

.right:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        cmp     eax, TUI_PAGE_HELP
        je      .esc
        inc     eax
        cmp     eax, TUI_PAGE_COUNT
        jb      .right_ok
        xor     eax, eax
.right_ok:
        mov     [g_tui_state + TUI_CUR_PAGE], eax
        jmp     .loop

.enter:
        mov     eax, [g_tui_state + TUI_CUR_PAGE]
        cmp     eax, TUI_PAGE_EXPORT
        je      .do_export
        jmp     .help

.do_export:
        call    tc_tui_page_export_action
        jmp     .loop

.redetect:
        ; Re-run the SAME detection pipeline used by the CLI.
        call    tc_cpu_query_max_leaves
        call    tc_cpu_read_vendor
        call    tc_cpu_read_brand
        call    tc_cpu_decode_fms
        call    tc_features_detect
        call    enum_cpuid_rows
        lea     rcx, [s_redetected]
        mov     edx, 1
        call    set_status
        jmp     .loop

.quit:
        mov     dword [g_tui_state + TUI_RUNNING], 0
        call    terr_restore
        xor     eax, eax
.ret:
        add     rsp, 64
        pop     rdi
        pop     rsi
        pop     rbx
        pop     rbp
        ret

; =============================================================================
section .data
hexdigits   db  "0123456789abcdef"

s_clear     db  27, "[H", 27, "[2J", 27, "[?25l", 0
s_reset     db  27, "[0m", 0
s_reset_nl  db  27, "[0m", 10, 0
s_nl        db  10, 0
s_eol       db  27, "[K", 0
s_top       db  27, "[1;36m", 27, "[1;1H", 0
s_tab_on    db  27, "[1;44;97m ", 0
s_tab_off   db  27, "[30;40m ", 0
s_tab_gap   db  " ", 0
s_cup       db  27, "[", 0
s_cup_row_end db ";1H", 0

s_hints     db  "Up/Down  Left/Right page  1-6 jump  Tab  Enter  R redetect  F1 help  Esc back  Q quit", 0
s_tiny1     db  "Terminal too small: ", 0
s_xtimes    db  "x", 0
s_tiny2     db  "  - need at least 60x16", 0
s_tiny3     db  "Enlarge the window to use the interactive console. Press Q to quit.", 0
s_redetected db "Re-detected CPU information.", 0

color_sgr:
    dq  s_c_normal
    dq  s_c_accent
    dq  s_c_ok
    dq  s_c_warn
    dq  s_c_err
    dq  s_c_dim
    dq  s_c_sel

s_c_normal  db  27, "[0m", 0
s_c_accent  db  27, "[1;36m", 0
s_c_ok      db  27, "[32m", 0
s_c_warn    db  27, "[33m", 0
s_c_err     db  27, "[1;31m", 0
s_c_dim     db  27, "[90m", 0
s_c_sel     db  27, "[1;30;46m", 0

page_names:
    dq  pn_overview
    dq  pn_features
    dq  pn_cpuid
    dq  pn_system
        dq  pn_topology
    dq  pn_export

page_digits:
        db  '1','2','3','4','5','6'

pn_overview db  "Overview", 0
pn_features db  "Features", 0
pn_cpuid    db  "CPUID", 0
pn_system   db  "System", 0
    pn_topology db  "Topology", 0
pn_export   db  "Export", 0
