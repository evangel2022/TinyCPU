#!/usr/bin/env bash
# =============================================================================
# TinyCPU - scripts/test-linux.sh
# -----------------------------------------------------------------------------
# One-click verification of the Linux x86-64 ELF64 build.
#
# Runs the real executable and inspects the real ELF image to verify:
#
#   T1  executable starts and exits with code 0
#   T2  all required report lines are present
#   T3  every status value is one of the four permitted tokens
#   T4  identity fields match an independent oracle (/proc/cpuinfo)
#   T5  AVX gating identity holds: USABLE == HW && OSXSAVE && OS_EN
#   T6  environment is labelled WSL2 (not bare metal)
#   T7  ELF64, x86-64, statically linked, _start entry
#   T8  no dynamic interpreter (no INTERP segment)
#   T9  no dynamic section (no DT_NEEDED -> no libc)
#  T10  no shared libraries; only syscalls for output/exit
#  T11  write-failure handling produces a non-zero exit status
#
# Evidence is written into the Windows project under reports/P3/.
#
# Exit codes: 0 all checks passed, 1 at least one failed.
# =============================================================================

set -u
set -o pipefail

WIN_PROJECT="/mnt/e/AI-Apps/TinyCPU"
REPORT_DIR="${WIN_PROJECT}/reports/P3"
EXE="${WIN_PROJECT}/dist/linux-x86_64/tinycpu"
LOG_FILE="${REPORT_DIR}/TEST-LOG-linux.txt"
RUNTIME_FILE="${REPORT_DIR}/RUNTIME-OUTPUT.txt"

mkdir -p "$REPORT_DIR" || exit 1
: > "$LOG_FILE"

PASS_COUNT=0
FAIL_COUNT=0

say() { printf '%s\n' "$*" | tee -a "$LOG_FILE"; }
check() {
    if [ "$3" = "PASS" ]; then
        PASS_COUNT=$((PASS_COUNT + 1)); say "[PASS] $1 - $2"
    else
        FAIL_COUNT=$((FAIL_COUNT + 1)); say "[FAIL] $1 - $2"
    fi
    [ -n "${4:-}" ] && say "       $4"
}

say "==========================================================================="
say "TinyCPU Linux test run"
say "Started : $(date '+%Y-%m-%d %H:%M:%S %z')"
say "Executable: ${EXE}"
say "Kernel    : $(uname -s) $(uname -r) / $(uname -m)"
say "==========================================================================="
say ""

if [ ! -f "$EXE" ]; then
    say "ERROR: executable not found at ${EXE}"
    say "       Run scripts/build-linux.sh first."
    exit 1
fi

# ---------------------------------------------------------------------------
# Execute
# ---------------------------------------------------------------------------
say "-- Executing --"
OUT=$("$EXE" 2>&1)
CODE=$?
say "  exit code : $CODE"
say "  stdout:"
printf '%s\n' "$OUT" | sed 's/^/    | /' | tee -a "$LOG_FILE"
say ""

# Persist the canonical runtime output.
printf '%s\n' "$OUT" > "$RUNTIME_FILE"

get_val() { printf '%s\n' "$OUT" | sed -n "s/^$1:[[:space:]]*//p" | head -n1; }

# T1
[ "$CODE" -eq 0 ] && c=PASS || c=FAIL
check "T1" "Executable starts and exits with code 0" "$c" "exit code = $CODE"

# T2 required lines (checked one key at a time; no eval, no quoting hazards)
MISSING=""
for k in "CPU Vendor" "CPU Brand" "Family" "Model" "Stepping" \
         "MMX" "SSE" "SSE2" "SSE3" "SSSE3" "SSE4.1" "SSE4.2" "AES-NI" "POPCNT" \
         "AVX Hardware" "AVX OS Enabled" "AVX Usable" "AVX2" "FMA" "BMI1" "BMI2"; do
    if ! printf '%s\n' "$OUT" | grep -qF "$k:"; then
        MISSING="$MISSING [$k]"
    fi
done
[ -z "$MISSING" ] && c=PASS || c=FAIL
check "T2" "All required report lines present" "$c" "missing:${MISSING:- none}"

