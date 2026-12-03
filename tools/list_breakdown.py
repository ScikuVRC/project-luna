import sys, collections
sys.path.insert(0, sys.argv[1])
from analyze_profile import Symbols
exe, pdb = sys.argv[2], sys.argv[3]
files = sys.argv[4:]
syms = Symbols(exe, pdb)
EXT = ("nvwgf2umx.dll", "win32u.dll", "D3D12Core.dll", "d3d12.dll", "ntdll.dll", "KERNELBASE.dll", "VCRUNTIME140.dll", "ucrtbase.dll", "KERNEL32.DLL", "nvgpucomp64.dll")
work = 0; ext_by_caller = collections.Counter(); incl = collections.Counter(); ext_total = collections.Counter(); top = collections.Counter()
for path in files:
    ids = set()
    for line in open(path, encoding="utf-8", errors="replace"):
        if line.startswith("thread "):
            p = line.rstrip("\n").split(" ", 5)
            if len(p) > 5 and p[5].startswith("victory-list"): ids.add(p[1])
        elif line.startswith("stack "): break
    for line in open(path, encoding="utf-8", errors="replace"):
        if not line.startswith("stack "): continue
        _, tid, ph, cnt, frames = line.rstrip("\n").split(" ", 4)
        if tid not in ids: continue
        fr = [f for f in frames.split(";") if f]
        named = [syms.name(int(f.partition("+")[2], 16)) if f.startswith("victory-prof.exe+") else f.partition("+")[0] for f in fr]
        if any("Condvar::wait" in x or "park" in x for x in named[:6]) and named[0] in ("ntdll.dll", "KERNELBASE.dll"): continue
        n = int(cnt); work += n
        ours = [x for x in named if x.startswith(("victory_gpu", "victory_shader", "victory_hle", "victory_formats"))]
        if named[0] in EXT:
            ext_total[named[0]] += n
            ext_by_caller[ours[0] if ours else "?"] += n
        for x in set(ours): incl[x] += n
        # the outermost few of ours: the list call being translated
        if len(ours) >= 3: top[ours[-3]] += n
print(f"translation work samples: {work}; in D3D12/driver/kernel/CRT: {sum(ext_total.values())} ({100*sum(ext_total.values())/work:.0f}%)")
print("== external time by the VIctory function that called it")
for k, v in ext_by_caller.most_common(18): print(f"  {100*v/work:5.1f}%  {k[:115]}")
print("== inclusive VIctory functions")
for k, v in incl.most_common(40): print(f"  {100*v/work:5.1f}%  {k[:115]}")
