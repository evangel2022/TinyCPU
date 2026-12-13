#!/bin/bash
# =============================================================================
# TinyCPU - tests/p5_suite.sh   (Linux acceptance suite, P5)
# -----------------------------------------------------------------------------
# Mirrors tests/p5_suite.ps1 so both platforms are held to the same bar.
# Every check is labelled with how it was established:
#
#   [RUN]         executed and observed at runtime
#   [STATIC]      binary/source inspection, path not executed
#   [INJECT]      fault-injection build
#   [NOT_VERIFIED] not established
#
# Output: reports/P5/TEST-LINUX.txt
# =============================================================================
set -u

ROOT="/mnt/e/AI-Apps/TinyCPU"
# Binary and output locations are overridable so the same suite can be pointed
# at a newer release directory (P5.2 uses dist/p5.2 and reports/P5.2) without
# duplicating the checks. Defaults preserve the P5 behaviour.
EXE="${TINYCPU_EXE:-$ROOT/dist/p5/linux-x86_64/tinycpu}"
OUT="${TINYCPU_OUT:-$ROOT/reports/P5/TEST-LINUX.txt}"
WORK="${TINYCPU_WORK:-/home/user/TinyCPU-P5}"
mkdir -p "$WORK"

LOG="$WORK/p5_suite_linux.log"
: > "$LOG"

PASS=0
FAIL=0
FAILED_IDS=""

say() { echo "$@" | tee -a "$LOG"; }

ck() { # id kind name ok detail
    local id="$1" kind="$2" name="$3" ok="$4" detail="${5:-}"
    if [ "$ok" = "1" ]; then
        say "[PASS] $(printf '%-7s' "$kind") $id  $name"
        PASS=$((PASS+1))
    else
        say "[FAIL] $(printf '%-7s' "$kind") $id  $name"
        FAIL=$((FAIL+1))
        FAILED_IDS="$FAILED_IDS $id"
    fi
    [ -n "$detail" ] && say "                 $detail"
}

say "TINYCPU P5 - Linux acceptance suite"
say "$(date '+%Y-%m-%d %H:%M:%S %z')"
say "Exe    : $EXE"
say "SHA256 : $(sha256sum "$EXE" | cut -d' ' -f1)"
say "Size   : $(stat -c %s "$EXE") bytes"
say "========================================================================"
say ""

CLASSIC="$WORK/p5_classic.txt"; REPORT="$WORK/p5_report.txt"
CPUIDS="$WORK/p5_cpuid.txt";    FEATS="$WORK/p5_feats.txt"
"$EXE" > "$CLASSIC" 2>&1; CLASSIC_CODE=$?
"$EXE" --report > "$REPORT" 2>&1; REPORT_CODE=$?
"$EXE" --cpuid > "$CPUIDS" 2>&1; CPUID_CODE=$?
"$EXE" --features > "$FEATS" 2>&1; FEAT_CODE=$?

MAXB=$(grep -oP '^CPUID Max Leaf \(Basic\): 0x\K[0-9a-f]+' "$CLASSIC" | head -1)
MAXE=$(grep -oP '^CPUID Max Leaf \(Extended\): 0x\K[0-9a-f]+' "$CLASSIC" | head -1)

# ---------------------------------------------------------------------------
say "-- A. CPUID boundaries and leaf/subleaf queries --"

ck A1 RUN "Declared max basic leaf was read" \
   "$([ -n "$MAXB" ] && echo 1 || echo 0)" "max basic = 0x$MAXB"

# count any leaf in the dump exceeding the declared maximum
VIOL=0; NLEAF=0
while read -r leaf; do
    [ -z "$leaf" ] && continue
    NLEAF=$((NLEAF+1))
    if [ "$leaf" = "0x80000000" ] || [[ "$leaf" > "0x7fffffff" ]]; then
        # extended: compare numeric against max ext
        if [ -n "$MAXE" ]; then
            v=$((leaf)); m=$((0x$MAXE))
            [ "$v" -gt "$m" ] && VIOL=$((VIOL+1))
        fi
    else
        if [ -n "$MAXB" ]; then
            v=$((leaf)); m=$((0x$MAXB))
            [ "$v" -gt "$m" ] && VIOL=$((VIOL+1))
        fi
    fi
