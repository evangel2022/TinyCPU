#!/usr/bin/env bash
# =============================================================================
# TinyCPU - tests/avx_safety_gate_linux.sh
# -----------------------------------------------------------------------------
# Proves the XGETBV safety gate on the Linux build by fault injection.
#
# WHY THIS EXISTS
#   Reading the source and noting "we test OSXSAVE first" is not evidence.
#   This test builds a SEPARATE variant of the program with
#   -DTC_TEST_FORCE_NO_OSXSAVE, which makes features.asm record OSXSAVE as
#   NOT_SUPPORTED even on a CPU that genuinely supports it. From that point:
#
#     * Correct gate : XGETBV is never executed. The program prints a full
#                      report with AVX OS Enabled = NOT_AVAILABLE and
#                      AVX Usable = NOT_SUPPORTED, and exits 0.
#     * Broken gate  : XGETBV runs anyway and the process dies with #UD
#                      (SIGILL, exit 132).
#
#   In addition the emitted machine code is disassembled with objdump to prove
#   that the single XGETBV instruction is reachable only through the
#   OSXSAVE-checked branch.
#
# The fault-injected binary NEVER overwrites the release artifact.
#
# Usage:  bash tests/avx_safety_gate_linux.sh
# Exit :  0 = gate proven, 1 = gate not proven
# =============================================================================

set -u
set -o pipefail

WIN_PROJECT="/mnt/e/AI-Apps/TinyCPU"
BUILD_ROOT="${TINYCPU_BUILD_ROOT:-/home/user/TinyCPU-P5}"
SRC_DIR="${BUILD_ROOT}/src"
OBJ_DIR="${BUILD_ROOT}/obj-selftest"
OUT_DIR="${BUILD_ROOT}/out-selftest"
SELF_EXE="${OUT_DIR}/tinycpu_noosxsave"

# Output directory. Defaults to the historical reports/P3 path so existing usage
# is unchanged; later phases override it (P6-B sets TINYCPU_AVX_REPORT_DIR) so a
# regression run cannot overwrite historical evidence.
REPORT_DIR="${TINYCPU_AVX_REPORT_DIR:-${WIN_PROJECT}/reports/P3}"
LOG_FILE="${REPORT_DIR}/AVX-SAFETY-REPORT-linux.txt"

mkdir -p "$OBJ_DIR" "$OUT_DIR" "$REPORT_DIR" || exit 1

PASS_COUNT=0
FAIL_COUNT=0
RESULT_LINES=()

say()  { printf '%s\n' "$*" | tee -a "$LOG_FILE"; }
check() {
    # $1=id  $2=name  $3=condition-result(PASS/FAIL)  $4=detail
    if [ "$3" = "PASS" ]; then
        PASS_COUNT=$((PASS_COUNT + 1))
        say "[PASS] $1 - $2"
    else
        FAIL_COUNT=$((FAIL_COUNT + 1))
        say "[FAIL] $1 - $2"
    fi
    [ -n "${4:-}" ] && say "       $4"
}

: > "$LOG_FILE"

say "==========================================================================="
say "TinyCPU - AVX XGETBV safety-gate proof (Linux)"
say "Started : $(date '+%Y-%m-%d %H:%M:%S %z')"
say "==========================================================================="
say ""

# ---------------------------------------------------------------------------
# Toolchain
# ---------------------------------------------------------------------------
NASM_BIN=$(command -v nasm) || { say "nasm not found"; exit 1; }
LD_BIN=$(command -v ld) || { say "ld not found"; exit 1; }
say "nasm : $NASM_BIN -> $($NASM_BIN -v 2>&1)"
say "ld   : $LD_BIN -> $($LD_BIN --version 2>&1 | head -n1)"
say ""

# ---------------------------------------------------------------------------
# Stage sources and build the fault-injected variant
# ---------------------------------------------------------------------------
say "-- Building fault-injected variant (-DTC_TEST_FORCE_NO_OSXSAVE) --"
for f in shared.inc cpuid.asm cpu_info.asm features.asm report.asm linux_output.asm linux_main.asm; do
    cp -f "${WIN_PROJECT}/src/${f}" "${SRC_DIR}/${f}" || { say "copy failed: $f"; exit 1; }
done

