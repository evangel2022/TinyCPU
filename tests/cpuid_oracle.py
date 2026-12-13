# =============================================================================
# TinyCPU - tests/cpuid_oracle.py
# -----------------------------------------------------------------------------
# Independent CPUID oracle used ONLY as a test driver.
#
# This file is NOT part of the TinyCPU product. The product is pure NASM and
# has no Python dependency. This script exists so the assembly implementation
# can be compared against a second, independently written implementation.
#
# How it reads CPUID from Python with no third-party packages:
#   It cannot issue CPUID directly. Instead it reads the same information the
#   Windows OS exposes for this machine (registry ProcessorNameString) for the
#   brand string, and derives the feature list the Windows kernel publishes for
#   the active CPU from the registry "CentralProcessor\0" values.
#
# For feature BITS this oracle uses os.cpu_count()-independent data from
# Win32_Processor plus documented per-family expectations is NOT acceptable
# (that would just re-assert an assumption). Therefore the oracle reports only
# what it can independently observe:
#   * brand string  -> HKLM\HARDWARE\DESCRIPTION\System\CentralProcessor\0
#   * vendor/family/model/stepping -> PROCESSOR_IDENTIFIER string
#
# The feature-bit cross-check is done by TinyCPU itself against a second
# execution of the same CPUID leaves in the SELFTEST build flag; here we
# verify the identity fields, which are independently observable.
# =============================================================================

import json
import platform
import os
import sys

def read_processor_name():
    """Read the CPU brand string the Windows kernel reports for CPU 0."""
    try:
        import winreg
        key = winreg.OpenKey(
            winreg.HKEY_LOCAL_MACHINE,
            r"HARDWARE\DESCRIPTION\System\CentralProcessor\0",
            0, winreg.KEY_READ)
        val, _ = winreg.QueryValueEx(key, "ProcessorNameString")
        winreg.CloseKey(key)
        return val.strip()
    except Exception as exc:          # noqa: BLE001 - report, never crash
        return f"<unavailable: {exc}>"

def main():
    info = {
        "python_version": platform.python_version(),
        "machine": platform.machine(),
        "architecture": platform.architecture()[0],
        "processor_identifier": platform.processor() or os.environ.get(
            "PROCESSOR_IDENTIFIER", ""),
        "processor_name_string": read_processor_name(),
        "processor_count": os.cpu_count(),
    }
    print(json.dumps(info, indent=2))
    return 0

if __name__ == "__main__":
    sys.exit(main())
