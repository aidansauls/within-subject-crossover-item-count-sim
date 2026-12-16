"""Read-only selected-grid analysis of the compact, corrected production evidence."""
import argparse, hashlib, io, zipfile
from pathlib import Path
import numpy as np
import pandas as pd
from scipy.stats import beta
import matplotlib
matplotlib.use("Agg")
import matplotlib.pyplot as plt

KEY = ["profile","bank_replicate","tau","k"]
TARGETS = [("power_80","power",.8),("power_95","power",.95),
           ("precision_20_80","accuracy",.8),("precision_20_95","accuracy",.95)]

def intervals(s, r, alpha):
    s,r=np.asarray(s),np.asarray(r)
    lo=np.zeros(len(s)); hi=np.ones(len(s))
    m=s>0; lo[m]=beta.ppf(alpha/2,s[m],r[m]-s[m]+1)
    m=s<r; hi[m]=beta.ppf(1-alpha/2,s[m]+1,r[m]-s[m])
    return lo,hi

def checked_read(z):
    m=pd.read_csv(io.BytesIO(z.read("PACKAGE_SHA256.csv")))
    assert not m.path.duplicated().any()
    for x in m.itertuples():
        b=z.read(x.path)
        assert len(b)==x.bytes and hashlib.sha256(b).hexdigest()==str(x.sha256).lower(), x.path
    return pd.read_csv(io.BytesIO(z.read("corrected/v2_final_point_evidence.csv")))