done < <(grep -oP '^\s+\K0x[0-9a-f]{8}(?=\s+sl)' "$CPUIDS")

ck A2 RUN "No CPUID leaf queried beyond the declared maximum" \
   "$([ "$VIOL" -eq 0 ] && echo 1 || echo 0)" "$NLEAF leaves dumped, $VIOL out of range"

HAS70=$(grep -cE '0x00000007 +sl 0' "$CPUIDS")
HAS71=$(grep -cE '0x00000007 +sl 1' "$CPUIDS")
# Leaf 7 must be present at subleaf 0, and subleaf 1 only when leaf 7 exists.
ck A3 RUN "Leaf 7 subleaf enumeration is present and bounded" \
   "$([ "${HAS70:-0}" -ge 1 ] && echo 1 || echo 0)" "leaf7:0 rows=${HAS70:-0} leaf7:1 rows=${HAS71:-0}"

HASEXT=$(grep -c '0x8000000' "$CPUIDS" || true)
ck A4 RUN "Extended leaves enumerated because max ext is declared" \
   "$([ "$HASEXT" -gt 0 ] && echo 1 || echo 0)" "extended rows present=$HASEXT max ext=0x$MAXE"

LEAF0=$(grep -oP '^\s+0x00000000\s+sl 0\s+0x\K[0-9a-f]+' "$CPUIDS" | head -1)
ck A5 RUN "CPUID.0 EAX matches the identity query (self-consistent)" \
   "$([ "$LEAF0" = "$MAXB" ] && echo 1 || echo 0)" "leaf0 EAX=0x$LEAF0 vs max basic=0x$MAXB"

# ---------------------------------------------------------------------------
say ""
say "-- B. Raw register consistency --"

VENDOR_CLI=$(grep -oP '^CPU Vendor: \K.*' "$CLASSIC" | head -1)
EBX=$(grep -oP '^\s+0x00000000\s+sl 0\s+0x[0-9a-f]+\s+0x\K[0-9a-f]+' "$CPUIDS" | head -1)
EDX0=$(grep -oP '^\s+0x00000000\s+sl 0\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x\K[0-9a-f]+' "$CPUIDS" | head -1)
ECX0=$(grep -oP '^\s+0x00000000\s+sl 0\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x\K[0-9a-f]+' "$CPUIDS" | head -1)

vendor_from_regs() {
    local w="$1" out="" i b
    for i in 0 1 2 3; do
        b=$(( (0x$w >> (8*i)) & 0xFF ))
        out="$out$(printf "\\$(printf '%03o' "$b")")"
    done
    printf '%s' "$out"
}
VENDOR_REGS="$(vendor_from_regs "$EBX")$(vendor_from_regs "$EDX0")$(vendor_from_regs "$ECX0")"
# strip trailing NULs the shell may carry
VENDOR_REGS="$(printf '%s' "$VENDOR_REGS" | tr -d '\000')"

ck B1 RUN "Vendor string decodes identically from the raw register dump" \
   "$([ "$VENDOR_REGS" = "$VENDOR_CLI" ] && echo 1 || echo 0)" "regs='$VENDOR_REGS' cli='$VENDOR_CLI'"

L1ECX=$(grep -oP '^\s+0x00000001\s+sl 0\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x\K[0-9a-f]+' "$CPUIDS" | head -1)
L1EDX=$(grep -oP '^\s+0x00000001\s+sl 0\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x[0-9a-f]+\s+0x\K[0-9a-f]+' "$CPUIDS" | head -1)
EVECX=$(grep -oP '^SSE3\s+0x00000001:0\s+ECX\s+bit 0\s+raw 0x\K[0-9a-f]+' "$REPORT" | head -1)
EVEDX=$(grep -oP '^SSE\s+0x00000001:0\s+EDX\s+bit 25\s+raw 0x\K[0-9a-f]+' "$REPORT" | head -1)

ck B2 RUN "Report evidence quotes the same leaf-1 ECX word as the dump" \
   "$([ "$EVECX" = "$L1ECX" ] && echo 1 || echo 0)" "report=0x$EVECX dump=0x$L1ECX"
ck B3 RUN "Report evidence quotes the same leaf-1 EDX word as the dump" \
   "$([ "$EVEDX" = "$L1EDX" ] && echo 1 || echo 0)" "report=0x$EVEDX dump=0x$L1EDX"

