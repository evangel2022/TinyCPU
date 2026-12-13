; =============================================================================
; TinyCPU - tui.inc
; -----------------------------------------------------------------------------
; Shared TUI definitions: layout geometry, palette indices, page ids, the
; platform terminal contract, and TUI-specific state offsets layered on top of
; the detection state in shared.inc.
;
; ARCHITECTURE (as required by the P4 taskbook)
;
;     TUI Presentation Layer   tui.asm, tui_pages.asm   (platform-neutral)
;              |
;              v
;     Shared CPU Detection Core  cpuid.asm, cpu_info.asm, features.asm
;              |
;              v
;     Platform Backend          win_term.asm / linux_term.asm
;
; The presentation layer never issues a syscall or WinAPI call. It talks only
; through the terminal contract declared at the bottom of this file, which each
; platform implements exactly once. Consequently:
;   * no platform code enters the detection core;
;   * the same TUI code renders identically on both platforms.
; =============================================================================

; -----------------------------------------------------------------------------
; Pages
; -----------------------------------------------------------------------------
%define TUI_PAGE_OVERVIEW    0
%define TUI_PAGE_FEATURES    1
%define TUI_PAGE_CPUID       2
%define TUI_PAGE_SYSTEM      3
%define TUI_PAGE_TOPOLOGY   4       ; P6-C topology / cache / hypervisor page
%define TUI_PAGE_EXPORT     5
%define TUI_PAGE_COUNT        6

%define TUI_PAGE_HELP         6       ; pseudo-page for the help overlay
%define TUI_PAGE_QUIT        -1

; Per-page item counts used for UP/DOWN selection.
; Overview: 8 fields; Features: 14 features; CPUID: variable (leaf rows);
; System: 7 fields; Export: 2 actions.
%define TUI_OV_ITEMS         8
%define TUI_FEAT_ITEMS       14
%define TUI_SYS_ITEMS        7
%define TUI_EXPORT_ITEMS     2

; -----------------------------------------------------------------------------
; Status tokens reused from shared.inc (ST_SUPPORTED etc.) drive colour.
; -----------------------------------------------------------------------------
%define TUI_COLOR_NORMAL     0
%define TUI_COLOR_ACCENT     1
%define TUI_COLOR_OK         2
%define TUI_COLOR_WARN       3
%define TUI_COLOR_ERR        4
%define TUI_COLOR_DIM        5
%define TUI_COLOR_SELECTED   6

; -----------------------------------------------------------------------------
; TUI state (separate block, does not touch detection state)
; -----------------------------------------------------------------------------
%define TUI_CUR_PAGE          0       ; dword  active page 0..5 or TUI_PAGE_HELP
%define TUI_PREV_PAGE        4       ; dword  page to return to from help
%define TUI_SEL_OV           8       ; dword  Overview selection
%define TUI_SEL_FEAT         12      ; dword  Features selection
%define TUI_SEL_CPUID        16      ; dword  CPUID selection
%define TUI_SEL_SYS          20      ; dword  System selection
%define TUI_SEL_EXPORT       24      ; dword  Export selection
%define TUI_CPUID_TOP        28      ; dword  first CPUID leaf shown (scroll)
%define TUI_ROWS             32      ; dword  usable body rows
%define TUI_COLS             36      ; dword  terminal columns
%define TUI_MODE             40      ; dword  1=TUI interactive, 0=CLI
%define TUI_RUNNING          44      ; dword  1 while the event loop should run
%define TUI_STATUS_MSG       48      ; 96 bytes, transient footer message
%define TUI_STATUS_KIND      144     ; dword  0 none, 1 info, 2 error
%define TUI_EXPORT_PATH      152     ; 128 bytes, path buffer for Export page
%define TUI_EXPORT_LAST      280     ; 128 bytes, resolved path of last export
%define TUI_EXPORT_STATE     408     ; dword  0 none, 1 ok, 2 failed
%define TUI_TINY_WARN        412     ; dword  1 if terminal too small
%define TUI_CPUID_ROWS       416     ; dword  number of leaf rows enumerated
%define TUI_TICKS            420     ; dword  redraw counter (diagnostics)
%define TUI_OUT_ERR          424     ; dword  1 if a terminal write failed

