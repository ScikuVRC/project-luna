import sys, collections
sys.path.insert(0, sys.argv[1])
from analyze_profile import Symbols
exe, pdb, prefix, root, depth = sys.argv[2], sys.argv[3], sys.argv[4], sys.argv[5], int(sys.argv[6])
files = sys.argv[7:]
syms = Symbols(exe, pdb)
paths = collections.Counter(); rooted = 0; work = 0
for path in files:
    ids = set()
    for line in open(path, encoding="utf-8", errors="replace"):
        if line.startswith("thread "):
            p = line.rstrip("\n").split(" ", 5)
            if len(p) > 5 and p[5].startswith(prefix): ids.add(p[1])
        elif line.startswith("stack "): break
    for line in open(path, encoding="utf-8", errors="replace"):
        if not line.startswith("stack "): continue
        _, tid, ph, cnt, frames = line.rstrip("\n").split(" ", 4)
        if tid not in ids: continue
        fr = [f for f in frames.split(";") if f]
        named = [syms.name(int(f.partition("+")[2], 16)) if f.startswith("victory-prof.exe+") else f.partition("+")[0] for f in fr]
        if named[0] in ("ntdll.dll", "KERNELBASE.dll") and any(("Condvar::wait" in x or "park" in x) for x in named[:6]): continue
        n = int(cnt); work += n
        named.reverse()
        if root not in named: continue
        rooted += n
        below = named[len(named) - 1 - named[::-1].index(root) + 1:]
        chain = []
        for x in below:
            if not chain or chain[-1] != x: chain.append(x)
        for d in range(1, depth + 1):
            key = tuple(chain[:d]) + ("(self)",) * max(0, d - len(chain))
            paths[(d, key)] += n
print(f"{prefix} work {work}; under {root}: {rooted} ({100*rooted/max(1,work):.1f}% of work)")
def show(prefix_k, d):
    kids = sorted([(k, v) for (dd, k), v in paths.items() if dd == d and k[:-1] == prefix_k], key=lambda kv: -kv[1])
    for k, v in kids[:9]:
        if v < 0.012 * work: break
        print(f"{'   ' * (d - 1)}{100 * v / work:5.1f}%  {k[-1][:100]}")
        if d < depth and k[-1] != "(self)": show(k, d + 1)
show((), 1)
