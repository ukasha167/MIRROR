# Writes summary.csv (every scenario, mean/min/max over passes) and tables.md for the report.
import os,json,csv,collections,statistics as st
from place import OUT
os.chdir(OUT)
W=json.load(open("windows.json")); g=collections.defaultdict(list)
for w in W:
    if w["scenario"].startswith("check_"): continue
    r=w["run"].rsplit("-",1)[0] if w["run"][-1].isdigit() else w["run"]
    s=w["scenario"]
    old = r.startswith("steady-") and "scroll" in s or s=="scroll_while_sending"
    g[(r,s,"old driver" if old else "")].append(w)
def col(w):
    M=w["mac"].get("Mirror",{}); P=w.get("phone",{}); F=w.get("frames",{}); G=w.get("gpu",{}); ws=w.get("ws",{}); m=w.get("phone_mem",{}); n=w.get("net_mbit",{})
    return dict(mirror_cpu=M.get("cpu"),mirror_sys=M.get("sys"),mirror_mcycles_s=M.get("mcyc"),mirror_mb=M.get("foot"),mirror_mb_peak=M.get("foot_max"),wakeups_s=M.get("wake"),switches_s=M.get("csw"),syscalls_s=M.get("sysc"),read_kb_s=M.get("rd_kb"),write_kb_s=M.get("lwr_kb"),
      windowserver_cpu=ws.get("WindowServer"),decoder_cpu=w["mac"].get("VTDecoderXPCService",{}).get("cpu"),decoder_mb=w["mac"].get("VTDecoderXPCService",{}).get("foot"),adb_cpu=w["mac"].get("adb",{}).get("cpu"),
      mirror_gpu=G.get("Mirror"),windowserver_gpu=G.get("WindowServer"),mac_watt=w.get("smc_system"),
      pictures_s=F.get("pictures_per_s"),commits_s=F.get("commits_per_s"),missed_pct=F.get("missed_pct"),gap_p99_ms=F.get("gap_p99_ms"),gap_max_ms=F.get("gap_max_ms"),
      phone_scrcpy=P.get("scrcpy"),phone_helper=P.get("dev.mirror.helper"),phone_surfaceflinger=P.get("surfaceflinger"),phone_codec=P.get("samsung.hardware.media.c2@1.2-service"),phone_adbd=P.get("adbd"),phone_helper_mb=m.get("dev.mirror.helper"),phone_scrcpy_mb=m.get("scrcpy"),phone_mw=(sum(w["rails_mw"].values()) if w.get("rails_mw") else None),
      net_mbit=max([v for k,v in n.items()] or [0]))
R={}
cols=None
with open("summary.csv","w") as f:
    o=None
    for k in sorted(g):
        C=[col(w) for w in g[k]]; row=dict(run=k[0],scenario=k[1],note=k[2],passes=len(C)); R[k]={}
        for c in C[0]:
            v=[x[c] for x in C if x[c] is not None]
            for n,fn in (("",st.mean),("_min",min),("_max",max)): row[c+n]=round(fn(v),3) if v else ""
            R[k][c]=(st.mean(v),min(v),max(v)) if v else None
        if not o: o=csv.DictWriter(f,row.keys()); o.writeheader()
        o.writerow(row)
def t(keys,cs,names):
    out=["| "+" | ".join(["Scenario"]+names)+" |","|"+" --- |"*(len(cs)+1)]
    for k in keys:
        for kk in R:
            if kk[0]==k[0] and kk[1]==k[1] and not(k[0].startswith("steadyb") and kk[2]): break
        else: continue
        v=R[kk]; f=lambda c:"" if not v.get(c) else (f"{v[c][0]:.0f}" if c.endswith("_mb") or "mb" in c or c in("commits_s","phone_mw") else f"{v[c][0]:.2f}" if v[c][0]<1 else f"{v[c][0]:.1f}")
        out.append("| "+" | ".join([k[2]]+[f(c) for c in cs])+" |")
    return "\n".join(out)
json.dump({"|".join(k):v for k,v in R.items()},open("summary.json","w"))
cs=["mirror_cpu","mirror_mb","windowserver_cpu","mirror_gpu","windowserver_gpu","pictures_s","missed_pct","mac_watt"]
nm=["Mirror CPU %","Mirror MB","WindowServer CPU %","Mirror GPU %","WindowServer GPU %","Pictures/s","Missed %","Mac W"]
def two(lst): return [(b+way,s,f"{s.replace('_',' ')}, {'cable' if way=='usb' else 'Wi-Fi'}") for b,s in lst for way in("usb","wifi")]
S=two([("steady-",x) for x in "idle_app idle_home idle_big not_in_front covered minimized idle_cursor pointer_moves sound_only video_30fps_sound typing_10_per_s".split()]+[("steadyb-",x) for x in "scroll_slow scroll_phone scroll_big scroll_full covered_scrolling".split()]+[("idle-","window_closed")])+[("idle-usb",x,x.replace("_"," ")) for x in "no_phone_closed no_phone_minimized no_phone_screen".split()]
U=two([("ui-",x) for x in "ui_recent_files ui_resize ui_full_screen ui_larger_smaller ui_back ui_app_open_home ui_switcher ui_quick_settings ui_search_list ui_settings_window ui_minimize_restore".split()])
D=two([("data-",x) for x in "send_300MB send_300_files scroll_while_sending adb_push_300MB mac_copies_text mac_copies_200KB phone_notifications idle_after_all".split()])+two([("connect-",x) for x in "launch_to_settled window_reopened usb_to_wifi wifi_to_usb".split()])
pc=["phone_scrcpy","phone_helper","phone_codec","phone_surfaceflinger","phone_adbd","phone_helper_mb","phone_scrcpy_mb","phone_mw","net_mbit"]
pn=["scrcpy %","helper %","codec %","surfaceflinger %","adbd %","helper MB","scrcpy MB","phone mW","Mbit/s"]
open("tables.md","w").write("\n\n".join(["### Steady states",t(S,cs,nm),"### Window actions",t(U,cs,nm),"### Files, clipboard, connections",t(D,cs,nm),"### The same on the phone",t(S+D,pc,pn)]))
