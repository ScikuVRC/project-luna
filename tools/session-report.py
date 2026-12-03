# One play session's log in brief: settings, gameplay frame rate, long frames,
# memory at start and end, pipeline compiles and the waits for them, warnings.
#   python -I session-report.py <victory-nvidia-play-*.log>
import collections, re, sys

path = sys.argv[1]
FPS = re.compile(r'T(\d\d:\d\d:\d\d)\.\d+Z  INFO victory_gpu::host: ([0-9.]+) fps, ([0-9.]+) ms/frame \(([0-9.]+) preparing: copies ([0-9.]+) ms ([0-9.]+) MB.*?(\d+) draws/frame')
MEM = re.compile(r'T(\d\d:\d\d:\d\d)\.\d+Z .*memory now: committed (\d+) MB, the card.s own (\d+) MB in use of a budget of (\d+) MB, the PC.s shared with the card (\d+) MB')
PROC = re.compile(r'T(\d\d:\d\d:\d\d)\.\d+Z .*compile memory: process (\d+) MB private, (\d+) MB in memory; the PC has (\d+) MB free')
TIMES = re.compile(r'T(\d\d:\d\d:\d\d)\.\d+Z .*frame times: (\d+) frames, median ([0-9.]+) ms, p95 ([0-9.]+), p99 ([0-9.]+), longest ([0-9.]+)')
WAIT = re.compile(r'T(\d\d:\d\d:\d\d)\.\d+Z .*a pass over the screen was waited for .*? ms=(\d+) made=(\w+)')
MADE = re.compile(r'host pipelines all made made=(\d+) loaded=(\d+)')
fps, mem, proc, times, waits, warns = [], [], [], [], [], collections.Counter()
made = None
first = last = None
head = ''
for i, line in enumerate(open(path, encoding='utf-8', errors='replace')):
    if i == 0:
        head = line
    m = re.match(r'\d{4}-\d\d-\d\dT(\d\d:\d\d:\d\d)', line)
    if m:
        first = first or m.group(1)
        last = m.group(1)
    if (x := FPS.search(line)):
        fps.append((x.group(1), float(x.group(2)), float(x.group(3)), float(x.group(5)), float(x.group(6)), int(x.group(7))))
    elif (x := MEM.search(line)):
        mem.append(tuple([x.group(1)] + [int(v) for v in x.groups()[1:]]))
    elif (x := PROC.search(line)):
        proc.append(tuple([x.group(1)] + [int(v) for v in x.groups()[1:]]))
    elif (x := TIMES.search(line)):
        times.append((x.group(1), float(x.group(6))))
    elif (x := WAIT.search(line)):
        waits.append((x.group(1), int(x.group(2)), x.group(3)))
    if (x := MADE.search(line)):
        made = (int(x.group(1)), int(x.group(2)))
    if ' WARN ' in line:
        warns[re.sub(r'\d+', 'N', line.split(' WARN ', 1)[1].strip())[:90]] += 1
sets = dict(re.findall(r'(VICTORY_MENU_(?:CONSOLE|DLSS|FRAMEGEN|FPS))=(\S+)', head))
exe = re.search(r'command line line="[^"]*\\([^"\\]+)"', open(path, encoding='utf-8', errors='replace').read(200000))
print(f'{path.split(chr(92))[-1]}: {first} to {last} UTC; {exe.group(1) if exe else "?"}; {sets}')
g = [x for x in fps if x[5] > 800]
if g:
    v = sorted(x[1] for x in g)
    print(f'gameplay: {len(g)} five-second lines ({len(g) * 5 / 60:.1f} min); fps median {v[len(v) // 2]:.1f}, '
          f'slowest tenth {v[len(v) // 10]:.1f}, lowest {v[0]:.1f}; lines at 30+: {sum(x >= 30 for x in v) * 100 // len(v)}%; '
          f'copies median {sorted(x[4] for x in g)[len(g) // 2]:.0f} MB a frame')
else:
    print('no gameplay yet (no line over 800 draws a frame)')
long_ = sorted((x for x in times if x[1] > 500), key=lambda x: -x[1])[:6]
print('frames over 0.5 s:', [(t, round(ms)) for t, ms in long_] or 'none')
if waits:
    print(f'screen passes waited for their pipeline: {len(waits)}, {sum(w[1] for w in waits) / 1e3:.1f} s in all, longest {max(w[1] for w in waits)} ms')
if made:
    print(f'pipelines: {made[0]} compiled this session, {made[1]} loaded from the cache')
for name, rows in (('memory (committed, card, budget, shared MB)', mem), ('process (private, in memory, PC free MB)', proc)):
    if rows:
        print(f'{name}: start {rows[0][1:]} -> end {rows[-1][1:]}')
print('warnings:', sum(warns.values()))
for k, n in warns.most_common(8):
    print(f'   {n:4d}  {k}')