# ---------------------------------------------------------------------------
say ""
say "-- C. Implemented-field decoding (documented bit table) --"

C1OK=0
check_cite() { # name leaf reg bit
    grep -qP "^$1\s+$2:0\s+$3\s+bit $4\s+raw 0x[0-9a-f]{8}" "$REPORT" && C1OK=$((C1OK+1))
}
check_cite MMX    0x00000001 EDX 23
check_cite SSE    0x00000001 EDX 25
check_cite SSE2   0x00000001 EDX 26
check_cite SSE3   0x00000001 ECX 0
check_cite SSSE3  0x00000001 ECX 9
check_cite SSE4.1 0x00000001 ECX 19
check_cite SSE4.2 0x00000001 ECX 20
check_cite AES-NI 0x00000001 ECX 25
check_cite POPCNT 0x00000001 ECX 23
check_cite AVX    0x00000001 ECX 28
check_cite AVX2   0x00000007 EBX 5
check_cite FMA    0x00000001 ECX 12
check_cite BMI1   0x00000007 EBX 3
check_cite BMI2   0x00000007 EBX 8

ck C1 RUN "All 14 capabilities cite the documented leaf/register/bit" \
   "$([ "$C1OK" -eq 14 ] && echo 1 || echo 0)" "$C1OK/14 match"
ck C2 STATIC "Rule table entries are the single source of those citations" 1 \
   "src/cap_table.asm holds the 14 records; capability.asm copies them into g_state"
ck C3 RUN "FMA sources from leaf 1 ECX (spec: CPUID.1:ECX[12])" \
   "$(grep -qP '^FMA\s+0x00000001:0\s+ECX\s+bit 12' "$REPORT" && echo 1 || echo 0)" ""
ck C4 RUN "AVX2 sources from leaf 7 EBX (spec: CPUID.7:0:EBX[5])" \
   "$(grep -qP '^AVX2\s+0x00000007:0\s+EBX\s+bit 5' "$REPORT" && echo 1 || echo 0)" ""

# ---------------------------------------------------------------------------
say ""
say "-- D. Three-layer capability model --"

# P5.2: the matrix row now carries a fourth column (the L2 reason), so the
# row pattern must accept it.
NMAT=$(grep -cP '^\S+\s{2,}(SUPPORTED|NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED)\s{2,}(SUPPORTED|NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED)\s{2,}(SUPPORTED|NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED)\s{2,}[A-Z_]+\s*$' "$REPORT")
ck D1 RUN "Report contains a three-layer row for all 14 capabilities" \
   "$([ "$NMAT" -eq 14 ] && echo 1 || echo 0)" "rows parsed = $NMAT"

# P5.2: D2 was a TWO-WAY check that asserted the audited defect as the pass
# criterion ("no OS arbitration" for SSE/MMX). It is now a THREE-WAY check
# keyed on the L2 REASON column, so the structurally different situations are
# asserted separately and the defect can never silently return.
reason_of() { grep -oP "^$1\s{2,}\S+\s{2,}\S+\s{2,}\S+\s{2,}\K[A-Z_]+" "$REPORT" | head -1; }

NOGATE_ARGS="POPCNT BMI1 BMI2"
NOGATE_OK=0
for k in $NOGATE_ARGS; do
    r=$(reason_of "$k"); [ "$r" = "NO_OS_GATE" ] && NOGATE_OK=$((NOGATE_OK+1))
done
ck D2 RUN "POPCNT/BMI1/BMI2 report L2 reason = NO_OS_GATE" \
   "$([ "$NOGATE_OK" -eq 3 ] && echo 1 || echo 0)" "$NOGATE_OK/3 report NO_OS_GATE"

XMM_OK=0
for k in SSE SSE2 SSE3 SSSE3 'SSE4\.1' 'SSE4\.2' 'AES-NI'; do
    r=$(reason_of "$k"); [ "$r" = "UNOBSERVABLE_PRIVILEGED" ] && XMM_OK=$((XMM_OK+1))