BUILD_OK=1
# P4.1: linux_main now links the TUI entry layer, so the fault-injection build
# needs the same module set as the release build. The injected define only
# changes features.asm; the TUI modules are compiled unchanged.
# P5: the entry point and TUI now link the capability engine, rule table and
# deep CPUID enumerator, so the fault-injection build needs the full module set.
for m in cpuid cpu_info features report report5 report6 tui tui_pages linux_term linux_output linux_main cap_table capability cpuid_explore environ_hv linux_environ report_topo topo_cpuid topo_collect export6; do
    if ! "$NASM_BIN" -f elf64 -DTC_TEST_FORCE_NO_OSXSAVE -I "${SRC_DIR}/" \
            -o "${OBJ_DIR}/${m}.o" "${SRC_DIR}/${m}.asm" >> "$LOG_FILE" 2>&1; then
        say "  NASM FAILED: $m"
        BUILD_OK=0
    else
        say "  assembled $m.o"
    fi
done
[ $BUILD_OK -eq 1 ] || exit 1

if ! "$LD_BIN" -m elf_x86_64 -static -nostdlib --build-id=none -e _start \
        -o "$SELF_EXE" \
        "${OBJ_DIR}/cpuid.o" "${OBJ_DIR}/cpu_info.o" "${OBJ_DIR}/features.o" \
        "${OBJ_DIR}/report.o" "${OBJ_DIR}/report5.o" "${OBJ_DIR}/report6.o" "${OBJ_DIR}/export6.o" "${OBJ_DIR}/tui.o" "${OBJ_DIR}/tui_pages.o" \
        "${OBJ_DIR}/linux_term.o" "${OBJ_DIR}/linux_output.o" "${OBJ_DIR}/linux_main.o" \
        "${OBJ_DIR}/cap_table.o" "${OBJ_DIR}/capability.o" "${OBJ_DIR}/cpuid_explore.o" \
        "${OBJ_DIR}/environ_hv.o" "${OBJ_DIR}/linux_environ.o" \
        "${OBJ_DIR}/report_topo.o" "${OBJ_DIR}/topo_cpuid.o" "${OBJ_DIR}/topo_collect.o" \
        >> "$LOG_FILE" 2>&1; then
    say "  LINK FAILED"
    exit 1
fi
chmod +x "$SELF_EXE"
say "  linked $(basename "$SELF_EXE") ($(stat -c %s "$SELF_EXE") bytes)"
say ""

# ---------------------------------------------------------------------------
# Run the injected variant
# ---------------------------------------------------------------------------
say "-- Executing fault-injected variant --"
SELF_OUT=$("$SELF_EXE" 2>&1)
SELF_CODE=$?
say "  exit code : $SELF_CODE"
say "  stdout:"
printf '%s\n' "$SELF_OUT" | sed 's/^/    | /' | tee -a "$LOG_FILE"
say ""

get_val() {
    # extract "Key: VALUE" -> VALUE
    printf '%s\n' "$SELF_OUT" | sed -n "s/^$1:[[:space:]]*//p" | head -n1
}

AVX_HW=$(get_val "AVX Hardware")
OSXSAVE_V=$(get_val "OSXSAVE")
AVX_OS=$(get_val "AVX OS Enabled")
AVX_USE=$(get_val "AVX Usable")
AVX2_HW=$(get_val "AVX2 Hardware")
AVX2_V=$(get_val "AVX2")
FMA_V=$(get_val "FMA")
BMI1_V=$(get_val "BMI1")
BMI2_V=$(get_val "BMI2")

# ---------------------------------------------------------------------------
# Checks
# ---------------------------------------------------------------------------
say "-- Gate checks --"

# G1: process survived (SIGILL/#UD would be 132)
if [ "$SELF_CODE" -eq 0 ]; then c1=PASS; else c1=FAIL; fi
check "G1" "Process survived with injected OSXSAVE=NOT_SUPPORTED" "$c1" \
      "exit code = $SELF_CODE (132 would mean #UD -> SIGILL)"

# G2: report still complete
if [ -n "$AVX_USE" ] && [ -n "$AVX_OS" ]; then c2=PASS; else c2=FAIL; fi
check "G2" "Full report still emitted" "$c2" "AVX Usable='$AVX_USE' AVX OS Enabled='$AVX_OS'"

# G3: AVX OS Enabled must be NOT_AVAILABLE (XGETBV not consulted)
if [ "$AVX_OS" = "NOT_AVAILABLE" ]; then c3=PASS; else c3=FAIL; fi
check "G3" "AVX OS Enabled = NOT_AVAILABLE (XGETBV not consulted)" "$c3" \
      "got '$AVX_OS'"

# G4: AVX Usable must be NOT_SUPPORTED even though hardware reports SUPPORTED
if [ "$AVX_USE" = "NOT_SUPPORTED" ]; then c4=PASS; else c4=FAIL; fi
check "G4" "AVX Usable = NOT_SUPPORTED despite hardware support" "$c4" \
      "AVX Hardware='$AVX_HW' AVX Usable='$AVX_USE'"