%define TUI_STATE_SIZE       448

; -----------------------------------------------------------------------------
; CPUID explorer storage: up to 32 leaf rows, 5 dwords each
;   { leaf, subleaf, eax, ebx, ecx, ... } actually 6 dwords per row
; -----------------------------------------------------------------------------
; P5: the Explorer is backed by the deep CPUID table in cpuid_explore.asm.
; Row geometry there is CX_ROW_SIZE (32 bytes) with CX_MAX_ROWS (64) rows, so
; the buffer must match that exactly - the two are the same storage.
%define TUI_CPUID_MAX_ROWS   64
%define TUI_CPUID_ROW_SZ     32      ; leaf, subleaf, eax, ebx, ecx, edx, flags, pad
%define TUI_CPUID_BUF_SIZE   (TUI_CPUID_MAX_ROWS * TUI_CPUID_ROW_SZ)

; Minimum terminal size that can host the layout without clipping.
%define TUI_MIN_COLS         60
%define TUI_MIN_ROWS         16

; =============================================================================
; PLATFORM TERMINAL CONTRACT
; -----------------------------------------------------------------------------
; Every backend implements exactly these entry points. All are called from the
; presentation layer with the Microsoft x64 register convention (the same
; convention the shared report formatter already uses), so the shared code has
; one uniform calling convention on both platforms.
;
;   int  terr_init(void)
;        Prepare the terminal for interactive use. Returns 0 on success,
;        negative on failure (terminal unavailable). Must save any state it
;        changes so terr_restore can undo it.
;
;   void terr_restore(void)
;        Undo everything terr_init changed (termios / console mode / cursor /
;        alternate screen). Idempotent and safe to call twice or before init.
;
;   void terr_size(struct terr_size *out)          ; RDX = out pointer
;        Report current terminal dimensions.
;        struct terr_size { u32 rows; u32 cols; }   (8 bytes)
;
;   int  terr_read_key(void)
;        Block until one key event is available; return a key code.
;        Key codes are TUI_KEY_* below. On read error return TUI_KEY_ERROR.
;        Must handle EINTR by retrying.
;
;   int  terr_available(void)
;        Return 1 if an interactive terminal is attached to both stdin and
;        stdout, 0 otherwise. Used to decide TUI vs CLI mode.
;
;   void terr_write(const char *buf, u32 len)      ; RCX=buf, RDX=len
;        Write raw bytes to the terminal (escape sequences included).
;
;   int  terr_flush(void)  -> returns 0
;
;   int  terr_export(const char *text, u32 len, const char *path) -> 0/err
;        Write `text` to `path` (RDX=path as a NUL-terminated string),
;        creating the file only if it does not already exist. Must never
;        overwrite. Returns 0 on success, or a positive error code:
;           1 = file already exists
;           2 = path invalid / cannot create
;           3 = write failed
; =============================================================================

%define TERM_ROWS            0
%define TERM_COLS            4
%define TERM_SIZE_SZ         8

; --- Key codes --------------------------------------------------------------
%define TUI_KEY_NONE         0
%define TUI_KEY_UP           1
%define TUI_KEY_DOWN         2
%define TUI_KEY_LEFT         3
%define TUI_KEY_RIGHT        4
%define TUI_KEY_ENTER        5
%define TUI_KEY_TAB          6
%define TUI_KEY_ESC          7
%define TUI_KEY_F1           8
%define TUI_KEY_Q            9
%define TUI_KEY_R            10
%define TUI_KEY_1            11
%define TUI_KEY_2            12
%define TUI_KEY_3            13
%define TUI_KEY_4            14
%define TUI_KEY_5            15
%define TUI_KEY_6            16      ; P6-C: sixth page jump (kept contiguous with _1.._5)
%define TUI_KEY_OTHER        17
%define TUI_KEY_ERROR        18
%define TUI_KEY_BACKTAB      19      ; Shift+Tab: previous page

; --- Export return codes ----------------------------------------------------
%define TERM_EXPORT_OK       0
%define TERM_EXPORT_EXISTS   1
%define TERM_EXPORT_BADPATH  2
%define TERM_EXPORT_WRITEFAIL 3
