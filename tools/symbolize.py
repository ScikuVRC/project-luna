"""Maps module-relative addresses (RVAs) of one exe to function names with
Windows' own dbghelp and the exe's PDB.

    python symbolize.py <exe> <pdb folder> < rvas.txt > names.tsv

Each input line is an RVA in hex (0x...); each output line is
"<rva>\t<function>+0x<offset>" (or "?" when no symbol covers it).
"""
import ctypes
import ctypes.wintypes as wt
import sys

BASE = 0x140000000
SYMOPT_UNDNAME = 0x2
SYMOPT_DEFERRED_LOADS = 0x4
SYMOPT_FAIL_CRITICAL_ERRORS = 0x200
SYMOPT_NO_PROMPTS = 0x80000
MAX_NAME = 1024


class SYMBOL_INFOW(ctypes.Structure):
    _fields_ = [
        ("SizeOfStruct", wt.ULONG),
        ("TypeIndex", wt.ULONG),
        ("Reserved", ctypes.c_ulonglong * 2),
        ("Index", wt.ULONG),
        ("Size", wt.ULONG),
        ("ModBase", ctypes.c_ulonglong),
        ("Flags", wt.ULONG),
        ("Value", ctypes.c_ulonglong),
        ("Address", ctypes.c_ulonglong),
        ("Register", wt.ULONG),
        ("Scope", wt.ULONG),
        ("Tag", wt.ULONG),
        ("NameLen", wt.ULONG),
        ("MaxNameLen", wt.ULONG),
        ("Name", wt.WCHAR * MAX_NAME),
    ]


def main() -> None:
    exe, pdb_dir = sys.argv[1], sys.argv[2]
    dbghelp = ctypes.WinDLL("dbghelp.dll")
    # (Not SYMOPT_DEFERRED_LOADS: with it, SymFromAddrW never loaded the PDB here.)
    dbghelp.SymSetOptions(SYMOPT_UNDNAME | SYMOPT_FAIL_CRITICAL_ERRORS | SYMOPT_NO_PROMPTS)
    handle = wt.HANDLE(0x5EED)  # any unique value: no live process is read
    if not dbghelp.SymInitializeW(handle, ctypes.c_wchar_p(pdb_dir), False):
        sys.exit("SymInitializeW failed")
    dbghelp.SymLoadModuleExW.restype = ctypes.c_ulonglong
    dbghelp.SymLoadModuleExW.argtypes = [wt.HANDLE, wt.HANDLE, ctypes.c_wchar_p, ctypes.c_wchar_p,
                                         ctypes.c_ulonglong, wt.DWORD, ctypes.c_void_p, wt.DWORD]
    if not dbghelp.SymLoadModuleExW(handle, None, exe, None, BASE, 0, None, 0):
        sys.exit(f"SymLoadModuleExW failed: {ctypes.GetLastError()}")
    dbghelp.SymFromAddrW.argtypes = [wt.HANDLE, ctypes.c_ulonglong, ctypes.POINTER(ctypes.c_ulonglong),
                                     ctypes.POINTER(SYMBOL_INFOW)]
    info = SYMBOL_INFOW()
    out = sys.stdout
    for line in sys.stdin:
        line = line.strip()
        if not line:
            continue
        rva = int(line, 16)
        # sizeof(SYMBOL_INFOW) in C, with its one-character Name: 88 bytes.
        info.SizeOfStruct = 88
        info.MaxNameLen = MAX_NAME
        disp = ctypes.c_ulonglong(0)
        if dbghelp.SymFromAddrW(handle, BASE + rva, ctypes.byref(disp), ctypes.byref(info)):
            out.write(f"{line}\t{info.Name}+0x{disp.value:x}\n")
        else:
            out.write(f"{line}\t?\n")


if __name__ == "__main__":
    main()
