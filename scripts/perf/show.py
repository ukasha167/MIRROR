import json,sys,glob,collections
for name in sys.argv[2:]:
    F=sorted(glob.glob(name)); D=[json.load(open(f)) for f in F]; tot=sum(d["total_ms"] for d in D); print("=====",name,len(D),"traces, ms per trace",round(tot/max(1,len(D))))
    for k in ("threads","binaries","self","nearest_mirror","inclusive"):
        c=collections.Counter()
        for d in D:
            for a,b,_ in d[k]: c[a]+=b
        n=int(sys.argv[1]); rows=[(a,b) for a,b in c.most_common() if k!="inclusive" or "[Mirror]" in a][: n if k not in("threads","binaries") else 9]; print("--",k)
        for a,b in rows: print(f"  {100*b/tot:5.1f}%  {a[:150]}")