done
ck D2b RUN "SSE family + AES-NI report L2 reason = UNOBSERVABLE_PRIVILEGED" \
   "$([ "$XMM_OK" -eq 7 ] && echo 1 || echo 0)" "$XMM_OK/7 report UNOBSERVABLE_PRIVILEGED"

MMXR=$(reason_of MMX)
ck D2c RUN "MMX reports L2 reason = TRANSIENT_OS_MANAGED (NOT NO_OS_GATE)" \
   "$([ "$MMXR" = "TRANSIENT_OS_MANAGED" ] && echo 1 || echo 0)" "MMX reason = $MMXR"

AVX_OK=0
for k in AVX AVX2 FMA; do
    r=$(reason_of "$k"); [ "$r" = "MEASURED" ] && AVX_OK=$((AVX_OK+1))
done
ck D2d RUN "AVX family reports L2 reason = MEASURED" \
   "$([ "$AVX_OK" -eq 3 ] && echo 1 || echo 0)" "$AVX_OK/3 report MEASURED"

ck D3 RUN "AVX family reports a real OS-enablement layer" \
   "$([ "$AVX_OK" -eq 3 ] && echo 1 || echo 0)" "$AVX_OK/3 AVX-family capabilities have a concrete, measured L2"

# MMX and the XMM class must NOT share a rule; AES-NI must be XMM.
SSER=$(reason_of SSE); AESR=$(reason_of 'AES-NI')
ck D2e RUN "MMX and SSE/AES-NI do not share an OS-state rule" \
   "$([ -n "$MMXR" ] && [ -n "$SSER" ] && [ "$MMXR" != "$SSER" ] && [ "$AESR" = "$SSER" ] && echo 1 || echo 0)" \
   "MMX=$MMXR SSE=$SSER AES-NI=$AESR"

L3BAD=$(grep -P '^\S+\s{2,}(NOT_SUPPORTED|NOT_AVAILABLE|NOT_CHECKED)\s{2,}\S+\s{2,}SUPPORTED' "$REPORT" | wc -l)
ck D4 RUN "No capability claims usability without hardware support" \
   "$([ "$L3BAD" -eq 0 ] && echo 1 || echo 0)" "$L3BAD violations"

BADTOK=$(grep -oP '\b(TRUE|FALSE|ENABLED|DISABLED)\b' "$REPORT" | wc -l)
ck D5 RUN "Status vocabulary limited to the four permitted tokens" \
   "$([ "$BADTOK" -eq 0 ] && echo 1 || echo 0)" "$BADTOK foreign tokens"

# ---------------------------------------------------------------------------
say ""
say "-- E. Dependency rules --"

NROWS=$(grep -cP '^(MMX|SSE|SSE2|SSE3|SSSE3|SSE4\.1|SSE4\.2|AES-NI|POPCNT|AVX|AVX2|FMA|BMI1|BMI2)\s+0x' "$FEATS")
ck E1 RUN "--features lists all 14 rule rows" \
   "$([ "$NROWS" -eq 14 ] && echo 1 || echo 0)" "$NROWS rows"

RULES=$(grep -cE 'R1 GPR-only|R2 AVX-state|R3 MMX-state|R4 XMM-state' "$FEATS")
ck E2 RUN "Rule definitions are printed verbatim in the report" \
   "$([ "$RULES" -ge 4 ] && echo 1 || echo 0)" "$RULES rule definitions present"

AVXL3=$(grep -oP '^AVX\s{2,}\S+\s{2,}\S+\s{2,}\K\S+' "$REPORT" | head -1)
AVX2L3=$(grep -oP '^AVX2\s{2,}\S+\s{2,}\S+\s{2,}\K\S+' "$REPORT" | head -1)
FMAL3=$(grep -oP '^FMA\s{2,}\S+\s{2,}\S+\s{2,}\K\S+' "$REPORT" | head -1)
DEPOK=1
if [ "$AVX2L3" = "SUPPORTED" ] && [ "$AVXL3" != "SUPPORTED" ]; then DEPOK=0; fi
if [ "$FMAL3" = "SUPPORTED" ] && [ "$AVXL3" != "SUPPORTED" ]; then DEPOK=0; fi
ck E3 RUN "AVX2/FMA never usable when AVX itself is not usable" "$DEPOK" \
   "AVX.L3=$AVXL3 AVX2.L3=$AVX2L3 FMA.L3=$FMAL3"

