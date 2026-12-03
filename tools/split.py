import re,sys,json,glob,os
d=sys.argv[1]
s=json.load(open(os.path.join(d,'summary.json'),encoding='utf-8-sig'))
log=[f for f in glob.glob(os.path.join(d,'victory-nvidia-play-*.log'))][0]
a,b=s['route_start_utc'],s['route_end_utc']
keys={'total':r'submitting thread: ([\d.]+) ms','watch':r'([\d.]+) asking the write watch','steps':r'([\d.]+) in the lists. steps','refresh':r'refreshes ([\d.]+) in','cardcopies':r'([\d.]+) for copies in the card','planning':r'([\d.]+) planning steps','records':r'([\d.]+) the heaps. records and what is swept','records_end':r'at the end ([\d.]+) waiting for the heaps','after':r'after the sending ([\d.]+)'}
acc={k:[] for k in keys}; extra=[]
for line in open(log,encoding='utf-8',errors='replace'):
    m=re.match(r'\d{4}-\d\d-\d\dT(\d\d:\d\d:\d\d)',line)
    if not m or not (a<=m.group(1)<=b): continue
    if 'preparing per frame, the submitting thread' in line:
        for k,p in keys.items():
            x=re.search(p,line)
            if x: acc[k].append(float(x.group(1)))
    elif 'VICTORY_SPANS_QUICK=1' in line: extra.append(line[line.find('writes of'):][:200].strip())
print(os.path.basename(d), {k:round(sum(v)/len(v),2) for k,v in acc.items() if v}, 'n=',len(acc['total']))
for e in extra[-2:]: print('  ',e)