# G5: AVX2 must degrade to NOT_SUPPORTED
if [ "$AVX2_V" = "NOT_SUPPORTED" ]; then c5=PASS; else c5=FAIL; fi
check "G5" "AVX2 degrades to NOT_SUPPORTED when AVX not usable" "$c5" \
      "AVX2 Hardware='$AVX2_HW' AVX2='$AVX2_V'"

# G6: FMA must degrade
if [ "$FMA_V" = "NOT_SUPPORTED" ]; then c6=PASS; else c6=FAIL; fi
check "G6" "FMA degrades to NOT_SUPPORTED when AVX not usable" "$c6" "FMA='$FMA_V'"

# G7: BMI1/BMI2 must be UNAFFECTED (GPR features, no XCR0 gate)
if [ "$BMI1_V" = "SUPPORTED" ] && [ "$BMI2_V" = "SUPPORTED" ]; then c7=PASS; else c7=FAIL; fi
check "G7" "BMI1/BMI2 unaffected by the AVX state gate" "$c7" \
      "BMI1='$BMI1_V' BMI2='$BMI2_V'"

# ---------------------------------------------------------------------------
# Instruction-level proof
# ---------------------------------------------------------------------------
say ""
say "-- Instruction-level check (objdump) --"

OBJDUMP=$(command -v objdump) || { say "objdump not found"; exit 1; }
DISASM=$("$OBJDUMP" -d "$SELF_EXE" 2>/dev/null)

# Count only real XGETBV INSTRUCTIONS (lines of the form
#   "  40101a:\t0f 01 d0\t xgetbv"
# and NOT symbol header lines such as "0000000000401018 <tc_xgetbv>:").
XGETBV_COUNT=$(printf '%s\n' "$DISASM" | grep -cE '^\s+[0-9a-f]+:\s+[0-9a-f ]+\s+xgetbv\s*$' || true)
say "  XGETBV instructions in binary : $XGETBV_COUNT"
printf '%s\n' "$DISASM" | grep -E 'xgetbv\s*$' | sed 's/^/    /' | tee -a "$LOG_FILE"

# Locate the wrapper (tc_xgetbv) and the guard labels.
WRAPPER_ADDR=$(nm "$SELF_EXE" | awk '/ T tc_xgetbv$/{print $1}' | head -n1)
SKIP_ADDR=$(nm "$SELF_EXE" | awk '/ tc_features_detect.skip_xgetbv$/{print $1}' | head -n1)
BEFORE_ADDR=$(nm "$SELF_EXE" | awk '/ tc_features_detect.after_xgetbv$/{print $1}' | head -n1)

say "  tc_xgetbv (wrapper)          : 0x$WRAPPER_ADDR"
say "  .skip_xgetbv (guard target)  : 0x$SKIP_ADDR"
say "  .after_xgetbv                : 0x$BEFORE_ADDR"

# Find the CALL to the wrapper (objdump annotates the target symbol).
CALL_LINE=$(printf '%s\n' "$DISASM" | grep -E 'call.*<tc_xgetbv>' | head -n1)
say "  call to wrapper              : $(printf '%s' "$CALL_LINE" | sed 's/^\s*//')"

CALL_ADDR=$(printf '%s\n' "$CALL_LINE" | awk -F: '{print $1}' | tr -d ' ')
say "  call site address            : 0x$CALL_ADDR"