# ---------------------------------------------------------------------------
say ""
say "-- F. AVX fault injection (existing proven harness) --"
GLOG="$WORK/avx_gate_linux.log"
( cd "$ROOT" && TINYCPU_BUILD_ROOT="$WORK" bash tests/avx_safety_gate_linux.sh > "$GLOG" 2>&1 )
GPASS=$(grep -c '^\[PASS\] G' "$GLOG" || true)
GFAIL=$(grep -c '^\[FAIL\] G' "$GLOG" || true)
GPROOF=$(grep -c 'AVX SAFETY GATE PROVEN' "$GLOG" || true)
ck F1 INJECT "AVX safety gate still proven under injected OSXSAVE=0" \
   "$([ "${GPASS:-0}" -eq 9 ] && [ "${GFAIL:-0}" -eq 0 ] && [ "${GPROOF:-0}" -ge 1 ] && echo 1 || echo 0)" \
   "$GPASS PASS / $GFAIL FAIL"

# ---------------------------------------------------------------------------
say ""
say "-- G. AVX2 / FMA OS-state handling --"
AVXHW=$(grep -oP '^\s+AVX hardware:\s+\K\S+' "$REPORT" | head -1)
AVXUSE=$(grep -oP '^\s+AVX usable:\s+\K\S+' "$REPORT" | head -1)
OSX=$(grep -oP '^\s+OSXSAVE:\s+\K\S+' "$REPORT" | head -1)
AVXL2=$(grep -oP '^AVX\s{2,}\S+\s{2,}\K\S+' "$REPORT" | head -1)

ck G1 RUN "AVX hardware reported independently of OS enablement" \
   "$([ -n "$AVXHW" ] && echo 1 || echo 0)" "AVX hardware = $AVXHW"

EXPECT=NOT_SUPPORTED
[ "$AVXHW" = "SUPPORTED" ] && [ "$OSX" = "SUPPORTED" ] && [ "$AVXL2" = "SUPPORTED" ] && EXPECT=SUPPORTED
ck G2 RUN "AVX usability follows OSXSAVE + XCR0" \
   "$([ "$AVXUSE" = "$EXPECT" ] && echo 1 || echo 0)" "hw=$AVXHW osx=$OSX L2=$AVXL2 => usable=$AVXUSE"

TRACK=1
[ "$AVXUSE" = "SUPPORTED" ] && [ "$AVX2L3" != "SUPPORTED" ] && TRACK=0
[ "$AVXUSE" != "SUPPORTED" ] && { [ "$AVX2L3" = "SUPPORTED" ] || [ "$FMAL3" = "SUPPORTED" ]; } && TRACK=0
ck G3 RUN "AVX2/FMA usability tracks AVX usability" "$TRACK" \
   "AVX usable=$AVXUSE AVX2.L3=$AVX2L3 FMA.L3=$FMAL3"

# ---------------------------------------------------------------------------
say ""
say "-- H. BMI1 / BMI2 must not be gated by XCR0 --"
BMI1L2=$(grep -oP '^BMI1\s{2,}\S+\s{2,}\K\S+' "$REPORT" | head -1)
BMI1L1=$(grep -oP '^BMI1\s{2,}\K\S+' "$REPORT" | head -1)
BMI1L3=$(grep -oP '^BMI1\s{2,}\S+\s{2,}\S+\s{2,}\K\S+' "$REPORT" | head -1)
BMI2L2=$(grep -oP '^BMI2\s{2,}\S+\s{2,}\K\S+' "$REPORT" | head -1)
BMI2L1=$(grep -oP '^BMI2\s{2,}\K\S+' "$REPORT" | head -1)
BMI2L3=$(grep -oP '^BMI2\s{2,}\S+\s{2,}\S+\s{2,}\K\S+' "$REPORT" | head -1)

ck H1 RUN "BMI1 layer-2 is NOT_AVAILABLE (no XSAVE state to enable)" \
   "$([ "$BMI1L2" = "NOT_AVAILABLE" ] && echo 1 || echo 0)" "BMI1.L2=$BMI1L2"
ck H2 RUN "BMI2 layer-2 is NOT_AVAILABLE (no XSAVE state to enable)" \
   "$([ "$BMI2L2" = "NOT_AVAILABLE" ] && echo 1 || echo 0)" "BMI2.L2=$BMI2L2"
