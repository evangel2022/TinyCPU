; =============================================================================
; TinyCPU - topo_inject_stub.asm   ***TEST INPUT ONLY***
; -----------------------------------------------------------------------------
; This file is NOT part of the product. It exists so a test build can feed the
; CPUID test double (topo_inject.asm) a fixed, human-readable CPUID table.
;
; tests/p6b_inject.ps1 rewrites the two strings below, assembles this file, and
; links it alongside topo_inject.asm in place of topo_cpuid.asm. The resulting
; executable is a TEST BUILD and is written only to build\p6b\inj\.
;
; The shipped release binary links topo_cpuid.asm and never this file, which
; tests/p6b_topology.ps1 verifies by searching the release binary for the
; TSTUB_MARKER string this file defines.
;
; TABLE SYNTAX  (entries separated by ';')
;   max=<n>                    -> TC_MAX_BASIC
;   1f=<0|1>  1fN=<a,b,c,d>    -> leaf 0x1F presence / subleaf N registers
;   0b=<0|1>  0bN=<a,b,c,d>    -> leaf 0x0B
;   04=<0|1>  04N=<a,b,c,d>    -> leaf 0x04
;   1=<0|1>   ecx=<n>          -> leaf 1 presence / ECX value (bit31 = hv)
;   40=<0|1>  40r=<a,b,c,d>    -> leaf 0x40000000
; =============================================================================

bits 64

global TSTUB_MARKER
global tstub_table

section .data
TSTUB_MARKER: db "TSTUB_MARKER", 0

; --- REWRITTEN BY THE TEST SCRIPT -------------------------------------------
tstub_table:  db "max=0x20;1f=1;1f0=1,2,0x100,0x10;1f1=7,20,0x204,0x10;1f2=0,0,0,0", 0
; ----------------------------------------------------------------------------
