"""Summarizes a VICTORY_PROFILE file for one thread: where its samples are,
by function (self: the innermost named frame; inclusive: anywhere on the
stack), with the exe's frames named from its PDB.

    python analyze_profile.py <profile.txt> <exe> <pdb folder> <thread name or id> [top]
"""
import collections
import ctypes
import ctypes.wintypes as wt
import re
import sys

BASE = 0x140000000


class SYMBOL_INFOW(ctypes.Structure):
    _fields_ = [("SizeOfStruct", wt.ULONG), ("TypeIndex", wt.ULONG), ("Reserved", ctypes.c_ulonglong * 2),
                ("Index", wt.ULONG), ("Size", wt.ULONG), ("ModBase", ctypes.c_ulonglong), ("Flags", wt.ULONG),
                ("Value", ctypes.c_ulonglong), ("Address", ctypes.c_ulonglong), ("Register", wt.ULONG),
                ("Scope", wt.ULONG), ("Tag", wt.ULONG), ("NameLen", wt.ULONG), ("MaxNameLen", wt.ULONG),
                ("Name", wt.WCHAR * 1024)]


class Symbols:
    def __init__(self, exe, pdb_dir):
        self.h = ctypes.WinDLL("dbghelp.dll")
        self.h.SymSetOptions(0x2 | 0x200 | 0x80000)
        self.p = wt.HANDLE(0x5EED)
        self.h.SymInitializeW(self.p, ctypes.c_wchar_p(pdb_dir), False)
        self.h.SymLoadModuleExW.restype = ctypes.c_ulonglong
        self.h.SymLoadModuleExW.argtypes = [wt.HANDLE, wt.HANDLE, ctypes.c_wchar_p, ctypes.c_wchar_p,
                                            ctypes.c_ulonglong, wt.DWORD, ctypes.c_void_p, wt.DWORD]
        self.h.SymLoadModuleExW(self.p, None, exe, None, BASE, 0, None, 0)
        self.h.SymFromAddrW.argtypes = [wt.HANDLE, ctypes.c_ulonglong, ctypes.POINTER(ctypes.c_ulonglong),
                                        ctypes.POINTER(SYMBOL_INFOW)]
        self.info = SYMBOL_INFOW()
        self.cache = {}

    def name(self, rva):
        if rva not in self.cache:
            self.info.SizeOfStruct = 88
            self.info.MaxNameLen = 1024
            disp = ctypes.c_ulonglong()
            ok = self.h.SymFromAddrW(self.p, BASE + rva, ctypes.byref(disp), ctypes.byref(self.info))
            self.cache[rva] = short(self.info.Name) if ok else f"exe+{rva:#x}"
        return self.cache[rva]


def short(name):
    # Generic arguments make names unreadable; keep the path and the function.
    out, depth = [], 0
    for ch in name:
        if ch == "<":
            depth += 1
        elif ch == ">":
            depth -= 1
        elif depth == 0:
            out.append(ch)
    s = "".join(out)
    return re.sub(r"::closure\$\d+|::impl\$\d+", "", s)


def main():
    path, exe, pdb_dir, want = sys.argv[1:5]
    top = int(sys.argv[5]) if len(sys.argv) > 5 else 40
    exe_mod = None
    syms = Symbols(exe, pdb_dir)
    ids = set()
    names = {}
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("thread "):
                parts = line.rstrip("\n").split(" ", 5)
                tid, start = parts[1], parts[2]
                tname = parts[5] if len(parts) > 5 else ""
                names[tid] = tname
                if want == tid or (tname and tname == want):
                    ids.add(tid)
                if exe_mod is None and start.split("+")[0].endswith(".exe"):
                    exe_mod = start.split("+")[0]
            elif line.startswith("stack "):
                break
    selfc, incl, phases = collections.Counter(), collections.Counter(), collections.Counter()
    waiting = collections.Counter()
    total = 0
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if not line.startswith("stack "):
                continue
            _, tid, phase, count, frames = line.rstrip("\n").split(" ", 4)
            if tid not in ids:
                continue
            n = int(count)
            total += n
            phases[phase] += n
            named = []
            for fr in frames.split(";"):
                mod, _, off = fr.partition("+")
                if mod == exe_mod and off:
                    named.append(syms.name(int(off, 16)))
                else:
                    named.append(mod)
            if not named:
                continue
            # Self: the innermost frame of ours (system frames say "waits in").
            top_mod = named[0]
            if top_mod in ("ntdll.dll", "KERNELBASE.dll", "kernel32.dll", "KERNEL32.DLL", "win32u.dll"):
                inner = next((x for x in named if not x.endswith((".dll", ".DLL"))), top_mod)
                selfc[f"[in {top_mod}] under {inner}"] += n
                waiting[inner] += n
            else:
                selfc[top_mod] += n
            for x in set(named):
                incl[x] += n
    print(f"thread(s) {sorted(ids)} {[names[i] for i in sorted(ids)]}: {total} samples; phases {dict(phases)}")
    print(f"\n== self (innermost), top {top}")
    for k, v in selfc.most_common(top):
        print(f"{100 * v / total:6.2f}%  {v:7d}  {k}")
    print(f"\n== inclusive (anywhere on the stack), top {top}")
    for k, v in incl.most_common(top):
        print(f"{100 * v / total:6.2f}%  {v:7d}  {k}")


if __name__ == "__main__":
    main()


def tree(path, exe, pdb_dir, want, root, depth=3, top=12, min_share=0.01):
    """Below `root` on `want`'s stacks: the children, level by level."""
    syms = Symbols(exe, pdb_dir)
    ids, exe_mod = set(), None
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if line.startswith("thread "):
                parts = line.rstrip("\n").split(" ", 5)
                if parts[1] == want or (len(parts) > 5 and parts[5] == want):
                    ids.add(parts[1])
                if exe_mod is None and parts[2].split("+")[0].endswith(".exe"):
                    exe_mod = parts[2].split("+")[0]
            elif line.startswith("stack "):
                break
    paths = collections.Counter()
    rooted = 0
    with open(path, encoding="utf-8", errors="replace") as f:
        for line in f:
            if not line.startswith("stack "):
                continue
            _, tid, phase, count, frames = line.rstrip("\n").split(" ", 4)
            if tid not in ids:
                continue
            named = []
            for fr in frames.split(";"):
                mod, _, off = fr.partition("+")
                named.append(syms.name(int(off, 16)) if mod == exe_mod and off else mod)
            named.reverse()  # outermost first
            if root not in named:
                continue
            n = int(count)
            rooted += n
            below = named[len(named) - 1 - named[::-1].index(root) + 1:]
            # collapse repeats of one name in a row (recursion, inlined helpers)
            chain = []
            for x in below:
                if not chain or chain[-1] != x:
                    chain.append(x)
            for d in range(1, depth + 1):
                key = tuple(chain[:d]) if len(chain) >= d else tuple(chain) + ("(self)",) * (d - len(chain))
                paths[(d, key)] += n
    print(f"under {root}: {rooted} samples")

    def show(prefix, d):
        kids = [(k, v) for (dd, k), v in paths.items() if dd == d and k[:-1] == prefix]
        kids.sort(key=lambda kv: -kv[1])
        for k, v in kids[:top]:
            if v < min_share * rooted:
                break
            print(f"{'    ' * (d - 1)}{100 * v / rooted:6.2f}%  {k[-1]}")
            if d < depth and k[-1] != "(self)":
                show(k, d + 1)

    show((), 1)