# ---------------------------------------------------------------------------
# Prove the guard by CONTROL FLOW, not by text proximity:
#
# The correctly compiled sequence is
#
#     401422: jne 401484 <...skip_xgetbv>      <- conditional branch, taken
#                                                   when OSXSAVE != 1
#     401424: callq 401018 <tc_xgetbv>         <- the ONLY call into XGETBV
#     ...
#     401484: <...skip_xgetbv>                 <- lands here when OSXSAVE == 1
#                                                is FALSE, skipping the call
#
# So the proof is: there is exactly one XGETBV instruction; it lies inside the
# wrapper; and the instruction immediately preceding the single call into the
# wrapper is a conditional jump whose target is beyond the call.
# ---------------------------------------------------------------------------
XG_IN_WRAPPER=FAIL
if [ "$XGETBV_COUNT" -eq 1 ]; then
    XGETBV_ADDR=$(printf '%s\n' "$DISASM" | grep -E 'xgetbv\s*$' | \
                  grep -vE '^\S+ <' | awk -F: '{print $1}' | tr -d ' ' | head -n1)
    XG_ADDR_DEC=$((16#$XGETBV_ADDR))
    WR_ADDR_DEC=$((16#$WRAPPER_ADDR))
    # The wrapper begins with 'xor ecx,ecx' then 'xgetbv'; require the
    # instruction to fall within the first 16 bytes of the wrapper.
    if [ "$XG_ADDR_DEC" -ge "$WR_ADDR_DEC" ] && [ "$XG_ADDR_DEC" -lt "$((WR_ADDR_DEC + 16))" ]; then
        XG_IN_WRAPPER=PASS
    fi
    say "  XGETBV instruction address   : 0x$XGETBV_ADDR (inside wrapper: $XG_IN_WRAPPER)"
fi

# Extract the instruction immediately BEFORE the call, from the disassembly.
GUARD_OK=FAIL
GUARD_DESC=""
if [ -n "$CALL_ADDR" ]; then
    CALL_ADDR_DEC=$((16#$CALL_ADDR))
    # Find the previous instruction line (the one before the call line).
    PREV_INSN=$(printf '%s\n' "$DISASM" | grep -B1 -F "$CALL_ADDR:" | grep -E '^\s+[0-9a-f]+:' | head -n1)
    say "  instruction before the call  : $(printf '%s' "$PREV_INSN" | sed 's/^\s*//')"

    if printf '%s\n' "$PREV_INSN" | grep -qE 'j(nz|ne|z|e)\s'; then
        JMP_TARGET=$(printf '%s\n' "$PREV_INSN" | grep -oE '<[^>]+>' | head -n1)
        say "  branch target label          : ${JMP_TARGET:-<unresolved>}"

        # Decode the branch's numeric target and require it to skip the call.
        JMP_TARGET_DEC=$(printf '%s\n' "$PREV_INSN" | sed -E 's/.*j[a-z]+\s+([0-9a-f]+).*/\1/' | head -n1)
        CALL_END_DEC=$((CALL_ADDR_DEC + 5))     # call rel32 is 5 bytes
        if [ -n "$JMP_TARGET_DEC" ]; then
            JMP_TARGET_NUM=$((16#$JMP_TARGET_DEC))
            if [ "$JMP_TARGET_NUM" -ge "$CALL_END_DEC" ]; then
                GUARD_OK=PASS
                GUARD_DESC="conditional jump targets 0x$JMP_TARGET_DEC, which skips the call at 0x$CALL_ADDR (call end 0x$(printf '%x' $CALL_END_DEC))"
            else
                GUARD_DESC="branch target 0x$JMP_TARGET_DEC does NOT skip the call at 0x$CALL_ADDR"
            fi
        fi
    else
        GUARD_DESC="instruction before the call is not a conditional jump"
    fi
fi
say "  guard verdict                : $GUARD_OK ${GUARD_DESC:+- $GUARD_DESC}"

if [ "$XGETBV_COUNT" -eq 1 ] && [ "$XG_IN_WRAPPER" = "PASS" ] && [ "$GUARD_OK" = "PASS" ]; then
    c8=PASS
else
    c8=FAIL
fi
check "G8" "XGETBV reachable only through an OSXSAVE-guarded call" "$c8" \
      "count=$XGETBV_COUNT inside-wrapper=$XG_IN_WRAPPER guard=$GUARD_OK"

# ---------------------------------------------------------------------------
# Confirm the release artifact was not touched
# ---------------------------------------------------------------------------
say ""
say "-- Release artifact untouched --"
REL_EXE="${WIN_PROJECT}/dist/linux-x86_64/tinycpu"
if [ -f "$REL_EXE" ]; then
    REL_OUT=$("$REL_EXE" 2>&1)
    REL_OSX=$(printf '%s\n' "$REL_OUT" | sed -n 's/^OSXSAVE:[[:space:]]*//p' | head -n1)
    if [ "$REL_OSX" = "SUPPORTED" ]; then c9=PASS; else c9=FAIL; fi
    check "G9" "Release binary built without the fault-injection define" "$c9" \
          "release OSXSAVE='$REL_OSX' (host is OSXSAVE-capable => SUPPORTED expected)"
else
    check "G9" "Release binary present" "FAIL" "missing $REL_EXE"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
say ""
say "-- Summary --"
say "  PASS: $PASS_COUNT    FAIL: $FAIL_COUNT"
say ""
if [ "$FAIL_COUNT" -eq 0 ]; then
    say "RESULT: AVX SAFETY GATE PROVEN"
    say ""
    say "NOTE: ${SELF_EXE}"
    say "      is a TEST ARTIFACT built with -DTC_TEST_FORCE_NO_OSXSAVE."
    say "      It is kept outside dist/ and must never ship."
    say "      The release artifact is dist/linux-x86_64/tinycpu."
    say ""
    say "Finished: $(date '+%Y-%m-%d %H:%M:%S %z')"
    exit 0
else
    say "RESULT: GATE NOT PROVEN ($FAIL_COUNT failures)"
    say "Finished: $(date '+%Y-%m-%d %H:%M:%S %z')"
    exit 1
fi