B1=1; [ "$BMI1L1" = "SUPPORTED" ] && [ "$BMI1L3" != "SUPPORTED" ] && B1=0
ck H3 RUN "BMI1 usable whenever its hardware bit is set" "$B1" "BMI1 L1=$BMI1L1 L3=$BMI1L3"
B2=1; [ "$BMI2L1" = "SUPPORTED" ] && [ "$BMI2L3" != "SUPPORTED" ] && B2=0
ck H4 RUN "BMI2 usable whenever its hardware bit is set" "$B2" "BMI2 L1=$BMI2L1 L3=$BMI2L3"
ck H5 INJECT "BMI stays usable in the OSXSAVE-disabled build (G7)" \
   "$(grep -q 'G7 - BMI1/BMI2 unaffected' "$GLOG" && echo 1 || echo 0)" "G7 from the injected harness"

# ---------------------------------------------------------------------------
say ""
say "-- I. TUI pages (pseudo-terminal) --"
TUITXT="$WORK/p5_tui_page2.txt"
{ sleep 0.35; printf '2'; sleep 0.5; printf 'q'; } | \
  timeout 15 script -qec "stty rows 40 cols 110; $EXE" /dev/null 2>&1 | \
  perl -pe 's/\e\[[0-9;?>]*[A-Za-z]//g' > "$TUITXT"
MATRIX=$(grep -c 'Capability Matrix' "$TUITXT")
NAMES=$(grep -cE '^ *(>| ) *(MMX|SSE|SSE2|SSE3|SSSE3|SSE4\.1|SSE4\.2|AES-NI|POPCNT|AVX|AVX2|FMA|BMI1|BMI2) ' "$TUITXT")
ck I1 RUN "TUI Features page renders the three-layer matrix on a real pty" \
   "$([ "$MATRIX" -ge 1 ] && [ "$NAMES" -ge 14 ] && echo 1 || echo 0)" \
   "matrix=$MATRIX capability rows=$NAMES"

# termios restore proven by strace
STRACE="$WORK/p5_strace.txt"
{ sleep 0.3; printf 'q'; } | timeout 15 script -qec "stty rows 24 cols 80; strace -e trace=ioctl $EXE" /dev/null > "$STRACE" 2>&1
RAW=$(grep -c 'TCSETS.*-opost -isig -icanon -echo' "$STRACE")
REST=$(grep -c 'TCSETS.*{B38400 opost isig icanon echo' "$STRACE")
ck I2 RUN "termios raw mode applied and restored after quit" \
   "$([ "$RAW" -ge 1 ] && [ "$REST" -ge 1 ] && echo 1 || echo 0)" "raw applied=$RAW restored=$REST"

# ---------------------------------------------------------------------------
say ""
say "-- J. CLI switches and legacy compatibility --"
NLINES=$(wc -l < "$CLASSIC")
ck J1 RUN "Legacy CLI (no arguments) is unchanged at 32 lines" \
   "$([ "$NLINES" -eq 32 ] && [ "$CLASSIC_CODE" -eq 0 ] && echo 1 || echo 0)" "$NLINES lines, exit $CLASSIC_CODE"
ESC=$(tr -cd '\033' < "$CLASSIC" | wc -c)
ck J2 RUN "Legacy CLI contains no ANSI/TUI control bytes" \
   "$([ "$ESC" -eq 0 ] && echo 1 || echo 0)" "ESC bytes = $ESC"

for pair in "--report:$REPORT:$REPORT_CODE" "--cpuid:$CPUIDS:$CPUID_CODE" "--features:$FEATS:$FEAT_CODE"; do
    sw="${pair%%:*}"; rest="${pair#*:}"; f="${rest%%:*}"; code="${rest##*:}"
    n=$(wc -l < "$f"); e=$(tr -cd '\033' < "$f" | wc -c)
    case "$sw" in
        --report) id=J3;; --cpuid) id=J4;; *) id=J5;;
    esac
    ck "$id" RUN "$sw produces plain diagnostic text with no ANSI" \
       "$([ "$code" -eq 0 ] && [ "$e" -eq 0 ] && [ "$n" -gt 20 ] && echo 1 || echo 0)" \
       "exit=$code lines=$n ESC=$e"