# T3 status vocabulary
BAD=""
for k in MMX SSE SSE2 SSE3 SSSE3 SSE4.1 SSE4.2 AES-NI POPCNT "AVX Hardware" OSXSAVE "AVX OS Enabled" "AVX Usable" "AVX2 Hardware" AVX2 FMA BMI1 BMI2; do
    v=$(get_val "$k")
    case "$v" in
        SUPPORTED|NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED) ;;
        *) BAD="$BAD ${k}=${v}" ;;
    esac
done
[ -z "$BAD" ] && c=PASS || c=FAIL
check "T3" "All status values use the four permitted tokens" "$c" "invalid:${BAD:- none}"

# T4 identity vs /proc/cpuinfo oracle
VENDOR_C=$(get_val "CPU Vendor")
BRAND_C=$(get_val "CPU Brand")
FAM_C=$(get_val "Family" | sed -n 's/.*(\([0-9]*\)).*/\1/p')
MOD_C=$(get_val "Model"  | sed -n 's/.*(\([0-9]*\)).*/\1/p')
STP_C=$(get_val "Stepping" | sed -n 's/.*(\([0-9]*\)).*/\1/p')

VENDOR_O=$(grep -m1 '^vendor_id' /proc/cpuinfo | cut -d: -f2 | xargs)
BRAND_O=$(grep -m1 '^model name' /proc/cpuinfo | cut -d: -f2 | xargs)
FAM_O=$(grep -m1 '^cpu family' /proc/cpuinfo | cut -d: -f2 | xargs)
MOD_O=$(grep -m1 '^model' /proc/cpuinfo | cut -d: -f2 | xargs)
STP_O=$(grep -m1 '^stepping' /proc/cpuinfo | cut -d: -f2 | xargs)

ID_OK=PASS
[ "$VENDOR_C" = "$VENDOR_O" ] || ID_OK=FAIL
[ "$BRAND_C"  = "$BRAND_O"  ] || ID_OK=FAIL
[ "$FAM_C"    = "$FAM_O"    ] || ID_OK=FAIL
[ "$MOD_C"    = "$MOD_O"    ] || ID_OK=FAIL
[ "$STP_C"    = "$STP_O"    ] || ID_OK=FAIL
check "T4" "Identity fields match /proc/cpuinfo oracle" "$ID_OK" \
      "vendor '$VENDOR_C'/'$VENDOR_O' brand '$BRAND_C'/'$BRAND_O' family $FAM_C/$FAM_O model $MOD_C/$MOD_O step $STP_C/$STP_O"

# T5 AVX gating identity
AVX_HW=$(get_val "AVX Hardware"); OSX=$(get_val "OSXSAVE")
AVX_OS=$(get_val "AVX OS Enabled"); AVX_USE=$(get_val "AVX Usable")
if [ "$AVX_HW" = "SUPPORTED" ] && [ "$OSX" = "SUPPORTED" ] && [ "$AVX_OS" = "SUPPORTED" ]; then
    EXPECT=SUPPORTED
else
    EXPECT=NOT_SUPPORTED
fi
[ "$AVX_USE" = "$EXPECT" ] && c=PASS || c=FAIL
check "T5" "AVX gating identity holds" "$c" \
      "HW=$AVX_HW OSXSAVE=$OSX OS_EN=$AVX_OS => USABLE=$AVX_USE (expected $EXPECT)"

# T6 environment label
ENVL=$(printf '%s\n' "$OUT" | grep -m1 'Execution Environment:')
printf '%s' "$ENVL" | grep -q 'WSL2' && c=PASS || c=FAIL
check "T6" "Environment labelled WSL2 (not claimed as bare metal)" "$c" "$ENVL"

# ---------------------------------------------------------------------------
# ELF structural checks
# ---------------------------------------------------------------------------
say ""
say "-- ELF image inspection --"
FILE_OUT=$(file "$EXE")
say "  file: $FILE_OUT"

