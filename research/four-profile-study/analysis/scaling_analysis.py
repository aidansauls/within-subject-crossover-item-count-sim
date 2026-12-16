import argparse
import numpy as np
import pandas as pd
def run(path,out):
    f=pd.read_csv(path)
    assert len(f)==7680 and not f.duplicated(["profile","tau","criterion","bank_replicate","k"]).any()
    rows=[]
    for key,g in f.groupby(["profile","tau","criterion"]):
        a=g[g.k==5].set_index("bank_replicate")
        b=g[g.k==40].set_index("bank_replicate")
        assert set(a.index)==set(b.index)==set(range(1,41))
        for mode in ["raw","pointwise","strict"]:
            both=a[f"{mode}_pass_n"].notna() & b[f"{mode}_pass_n"].notna()
            rat=a.loc[both,f"{mode}_pass_n"]/b.loc[both,f"{mode}_pass_n"]
            rows.append(dict(profile=key[0],tau=key[1],criterion=key[2],screen=mode,banks=40,
               paired_pass_available=int(both.sum()),k5_pass_available=int(a[f"{mode}_pass_n"].notna().sum()),
               k40_pass_available=int(b[f"{mode}_pass_n"].notna().sum()),
               clear_k40_favorable=int((b[f"{mode}_pass_n"]<a[f"{mode}_fail_n"]).sum()),
               clear_k5_favorable=int((a[f"{mode}_pass_n"]<b[f"{mode}_fail_n"]).sum()),
               observed_pass_ratio_median=rat.median(),observed_pass_ratio_q25=rat.quantile(.25),
               observed_pass_ratio_q75=rat.quantile(.75),descriptive_exponent_median=np.log(rat).median()/np.log(8)))
    pd.DataFrame(rows).to_csv(out,index=False)
if __name__=="__main__":
    p=argparse.ArgumentParser();p.add_argument("--ranges",required=True);p.add_argument("--out",required=True)
    a=p.parse_args();run(a.ranges,a.out)
