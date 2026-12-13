#!/usr/bin/env bash
# =============================================================================
# TinyCPU - scripts/build-linux.sh
# -----------------------------------------------------------------------------
# Build the Linux x86-64 ELF64 executable.
#
# MUST be run inside WSL2 Ubuntu on its native ext4 filesystem, not on /mnt/e:
# /mnt/e is a 9p drvfs mount without the "metadata" option, so Unix permission
# bits and ownership are not persisted there.
#
# Pipeline:
#   copy sources -> /home/user/TinyCPU-P3/src
#   nasm -f elf64          each module -> .o
#   ld -m elf_x86_64 -static -nostdlib -e _start -> tinycpu
#   verify with file / readelf
#   copy the artifact back to the Windows project
#
# Usage:
#   bash scripts/build-linux.sh            # build only
#   bash scripts/build-linux.sh --keep     # keep previous objects (no clean)
#
# Exit codes: 0 success, non-zero failure.
# =============================================================================

set -u
set -o pipefail

# ---------------------------------------------------------------------------
# Paths
# ---------------------------------------------------------------------------
WIN_PROJECT="/mnt/e/AI-Apps/TinyCPU"
BUILD_ROOT="/home/user/TinyCPU-P3"
SRC_DIR="${BUILD_ROOT}/src"
OBJ_DIR="${BUILD_ROOT}/obj"
OUT_DIR="${BUILD_ROOT}/out"
OUT_NAME="tinycpu"
OUT_PATH="${OUT_DIR}/${OUT_NAME}"

NASM_BIN="nasm"
LD_BIN="ld"

# Modules required for the Linux link.
# NOTE: win_output.asm and main.asm are deliberately EXCLUDED - they are the
# Windows platform layer and must never enter the Linux binary.
MODULES="cpuid cpu_info features report linux_output linux_main"

LOG_FILE=""

# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
say() { printf '%s\n' "$*"; }
log() { printf '%s\n' "$*" | tee -a "$LOG_FILE"; }
die() { log "ERROR: $*"; exit 1; }

START_TS=$(date '+%Y-%m-%d %H:%M:%S %z')

# ---------------------------------------------------------------------------
# Preconditions
# ---------------------------------------------------------------------------
if [ ! -d "$WIN_PROJECT" ]; then
    say "ERROR: cannot see project directory at $WIN_PROJECT"
    say "       Is this running inside WSL2 with /mnt/e available?"
    exit 1
fi

mkdir -p "$BUILD_ROOT" "$SRC_DIR" "$OBJ_DIR" "$OUT_DIR" || die "cannot create build dirs"
mkdir -p "${WIN_PROJECT}/reports/P3" || die "cannot create reports/P3"
LOG_FILE="${WIN_PROJECT}/reports/P3/BUILD-LOG.txt"

{
say "==========================================================================="
say "TinyCPU Linux build"
say "Started : ${START_TS}"
say "Build root (native ext4) : ${BUILD_ROOT}"
say "Windows project          : ${WIN_PROJECT}"
say "==========================================================================="
say ""
} | tee "$LOG_FILE"

# ---------------------------------------------------------------------------
# Toolchain
# ---------------------------------------------------------------------------
log "-- Toolchain --"
NASM_PATH=$(command -v "$NASM_BIN" 2>/dev/null || true)
[ -n "$NASM_PATH" ] || die "nasm not found"
LS_PATH=$(command -v "$LD_BIN" 2>/dev/null || true)
[ -n "$LS_PATH" ] || die "ld not found"

log "  nasm : ${NASM_PATH} -> $(${NASM_BIN} -v 2>&1)"
log "  ld   : ${LS_PATH} -> $(${LD_BIN} --version 2>&1 | head -n 1)"
log "  uname: $(uname -m) / $(uname -r)"
log "  fs   : $(stat -f -c %T "$BUILD_ROOT" 2>/dev/null || echo unknown)"
log ""

# ---------------------------------------------------------------------------
# Stage sources (copy from the Windows project; never build on /mnt/e)
# ---------------------------------------------------------------------------
log "-- Staging sources (Windows project -> native ext4) --"
for f in shared.inc cpuid.asm cpu_info.asm features.asm report.asm linux_output.asm linux_main.asm; do
    src="${WIN_PROJECT}/src/${f}"
    [ -f "$src" ] || die "missing source: $src"
    cp -f "$src" "${SRC_DIR}/${f}" || die "copy failed: $f"
    printf '  staged %-18s (%s bytes)\n' "$f" "$(stat -c %s "${SRC_DIR}/${f}")" | tee -a "$LOG_FILE"
done
# win_output.asm / main.asm are intentionally NOT copied.
log "  (win_output.asm and main.asm are Windows-only and are NOT staged)"
log ""

