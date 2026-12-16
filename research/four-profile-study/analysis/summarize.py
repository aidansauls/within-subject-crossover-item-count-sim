"""Build paper tables from previously verified selected-grid counts; no fitting."""
from pathlib import Path
import argparse
import numpy as np
import pandas as pd

def export(root, ranges, dest):
    dest.mkdir(parents=True, exist_ok=True)
    x=pd.read_csv(ranges)
    assert len(x)==7680 and not x.duplicated(['profile','bank_replicate','tau','k','criterion']).any()
    rows=[]
    for mode in ['pointwise','strict']:
        for cr,g in x.groupby('criterion'):
            for label,j in [('All',g)]+list(g.groupby('profile')):
                for l,u in [(5,10),(10,20),(20,40),(5,40)]:
                    a=j[j.k==l].set_index(['profile','bank_replicate','tau']).sort_index()
                    b=j[j.k==u].set_index(['profile','bank_replicate','tau']).sort_index()
                    assert a.index.equals(b.index)
                    reversal=(a[mode+'_status']=='reversal')|(b[mode+'_status']=='reversal')
                    favor=b[mode+'_pass_n']<a[mode+'_fail_n']
                    reverse=a[mode+'_pass_n']<b[mode+'_fail_n']
                    assert not (favor&reverse&~reversal).any()
                    rows.append(dict(screen=mode,criterion=cr,profile=label,k_small=l,k_large=u,pairs=len(a),
                         favorable=int((favor&~reversal).sum()),reverse=int((reverse&~reversal).sum()),
                         internal_reversal_excluded=int(reversal.sum()),
                         no_separation=int((~favor&~reverse&~reversal).sum()),
                         favorable_before_exclusion=int(favor.sum()),reverse_before_exclusion=int(reverse.sum())))
    table=pd.DataFrame(rows)
    assert ((table[['favorable','reverse','internal_reversal_excluded','no_separation']].sum(axis=1))==table.pairs).all()
    table.to_csv(dest/'paired_anchor_comparison_conservative.csv',index=False)
    rows=[]
    for mode in ['pointwise','strict','raw']:
        for cr,g in x.groupby('criterion'):
            rows.append(dict(screen=mode,criterion=cr,conditions=len(g),**{s:int((g[mode+'_status']==s).sum()) for s in ['ordered_anchors','reversal','no_clear_pass','no_clear_fail','no_clear_anchor']}))
    pd.DataFrame(rows).to_csv(dest/'criterion_anchor_status.csv',index=False)
    # Conditional planning examples: median of the smallest clearly passing observed n
    # in each of 4 profiles, range across the four medians. No pooled threshold.
    rows=[]
    for (t,k,c),g in x.groupby(['tau','k','criterion']):
        by=g.groupby('profile').pointwise_pass_n.agg(['count','median'])
        rows.append(dict(tau=t,k=k,criterion=c,available_banks=int(by['count'].sum()),
            total_banks=len(g),profiles_with_any_pass=int(by['median'].notna().sum()),
            minimum_profile_median=by['median'].min(),maximum_profile_median=by['median'].max()))
    pd.DataFrame(rows).to_csv(dest/'descriptive_planning_examples.csv',index=False)
    import zipfile
    with zipfile.ZipFile(root/'evidence/Adaptive031_Compact_Paper_Evidence.zip') as z:
        d=pd.read_csv(z.open('corrected/v2_final_point_evidence.csv'))
    rows=[]
    for p,g in [('All',d)]+list(d.groupby('profile')):
        rows.append(dict(profile=p,points=len(g),represented_fits=int(g.final_replications.sum()),
          old_positive_successes=int(g.original_power_success.sum()),corrected_positive_successes=int(g.v2_power_success.sum()),
          invalid_inference=int(g.v2_inferential_invalid.sum()),zero_se=int(g.v2_zero_se_invalid.sum()),
          accuracy_usable=int(g.original_precision20_usable.sum())))
    pd.DataFrame(rows).to_csv(dest/'corrected_fit_accounting.csv',index=False)
    with zipfile.ZipFile(root/'evidence/Adaptive031_Publication_Calibration_Full_20261214_092712.zip') as z:
        s=pd.read_csv(z.open('calibration_summary.csv'))
    rows=[]
    for panel,g in s.groupby('panel'):
        for p,j in [('All',g)]+list(g.groupby('profile')):
            rows.append(dict(panel=panel,profile=p,cells=len(j),fits=int(j.fits.sum()),invalid=int((j.fits-j.infer_valid).sum()),
              rejection_all=np.average(j.rejection_all,weights=j.fits),coverage_all=np.average(j.coverage_all,weights=j.fits),
              coverage_min=j.coverage_all.min(),coverage_max=j.coverage_all.max(),
              max_absolute_rejection_difference_vs_within_regression=(j.rejection_all-j.within_rejection_all).abs().max(),
              max_absolute_accuracy_truth_sensitivity=max((j.accuracy_minus-j.accuracy).abs().max(),(j.accuracy_plus-j.accuracy).abs().max())))
    pd.DataFrame(rows).to_csv(dest/'calibration_panel_summary.csv',index=False)
if __name__=='__main__':
    p=argparse.ArgumentParser()
    p.add_argument('--root',type=Path,default=Path(__file__).resolve().parents[1])
    p.add_argument('--ranges',type=Path,required=True)
    p.add_argument('--out',type=Path,required=True)
    a=p.parse_args();export(a.root,a.ranges,a.out)