def main():
    p=argparse.ArgumentParser()
    p.add_argument("--compact",type=Path,required=True)
    p.add_argument("--out",type=Path,required=True)
    a=p.parse_args(); a.out.mkdir(parents=True,exist_ok=True)
    with zipfile.ZipFile(a.compact) as z:
        d=checked_read(z)
    assert len(d)==41538 and not d.duplicated(KEY+["n"]).any()
    assert d.groupby(KEY).ngroups==1920 and d.groupby(KEY).size().max()<=24
    assert set(d.profile)==set("ABCD") and set(d.k)=={5,10,20,40} and set(d.tau)=={.2,.5,.8}
    assert set(d.bank_replicate)==set(range(1,41))
    assert (d.final_replications==10000).all() and (d.canonical_blocks==50).all()
    assert (d.v2_inferential_valid+d.v2_inferential_invalid==10000).all()
    assert (d.v2_power_success<=d.v2_inferential_valid).all()
    assert (d.original_precision20_usable==d.original_finite_estimates).all()
    assert d.groupby(KEY).raw_truth_score_effect.nunique().eq(1).all()
    truth=d.groupby(KEY).raw_truth_score_effect.first().unstack("profile").reset_index()
    truth["A_relative_to_C"]=truth.A/truth.C-1
    truth["B_minus_D"]=truth.B-truth.D
    truth.to_csv(a.out/"paired_truth_audit.csv",index=False)
    rows=[]
    for fam,scol,rcol in [("power","v2_power_success","final_replications"),
                        ("accuracy","original_precision20_success","original_precision20_usable")]:
        s=d[scol].to_numpy(); r=d[rcol].to_numpy()
        assert np.all((s>=0)&(s<=r)&(r>0)&(s==np.floor(s))&(r==np.floor(r)))
        d["rate"]=s/r
        for label,alpha in [("pointwise",.05),("strict",.05/(1920*24*2))]:
            d[label+"_lo"],d[label+"_hi"]=intervals(s,r,alpha)
        for key,g in d.groupby(KEY,sort=True):
            for criterion,f,target in TARGETS:
                if f!=fam: continue
                row=dict(zip(KEY,key),criterion=criterion,target=target,points=len(g))
                for label in ["raw","pointwise","strict"]:
                    fail=g[g.rate<target] if label=="raw" else g[g[label+"_hi"]<target]
                    pas=g[g.rate>=target] if label=="raw" else g[g[label+"_lo"]>=target]
                    l=fail.n.max(); u=pas.n.min()
                    row.update({label+"_fail_n":l,label+"_pass_n":u,
                        label+"_status":"ordered_anchors" if pd.notna(l) and pd.notna(u) and l<u else
                        "reversal" if pd.notna(l) and pd.notna(u) else
                        "no_clear_pass" if pd.notna(l) else "no_clear_fail" if pd.notna(u) else "no_clear_anchor"})
                rows.append(row)
    out=pd.DataFrame(rows); assert len(out)==7680
    out.to_csv(a.out/"grid_range_evidence.csv",index=False)
    group=[]
    for key,g in out.groupby(["profile","tau","k","criterion"],sort=True):
        row=dict(zip(["profile","tau","k","criterion"],key),banks=len(g))
        assert len(g)==40
        for label in ["raw","pointwise","strict"]:
            for typ in ["fail","pass"]:
                v=g[label+"_"+typ+"_n"].dropna()
                row[label+"_"+typ+"_available"]=len(v)
                for name,quant in [("q25",.25),("median",.5),("q75",.75)]:
                    row[label+"_"+typ+"_"+name]=v.quantile(quant) if len(v) else np.nan
            for st in ["ordered_anchors","reversal","no_clear_pass","no_clear_fail","no_clear_anchor"]:
                row[label+"_"+st]=sum(g[label+"_status"]==st)
        group.append(row)
    summary=pd.DataFrame(group); assert len(summary)==192
    summary.to_csv(a.out/"profile_range_summary.csv",index=False)
    paired=[]
    for key,g in out.groupby(["profile","tau","criterion"]):
        h=g[g.k==5].set_index("bank_replicate"); j=g[g.k==40].set_index("bank_replicate")
        for label in ["raw","pointwise","strict"]:
            favor=j[label+"_pass_n"]<h[label+"_fail_n"]
            reverse=h[label+"_pass_n"]<j[label+"_fail_n"]
            paired.append(dict(profile=key[0],tau=key[1],criterion=key[2],screen=label,
                               banks=40,favors_k40=int(favor.sum()),favors_k5=int(reverse.sum()),
                               both=int((favor&reverse).sum()),no_separation=int((~favor&~reverse).sum())))
    pd.DataFrame(paired).to_csv(a.out/"paired_item_count_comparison.csv",index=False)
    # Demonstrated passing anchors, NOT estimates of a minimum or confidence intervals.
    fig,axes=plt.subplots(2,2,figsize=(12,9),sharex=True,sharey=True)
    for ax,profile in zip(axes.flat,"ABCD"):
        for criterion,_,_ in TARGETS:
            g=summary[(summary.profile==profile)&(summary.tau==.2)&(summary.criterion==criterion)].sort_values("k")
            y=g.pointwise_pass_median.to_numpy(); low=g.pointwise_pass_q25.to_numpy(); high=g.pointwise_pass_q75.to_numpy()
            ax.errorbar(g.k,y,yerr=[y-low,high-y],marker="o",capsize=3,label=criterion.replace("precision_20","accuracy").replace("_"," "))
            for x,v,num in zip(g.k,y,g.pointwise_pass_available):
                if num<40 and np.isfinite(v): ax.annotate(f"{num}/40",(x,v),xytext=(4,5),textcoords="offset points",fontsize=7)
        ax.set_title(f"Profile {profile}"); ax.set_xscale("log",base=2); ax.set_yscale("log")
        ax.set_xticks([5,10,20,40],["5","10","20","40"]); ax.grid(alpha=.2)
    handles,labels=axes[0,0].get_legend_handles_labels()
    fig.legend(handles,labels,loc="lower center",ncol=4)
    fig.supxlabel("Items per occasion",y=.065); fig.supylabel("Evaluated n at first clearly passing grid point")
    fig.suptitle("Latent shift 0.20: median and interquartile range across available banks\nPointwise 95% exact-binomial lower bound at or above target; not minimum-n estimates")
    fig.tight_layout(rect=(.02,.09,1,.93)); fig.savefig(a.out/"observed_passing_ranges_tau020.png",dpi=180); plt.close(fig)
    report=["COMPACT_MANIFEST=PASS","CONDITIONS=1920","POINTS=41538","INDEPENDENT_FINAL_FITS=415380000","CRITERION_ROWS=7680","NEW_FITS=0",
            f"MAX_ABS_A_C_RELATIVE_TRUTH_DIFFERENCE={truth.A_relative_to_C.abs().max():.12g}",
            f"MAX_ABS_B_D_TRUTH_DIFFERENCE={truth.B_minus_D.abs().max():.12g}"]
    for label in ["raw","pointwise","strict"]:
        report.append(f"{label.upper()}_STATUS_COUNTS={out[label+'_status'].value_counts().to_dict()}")
    (a.out/"range_analysis_log.txt").write_text("\n".join(report)+"\n")
    print("\n".join(report))
if __name__=="__main__": main()