# ---------------------------------------------------------------------------
# Clean
# ---------------------------------------------------------------------------
if [ "${1:-}" != "--keep" ]; then
    rm -f "${OBJ_DIR}"/*.o "${OUT_PATH}" 2>/dev/null || true
fi

# ---------------------------------------------------------------------------
# Assemble
# ---------------------------------------------------------------------------
log "-- Step 1: NASM assemble (elf64) --"
for m in $MODULES; do
    src="${SRC_DIR}/${m}.asm"
    obj="${OBJ_DIR}/${m}.o"
    out=$("${NASM_BIN}" -f elf64 -I "${SRC_DIR}/" -o "$obj" "$src" 2>&1)
    rc=$?
    if [ -n "$out" ]; then log "  nasm: $out"; fi
    if [ $rc -ne 0 ]; then
        log "NASM FAILED for ${m}.asm (exit ${rc})"
        exit 1
    fi
    printf '  OK  %-16s %s bytes\n' "${m}.o" "$(stat -c %s "$obj")" | tee -a "$LOG_FILE"
done
log ""

# ---------------------------------------------------------------------------
# Link
# ---------------------------------------------------------------------------
log "-- Step 2: link static ELF64 (no libc) --"
LINK_CMD=(
    "${LD_BIN}"
    -m elf_x86_64
    -static
    -nostdlib
    --build-id=none
    -e _start
    -o "${OUT_PATH}"
    "${OBJ_DIR}/cpuid.o"
    "${OBJ_DIR}/cpu_info.o"
    "${OBJ_DIR}/features.o"
    "${OBJ_DIR}/report.o"
    "${OBJ_DIR}/linux_output.o"
    "${OBJ_DIR}/linux_main.o"
)
log "  ${LINK_CMD[*]}"
link_out=$("${LINK_CMD[@]}" 2>&1)
rc=$?
if [ -n "$link_out" ]; then log "  ld: $link_out"; fi
if [ $rc -ne 0 ]; then
    log "LINK FAILED (exit ${rc})"
    exit 1
fi
[ -f "$OUT_PATH" ] || die "ld reported success but $OUT_PATH is missing"

chmod +x "$OUT_PATH" 2>/dev/null || true
fsize=$(stat -c %s "$OUT_PATH")
fhash=$(sha256sum "$OUT_PATH" | cut -d' ' -f1)
log "  OK  ${OUT_NAME}  (${fsize} bytes)"
log "  SHA256: ${fhash}"
log ""

# ---------------------------------------------------------------------------
# Structural verification
# ---------------------------------------------------------------------------
log "-- Step 3: ELF structure verification --"
log "  \$ file ${OUT_NAME}"
file "$OUT_PATH" | sed 's/^/    /' | tee -a "$LOG_FILE"

log "  \$ readelf -h (selected)"
readelf -h "$OUT_PATH" | grep -E 'Class:|Data:|Machine:|Type:|Entry point|Number of program headers' | sed 's/^/    /' | tee -a "$LOG_FILE"

log "  \$ readelf -l (interpreter check)"
if readelf -l "$OUT_PATH" | grep -q 'INTERP'; then
    log "    INTERP segment PRESENT - unexpected"
else
    log "    no INTERP segment (no dynamic interpreter) - OK"
fi

log "  \$ readelf -d (dynamic section check)"
if readelf -d "$OUT_PATH" 2>&1 | grep -q 'There is no dynamic section'; then
    log "    no dynamic section - OK"
else
    log "    dynamic section content:"
    readelf -d "$OUT_PATH" 2>&1 | sed 's/^/      /' | tee -a "$LOG_FILE"
fi
log ""

# ---------------------------------------------------------------------------
# Publish artifact back to the Windows project
# ---------------------------------------------------------------------------
log "-- Step 4: publish artifact to project dist/ --"
DIST_DIR="${WIN_PROJECT}/dist/linux-x86_64"
mkdir -p "$DIST_DIR" || die "cannot create ${DIST_DIR}"
cp -f "$OUT_PATH" "${DIST_DIR}/${OUT_NAME}" || die "cannot copy artifact back"
chmod +x "${DIST_DIR}/${OUT_NAME}" 2>/dev/null || true
pub_size=$(stat -c %s "${DIST_DIR}/${OUT_NAME}")
pub_hash=$(sha256sum "${DIST_DIR}/${OUT_NAME}" | cut -d' ' -f1)
log "  published: ${DIST_DIR}/${OUT_NAME}"
log "  size     : ${pub_size} bytes"
log "  SHA256   : ${pub_hash}"
log ""
log "BUILD SUCCESS"
log "Finished: $(date '+%Y-%m-%d %H:%M:%S %z')"

exit 0
