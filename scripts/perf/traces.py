# Summarise GPU, disk and CPU-counter traces. Usage: traces.py gpu|io|counters trace -> json beside the trace
import sys,json,subprocess,collections,os,xml.etree.ElementTree as ET,tempfile
def rows(trace,schema):
    f=tempfile.NamedTemporaryFile(suffix=".xml",delete=False,dir=os.environ.get("TMPDIR","/tmp")).name
    subprocess.run(["xctrace","export","--input",trace,"--xpath",f'/trace-toc/run[@number="1"]/data/table[@schema="{schema}"]',"--output",f],capture_output=True)
    ids={};cols=[]
    try:
        for ev,e in ET.iterparse(f):
            if e.tag=="schema": cols=[c.findtext("mnemonic") for c in e.iter("col")]
            if e.tag=="row":
                for x in e.iter():
                    if x.get("id"): ids[x.get("id")]=(x.get("fmt"),x.text)
                yield dict(zip(cols,[ids.get(c.get("ref"),(None,None)) if c.get("ref") else (c.get("fmt"),c.text) for c in e])); e.clear()
    finally: os.unlink(f)
n=lambda v: float(v[1]) if v and v[1] else 0.0
name=lambda v:(v[0] or "?").split(" (")[0] if v else "?"
kind,t=sys.argv[1:3]; out={"trace":t}
if kind=="gpu":
    d=collections.Counter();c=collections.Counter();lat=collections.Counter();lo=1e30;hi=0
    for r in rows(t,"metal-gpu-intervals"):
        lo=min(lo,n(r["start"]));hi=max(hi,n(r["start"])+n(r["duration"]))
        if n(r.get("event-depth"))>0: continue
        k=(name(r["process"]),r["channel-name"][0] or "?"); d[k]+=n(r["duration"]);c[k]+=1;lat[k]+=n(r["start-latency"])
    s=(hi-lo)/1e9; out.update(seconds=s,rows=[[*k,round(v/1e7/s,3),round(c[k]/s,1),round(v/c[k]/1e3,1),round(lat[k]/c[k]/1e3,1)] for k,v in d.most_common(14)])
if kind=="io":
    d=collections.Counter();c=collections.Counter();b=collections.Counter()
    for r in rows(t,"FsSyscall"):
        if name(r["process"])!="Mirror": continue
        k=r["syscall"][0]; d[k]+=n(r["duration"]);c[k]+=1;b[k]+=max(0,n(r.get("return"))) if "read" in (k or "") or "write" in (k or "") else 0
    out["syscalls"]=[[k,c[k],round(d[k]/1e6,2),round(b[k]/1e6,2)] for k,_ in c.most_common(14)]
    first=None;agg=collections.Counter();cnt=collections.Counter()
    for r in rows(t,"DiskIoRoutines"):
        first=first or {k:v[0] for k,v in r.items()}
        out.setdefault("diskcols",list(r)); p=name(r.get("process")); op=str((r.get("operation") or r.get("type") or r.get("io-operation") or ("?",))[0])
        cnt[(p,op)]+=1; agg[(p,op)]+=n(r.get("size") or r.get("bytes") or r.get("io-size"))
    out["disk"]=[[*k,v,round(agg[k]/1e6,2)] for k,v in cnt.most_common(10)];out["sample"]=first
    a=collections.Counter()
    for r in rows(t,"DetectedFsAntipatterns"):
        if "Mirror" in str(r.get("process")): a[" | ".join(str(v[0])[:70] for k,v in r.items() if k not in("start","timestamp","duration","process","thread","backtrace"))[:200]]+=1
    out["anti"]=a.most_common(8)
if kind=="counters":
    d=collections.defaultdict(float);w=collections.defaultdict(float)
    for r in rows(t,"MetricAggregationForProcess"):
        if name(r["process"])!="Mirror": continue
        k=r["metric-name"][0]; d[k]+=n(r["metric-value-int"]); w[k]+=n(r["metric-value-double"])
    cyc=d.get("cycle",0); cn=sum(1 for _ in [0]); out["int"]={k:round(v) for k,v in d.items()}; tot=sum(w[k] for k in w if k not in("cycle",)) ; out["double"]={k:round(v,2) for k,v in w.items()}
json.dump(out,open(t.replace(".trace","."+kind+".json"),"w")); print(t,"ok")