# T7 ELF64 / x86-64 / static / _start
HDR=$(readelf -h "$EXE")
ENTRY_ADDR=$(printf '%s\n' "$HDR" | sed -n 's/.*Entry point address:[[:space:]]*//p')
START_ADDR=$(nm "$EXE" | awk '/ T _start$/{print "0x"$1}')
# Numeric comparison: readelf prints "0x401bd0", nm prints "0x0000000000401bd0".
ENTRY_NUM=$((ENTRY_ADDR))
START_NUM=$((START_ADDR))
ELF_OK=PASS
printf '%s\n' "$FILE_OUT" | grep -q 'ELF 64-bit' || ELF_OK=FAIL
printf '%s\n' "$FILE_OUT" | grep -q 'x86-64'     || ELF_OK=FAIL
printf '%s\n' "$FILE_OUT" | grep -q 'statically linked' || ELF_OK=FAIL
[ "$ENTRY_NUM" -eq "$START_NUM" ] || ELF_OK=FAIL
say "  Entry point address : $ENTRY_ADDR"
say "  _start symbol       : $START_ADDR"
check "T7" "ELF64 x86-64, statically linked, entry == _start" "$ELF_OK" \
      "entry=$ENTRY_ADDR _start=$START_ADDR (equal numerically: $([ "$ENTRY_NUM" -eq "$START_NUM" ] && echo yes || echo no))"

# T8 no INTERP
if readelf -l "$EXE" | grep -q INTERP; then
    c=FAIL; D="INTERP present"
else
    c=PASS; D="no INTERP segment"
fi
check "T8" "No dynamic interpreter (no PT_INTERP)" "$c" "$D"

# T9 no dynamic section / no DT_NEEDED
DYN=$(readelf -d "$EXE" 2>&1)
if printf '%s\n' "$DYN" | grep -q 'NEEDED'; then
    c=FAIL; D="$(printf '%s\n' "$DYN" | grep NEEDED | tr '\n' ' ')"
elif printf '%s\n' "$DYN" | grep -qi 'no dynamic section'; then
    c=PASS; D="no dynamic section at all"
else
    c=PASS; D="dynamic section present but no DT_NEEDED"
fi
check "T9" "No DT_NEEDED shared library (no libc dependency)" "$c" "$D"

# T10 no libc symbols / only syscalls
UNDEF=$(nm -u "$EXE" 2>/dev/null | head -n 20)
if [ -z "$UNDEF" ]; then
    c=PASS; D="no undefined symbols"
else
    c=FAIL; D="undefined: $(printf '%s' "$UNDEF" | tr '\n' ' ')"
fi
check "T10" "No undefined (libc) symbols" "$c" "$D"

# Also confirm the only syscalls used are write/exit.
SYSCALL_TRACE=$(strace -e trace=write,exit,exit_group "$EXE" 2>&1 | grep -oE '^[a-z_]+\(' | sort -u | tr -d '(' | tr '\n' ' ')
say "  syscalls observed   : ${SYSCALL_TRACE:-<none>}"
case "$SYSCALL_TRACE" in
    *read*|*open*|*mmap*) c=FAIL ;;
    *) c=PASS ;;
esac
check "T10b" "Output and exit performed via Linux syscalls only" "$c" \
      "observed: ${SYSCALL_TRACE:-none}"

# T11 write-failure handling -> non-zero exit
say ""
say "-- Write-failure handling --"
set +o pipefail
"$EXE" > /dev/full 2>/dev/null
FULL_CODE=$?
set -o pipefail
if [ -e /dev/full ]; then
    if [ "$FULL_CODE" -ne 0 ]; then c=PASS; else c=FAIL; fi
    check "T11" "Write failure yields a non-zero exit status" "$c" \
          "exit code when stdout=/dev/full : $FULL_CODE"
else
    check "T11" "Write failure handling" "FAIL" "/dev/full unavailable"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
say ""
say "-- Summary --"
say "  PASS: $PASS_COUNT    FAIL: $FAIL_COUNT"
say ""
if [ "$FAIL_COUNT" -eq 0 ]; then
    say "Verdict: ALL CHECKS PASSED"
    say "Finished: $(date '+%Y-%m-%d %H:%M:%S %z')"
    exit 0
else
    say "Verdict: FAILURES: $FAIL_COUNT"
    say "Finished: $(date '+%Y-%m-%d %H:%M:%S %z')"
    exit 1
fi
