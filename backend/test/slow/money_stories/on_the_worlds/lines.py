import re,sys
seen={}
for f in sys.argv[1:]:
    L=open(f).read().split('\n')
    for i in range(0,len(L)-1,2):
        who,n,sh=L[i].split(' | ',2)
        k=re.sub(r'\b(# h # min|# h|# min|# credits?)\b','DUR',sh); k=re.sub(r'# (Jan|Feb|Mar|Apr|May|Jun|Jul|Aug|Sep|Oct|Nov|Dec)\b( #)?','DATE',k); k=re.sub(r'\b[A-Z0-9#]{4,}\b(?=[: ,.])',lambda m:m.group(0) if m.group(0) in('DATE','NAME','TIME') else 'CODE',k)
        k=re.sub(r'(NAME(, | and )?)+','NAME',k)
        s=seen.setdefault(k,[0,set(),L[i+1].strip()]); s[0]+=int(n); s[1].add(who)
for k,(n,w,e) in sorted(seen.items()): print(n,'|',', '.join(sorted(w))[:90],'|',k,'||',e)
