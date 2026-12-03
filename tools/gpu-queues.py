# The game's GPU work from a WPR GPU trace (xperf -a dumper of the DxgKrnl
# provider, QueuePacket and DmaPacket lines only): per context (queue) the
# command buffers submitted, how long the context had work, and its idle gaps;
# all contexts together; presents.
#   python -I gpu-queues.py <packets.txt> [process name]
import collections, sys

path = sys.argv[1]
want = sys.argv[2] if len(sys.argv) > 2 else 'victory.exe'
TYPES = {0: 'render', 1: 'deferred', 2: 'system', 3: 'flip', 4: 'wait', 5: 'signal', 6: 'device', 7: 'software', 8: 'paging'}
starts, stops = {}, {}
kind, present = {}, set()
for line in open(path, encoding='utf-8', errors='replace'):
    f = [x.strip() for x in line.split(',')]
    if len(f) < 12 or want not in f[2]:
        continue
    ts = float(f[1])
    p = f[9:]
    if f[0].endswith('QueuePacket/win:Start'):
        if len(p) >= 10:  # a command buffer: hContext, PacketType, SubmitSequence, ... bPresent ...
            key = (p[0], p[2])
            starts[key] = ts
            kind[key] = TYPES.get(int(p[1]), p[1])
            if p[6] in ('1', 'true'):
                present.add(key)
        elif len(p) >= 7:  # a wait or signal: hContext, SubmitSequence, Flags, hSyncObject, ...
            key = (p[0], p[1])
            starts[key] = ts
            kind[key] = 'sync'
    elif f[0].endswith('QueuePacket/win:Stop') and len(p) >= 3:
        stops[(p[0], p[2])] = ts

by_ctx = collections.defaultdict(list)
for key, t0 in starts.items():
    t1 = stops.get(key)
    if t1 is not None and t1 >= t0:
        by_ctx[key[0]].append((t0, t1, kind[key], key in present))
if not by_ctx:
    print('no packets of', want)
    sys.exit()
lo = min(t0 for v in by_ctx.values() for t0, _, _, _ in v)
hi = max(t1 for v in by_ctx.values() for _, t1, _, _ in v)
span = (hi - lo) / 1e3
frames = sum(1 for v in by_ctx.values() for *_, pr in v if pr)
print(f'{want}: {span:.0f} ms traced, {frames} presents ({frames / span * 1e3:.1f} a second)')


def busy(intervals):
    """Union length of intervals (ms) and the idle gaps between them."""
    iv = sorted(intervals)
    total, gaps, (cs, ce) = 0.0, [], iv[0]
    for s, e in iv[1:]:
        if s > ce:
            total += ce - cs
            gaps.append(s - ce)
            cs, ce = s, e
        else:
            ce = max(ce, e)
    total += ce - cs
    return total / 1e3, [g / 1e3 for g in gaps]


every = []
print('\nper context (queue): packets by kind; time with work queued; idle gaps')
for ctx, v in sorted(by_ctx.items(), key=lambda kv: -len(kv[1])):
    kinds = collections.Counter(k for _, _, k, _ in v)
    work = [(a, b) for a, b, k, _ in v if k not in ('sync', 'wait', 'signal')]
    if not work:
        continue
    every += work
    b, gaps = busy(work)
    gaps.sort()
    big = [g for g in gaps if g >= 1.0]
    print(f'  {ctx}: {dict(kinds)}; work queued {b:.0f} ms of {span:.0f} ({b / span * 100:.0f}%); '
          f'gaps {len(gaps)}, of them {len(big)} of 1 ms or more totalling {sum(big):.0f} ms, longest {gaps[-1] if gaps else 0:.1f} ms')
b, gaps = busy(every)
gaps.sort()
big = [g for g in gaps if g >= 1.0]
print(f'\nall contexts: some work queued {b:.0f} ms of {span:.0f} ({b / span * 100:.0f}%); none queued {span - b:.0f} ms '
      f'({(span - b) / max(frames, 1):.1f} ms a frame); gaps of 1 ms or more: {len(big)}, {sum(big):.0f} ms, longest {gaps[-1] if gaps else 0:.1f} ms')
lat = sorted((t1 - t0) / 1e3 for v in by_ctx.values() for t0, t1, k, _ in v if k == 'render')
if lat:
    print(f'render packets: {len(lat)} ({len(lat) / max(frames, 1):.0f} a frame); submit-to-done median {lat[len(lat) // 2]:.2f} ms, p90 {lat[int(len(lat) * .9)]:.2f}, max {lat[-1]:.1f}')