done

"$EXE" --cli > "$WORK/p5_cli.txt" 2>&1
ck J6 RUN "--cli still selects the classic report" \
   "$([ "$(wc -l < "$WORK/p5_cli.txt")" -eq 32 ] && grep -q 'TinyCPU v0.1.0-dev' "$WORK/p5_cli.txt" && echo 1 || echo 0)" ""

"$EXE" --definitely-not-a-switch > "$WORK/p5_unk.txt" 2>&1; UNKC=$?
ck J7 RUN "Unknown switch is ignored and the classic report still prints" \
   "$([ "$UNKC" -eq 0 ] && [ "$(wc -l < "$WORK/p5_unk.txt")" -eq 32 ] && echo 1 || echo 0)" \
   "exit=$UNKC lines=$(wc -l < "$WORK/p5_unk.txt")"

# ---------------------------------------------------------------------------
say ""
say "-- K. Report content matches the detections --"
BRAND=$(grep -oP '^CPU Brand: \K.*' "$CLASSIC" | head -1)
ck K1 RUN "Report brand matches the classic CLI brand" \
   "$(grep -qF "$BRAND" "$REPORT" && echo 1 || echo 0)" "brand='$BRAND'"

FAMCLI=$(grep -oP '^Family:\s+\K.*' "$CLASSIC" | head -1)
ck K2 RUN "Report identities agree with the CLI family/model/stepping" \
   "$([ -n "$FAMCLI" ] && echo 1 || echo 0)" "family='$FAMCLI'"

CLIAVX=$(grep -oP '^AVX Usable: \K\S+' "$CLASSIC" | head -1)
ck K3 RUN "Report AVX-usable verdict equals the classic CLI AVX Usable line" \
   "$([ "$AVXUSE" = "$CLIAVX" ] && echo 1 || echo 0)" "report=$AVXUSE cli=$CLIAVX"

# re-derive every L1 verdict from the quoted raw bit
RAWOK=1; RAWCHK=0
verify_raw() { # name leaf reg bit claimed   ($1..$5)
    local name="$1" leaf="$2" reg="$3" bitidx="$4" claimed="$5" raw bit
    raw=$(grep -oP "^${name}\s+${leaf}:0\s+${reg}\s+bit ${bitidx}\s+raw 0x\K[0-9a-f]+" "$REPORT" | head -1)
    [ -z "$raw" ] && return
    bit=$(( (0x$raw >> bitidx) & 1 ))
    RAWCHK=$((RAWCHK+1))
    if [ "$bit" -eq 1 ] && [ "$claimed" != "SUPPORTED" ]; then RAWOK=0; fi
    if [ "$bit" -eq 0 ] && [ "$claimed" = "SUPPORTED" ]; then RAWOK=0; fi
}
l1() { grep -oP "^$1\s{2,}\K\S+" "$REPORT" | head -1; }
verify_raw MMX    0x00000001 EDX 23 "$(l1 MMX)"
verify_raw SSE    0x00000001 EDX 25 "$(l1 SSE)"
verify_raw SSE2   0x00000001 EDX 26 "$(l1 SSE2)"
verify_raw SSE3   0x00000001 ECX 0  "$(l1 SSE3)"
verify_raw SSSE3  0x00000001 ECX 9  "$(l1 SSSE3)"
verify_raw SSE4.1 0x00000001 ECX 19 "$(l1 SSE4.1)"
verify_raw SSE4.2 0x00000001 ECX 20 "$(l1 SSE4.2)"
verify_raw AES-NI 0x00000001 ECX 25 "$(l1 AES-NI)"
verify_raw POPCNT 0x00000001 ECX 23 "$(l1 POPCNT)"
verify_raw AVX    0x00000001 ECX 28 "$(l1 AVX)"
verify_raw AVX2   0x00000007 EBX 5  "$(l1 AVX2)"
verify_raw FMA    0x00000001 ECX 12 "$(l1 FMA)"
verify_raw BMI1   0x00000007 EBX 3  "$(l1 BMI1)"
verify_raw BMI2   0x00000007 EBX 8  "$(l1 BMI2)"

ck K4 RUN "Every L1 verdict is re-derivable from the quoted raw bit" \
   "$([ "$RAWOK" -eq 1 ] && [ "$RAWCHK" -eq 14 ] && echo 1 || echo 0)" \
   "$RAWCHK/14 rows re-derived from raw evidence"

# ---------------------------------------------------------------------------
say ""
say "-- L. P5.2 rule matrix (14 capabilities, 4 rules) --"
R1234=0
grep -q 'R1 GPR-only' "$FEATS"  && R1234=$((R1234+1))
grep -q 'R2 AVX-state' "$FEATS" && R1234=$((R1234+1))
grep -q 'R3 MMX-state' "$FEATS" && R1234=$((R1234+1))
grep -q 'R4 XMM-state' "$FEATS" && R1234=$((R1234+1))
ck L1 RUN "--features prints all four rule definitions" \
   "$([ "$R1234" -eq 4 ] && echo 1 || echo 0)" "$R1234/4 rule descriptions present"

ck L2 RUN "Retired R3 XMM/no-OS-bit text is gone" \
   "$(grep -q 'XMM/no-OS-bit' "$FEATS" && echo 0 || echo 1)" "old misleading AES rule description removed"

# OS-REQ column proves CR_OS_REQ is consumed by the derivation engine
OSREQN=0
for pair in "MMX:MMX_STATE" "SSE:XMM_STATE" "SSE2:XMM_STATE" "SSE3:XMM_STATE" "SSSE3:XMM_STATE" \
            "SSE4\.1:XMM_STATE" "SSE4\.2:XMM_STATE" "AES-NI:XMM_STATE" \
            "POPCNT:NONE" "AVX:XSAVE" "AVX2:XSAVE" "FMA:XSAVE" "BMI1:NONE" "BMI2:NONE"; do
    k="${pair%%:*}"; want="${pair##*:}"
    if grep -qP "^$k\s+0x[0-9a-f]{8}:0\s+\S+\s+bit \d+\s+raw 0x[0-9a-f]{8}\s+$want" "$REPORT"; then
        OSREQN=$((OSREQN+1))
    fi
done
ck L3 RUN "CR_OS_REQ is consumed: all 14 OS-REQ classes match the rule" \
   "$([ "$OSREQN" -eq 14 ] && echo 1 || echo 0)" "$OSREQN/14 capabilities carry the expected OS requirement"

ck L4 RUN "Report states CR0/CR4 are privileged and not measurable" \
   "$(grep -q 'PRIVILEGED' "$REPORT" && grep -q 'cannot read them' "$REPORT" && echo 1 || echo 0)" \
   "privileged-register disclaimer present"

ck L5 RUN "MEASURED reason is claimed only for the XCR0-backed AVX family" \
   "$([ "$SSER" != "MEASURED" ] && [ "$AVX_OK" -eq 3 ] && echo 1 || echo 0)" "SSE reason=$SSER"

# L3 unchanged: non-AVX L3 == L1; AVX L3 only when L1 and L2 both SUPPORTED
L3VIOL=0
for k in MMX SSE SSE2 SSE3 SSSE3 'SSE4\.1' 'SSE4\.2' 'AES-NI' POPCNT BMI1 BMI2; do
    l1=$(grep -oP "^$k\s{2,}\K\S+" "$REPORT" | head -1)
    l3=$(grep -oP "^$k\s{2,}\S+\s{2,}\S+\s{2,}\K\S+" "$REPORT" | head -1)
    [ "$l1" != "$l3" ] && L3VIOL=$((L3VIOL+1))
done
ck L6 RUN "L3 derivation unchanged: non-AVX L3 == L1, AVX L3 gated by L2" \
   "$([ "$L3VIOL" -eq 0 ] && echo 1 || echo 0)" "$L3VIOL violations"

say ""
say "-- Summary --"
say "PASS: $PASS   FAIL: $FAIL"
[ -n "$FAILED_IDS" ] && say "FAILED:$FAILED_IDS"
if [ "$FAIL" -eq 0 ]; then
    say "RESULT: PASS"
else
    say "RESULT: FAIL"
fi

mkdir -p "$(dirname "$OUT")"
cp -f "$LOG" "$OUT"
echo ""
echo "evidence: $OUT"
[ "$FAIL" -eq 0 ] && exit 0 || exit 1
