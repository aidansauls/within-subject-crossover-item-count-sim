"""Regenerate the figure set from corrected, audited aggregate tables. No fits."""
from pathlib import Path
import argparse
import numpy as np
import pandas as pd
import matplotlib
matplotlib.use('Agg')
import matplotlib.pyplot as plt
from matplotlib.ticker import ScalarFormatter, PercentFormatter
from matplotlib.lines import Line2D
from matplotlib.patches import Patch

root=Path(__file__).resolve().parent
parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument('--tables',type=Path,default=root/'tables')
parser.add_argument('--out',type=Path,default=root/'figures')
args=parser.parse_args(); tables=args.tables; out=args.out; out.mkdir(parents=True,exist_ok=True)
plt.rcParams.update({'font.family':'DejaVu Sans','font.size':10,'axes.spines.top':False,
 'axes.spines.right':False,'axes.labelcolor':'#243242','axes.edgecolor':'#8795A5',
 'xtick.color':'#243242','ytick.color':'#243242','text.color':'#14243A',
 'svg.fonttype':'none','pdf.fonttype':42,'axes.titleweight':'bold'})
C=['#0072B2','#D55E00','#009E73','#7C55A3']; M=['o','s','^','D']
profiles=list('ABCD'); ks=[5,10,20,40]; effects=[.2,.5,.8]
criteria=['power_80','power_95','precision_20_80','precision_20_95']
labels=['80% detection','95% detection','80% accuracy','95% accuracy']
s=pd.read_csv(tables/'profile_range_summary.csv')
assert len(s)==192 and s.pointwise_pass_available.between(0,40).all()
def save(fig,name):
 for ext in ['svg','png','pdf']:
  fig.savefig(out/f'{name}.{ext}',dpi=300,facecolor='white')
 plt.close(fig)
def title(fig,heading,sub):
 fig.text(.055,.975,heading,fontsize=18,weight='bold',va='top')
 fig.text(.055,.975-.38/fig.get_figheight(),sub,fontsize=10.2,va='top',color='#4C6075')
def grid(ax,axis='y'):
 ax.grid(axis=axis,color='#CBD5DF',alpha=.65,linewidth=.7); ax.set_axisbelow(True)
def trends(family):
 inds=[0,1] if family=='detection' else [2,3]
 fig,axes=plt.subplots(2,3,figsize=(12.3,7.6),sharex=True,sharey=True)
 title(fig,'Observed passing sample sizes fall as item count rises',
       'Detection by positive lower 95% confidence bound' if family=='detection' else
       'Relative accuracy: point estimate within ±20% of frozen raw-score truth')
 x=np.arange(4)
 for r,j in enumerate(inds):
  for c,t in enumerate(effects):
   ax=axes[r,c]
   for i,p in enumerate(profiles):
    g=s[(s.profile==p)&(s.tau==t)&(s.criterion==criteria[j])].set_index('k').reindex(ks)
    y=g.pointwise_pass_median.to_numpy(); lo=g.pointwise_pass_q25.to_numpy();hi=g.pointwise_pass_q75.to_numpy()
    present=g.pointwise_pass_available.to_numpy()
    ax.errorbar(x+(i-1.5)*.145,y,yerr=[y-lo,hi-y],color=C[i],marker=M[i],
      markersize=5,linestyle='none',capsize=2.4,elinewidth=1.2,
      markerfacecolor='white' if j==3 else C[i],markeredgewidth=1.2)
   ax.set_yscale('log');ax.set_xticks(x,ks);ax.set_xlim(-.45,3.45);grid(ax)
   ax.set_title(f'Latent shift τ = {t:.2f}',fontsize=11) if r==0 else None
   ax.set_ylim((4.5,1800) if family=='detection' else (12,5000))
   ax.set_yticks([5,10,20,50,100,200,500,1000] if family=='detection' else [20,50,100,200,500,1000,2000,5000])
   ax.yaxis.set_major_formatter(ScalarFormatter())
   if c==0: ax.set_ylabel(labels[j]+'\nParticipants (n)')
 fig.supxlabel('Items per occasion (k)',y=.115,fontsize=11)
 handles=[Line2D([0],[0],color=C[i],marker=M[i],linestyle='none',label='Profile '+p) for i,p in enumerate(profiles)]
 fig.legend(handles=handles,loc='lower center',bbox_to_anchor=(.5,.06),ncol=4,frameon=False)
 note='Dots: median smallest clearly passing evaluated n; whiskers: across-bank IQR. Pointwise exact-binomial screen.\nNot minimum-n estimates.'
 if family=='accuracy': note+='\n95% accuracy (open markers): conditional on banks with a clear pass; see Figure 3 for availability.'
 else: note+=' All 40 banks per profile/effect/item condition had a passing point.'
 fig.text(.055,.018,note,fontsize=8.1,va='bottom',color='#4C6075')
 fig.subplots_adjust(left=.115,right=.975,top=.855,bottom=.19,wspace=.15,hspace=.19)
 save(fig,'01_detection_by_item_count' if family=='detection' else '02_accuracy_by_item_count')
trends('detection'); trends('accuracy')
# Availability: full matrix, direct counts and readable labels.
fig,axes=plt.subplots(1,3,figsize=(12,4.35),sharey=True)
title(fig,'95% accuracy is frequently unresolved on the evaluated grid',
      'Number of banks with at least one clearly passing point (out of 40)')
for ax,t in zip(axes,effects):
 g=s[(s.tau==t)&(s.criterion==criteria[3])].pivot(index='profile',columns='k',values='pointwise_pass_available').reindex(index=profiles,columns=ks)
 v=g.to_numpy();im=ax.imshow(v,cmap='Blues',vmin=0,vmax=40,aspect='equal')
 for i in range(4):
  for j in range(4): ax.text(j,i,str(int(v[i,j])),ha='center',va='center',color='white' if v[i,j]>24 else '#122C43',weight='bold')
 ax.set_xticks(range(4),ks);ax.set_yticks(range(4),profiles);ax.set_title(f'τ = {t:.2f}',fontsize=11)
 ax.set_xlabel('Items per occasion');ax.tick_params(length=0)
 for sp in ax.spines.values(): sp.set_visible(False)
axes[0].set_ylabel('Profile')
fig.text(.055,.045,'Pointwise exact-binomial screen. No clear pass does not establish that the target is unattainable.',fontsize=9,color='#4C6075')
fig.subplots_adjust(top=.76,bottom=.21,left=.075,right=.96,wspace=.12)
save(fig,'03_accuracy_95_availability')
# Anchor status sensitivity and paired comparisons.
a=pd.read_csv(tables/'criterion_anchor_status.csv');b=pd.read_csv(tables/'paired_anchor_comparison_conservative.csv')
fig,axs=plt.subplots(1,2,figsize=(13,5.8),sharey=True)
title(fig,'95% detection separates item counts most consistently',
      'Pointwise screen versus stringent multiplicity sensitivity screen')
y=np.arange(4)*1.15
for ax,kind in zip(axs,['anchors','paired']):
 for r,screen in enumerate(['pointwise','strict']):
  if kind=='anchors':
   d=a[a.screen==screen].set_index('criterion').reindex(criteria)
   cols=['ordered_anchors','no_clear_pass','no_clear_fail','reversal','no_clear_anchor']
   colors=['#0072B2','#D8E0EA','#E8B061','#B05B62','#AAAAB0']; denom=d.conditions
  else:
   d=b[(b.screen==screen)&(b.profile=='All')&(b.k_small==5)&(b.k_large==40)].set_index('criterion').reindex(criteria)
   cols=['favorable','no_separation','reverse','internal_reversal_excluded']
   colors=['#0072B2','#D8E0EA','#E8B061','#B05B62'];denom=d.pairs
  assert (d[cols].sum(axis=1)==denom).all()
  left=np.zeros(4); yy=y+(r-.5)*.34
  for col,color in zip(cols,colors):
   x=(d[col]/denom).to_numpy();ax.barh(yy,x,left=left,height=.29,color=color,
       edgecolor='white',linewidth=.35,hatch='///' if r==1 else None)
   left+=x
 ax.set_yticks(y,labels);ax.invert_yaxis() if kind=='anchors' else None
 ax.set_xlim(0,1);ax.xaxis.set_major_formatter(PercentFormatter(1));grid(ax,'x')
 ax.set_title('A. Ordered anchor availability' if kind=='anchors' else 'B. Evidence favors 40 vs. 5 items',fontsize=11)
 ax.set_xlabel('Share of 1,920 conditions' if kind=='anchors' else 'Share of 480 paired conditions')
 ax.tick_params(axis='y',length=0)
 desc=['Ordered anchors','No clear pass','No clear fail','Reversal','Neither'] if kind=='anchors' else ['Favors 40 items','No established separation','Favors 5 items','Reversal excluded']
 ax.legend(handles=[Patch(facecolor=c,label=t) for c,t in zip(colors,desc)],loc='upper center',bbox_to_anchor=(.5,-.17),ncol=2,frameon=False,fontsize=8)
fig.text(.055,.085,'Solid = pointwise; hatched = stringent screen. No established separation is not equivalence.',fontsize=9,color='#4C6075')
fig.text(.055,.047,'The stringent screen uses α = .05 / (1,920 × 24 × 2). Ordered anchors are not confidence intervals for minimum n.',fontsize=8.5,color='#4C6075')
fig.subplots_adjust(top=.80,bottom=.32,left=.13,right=.975,wspace=.14)
save(fig,'04_evidence_and_sensitivity')
# Independent calibration: no pooled boundary-panel rejection because mixed null/non-null.
d=pd.read_csv(tables/'calibration_panel_summary.csv')
fig,axs=plt.subplots(1,2,figsize=(11,4.7))
title(fig,'Independent calibration supports the corrected inferential reference',
      '136,000 simulated fits across 128 calibration cells, separate from production FINAL evidence')
null=d[d.panel=='primary_null'].set_index('profile').reindex(profiles)
ax=axs[0]
for i,p in enumerate(profiles):ax.scatter(null.loc[p,'rejection_all'],i,color=C[i],marker=M[i],s=65,zorder=3)
ax.axvline(.05,color='#66788B',ls='--',lw=1.25);ax.set_yticks(range(4),profiles);ax.invert_yaxis();ax.set_xlim(.035,.065);ax.xaxis.set_major_formatter(PercentFormatter(1));grid(ax,'x')
ax.set_title('A. Primary null rejection',fontsize=11);ax.set_xlabel('Two-sided rejection rate');ax.set_ylabel('Profile')
ax=axs[1]; panels=['primary_null','positive','boundary']; panel_labels=['Primary null','Positive effects','Boundary regime']
for i,p in enumerate(profiles):
 for j,panel in enumerate(panels):
  row=d[(d.profile==p)&(d.panel==panel)].iloc[0]; x=row.coverage_all
  ax.errorbar(x,j+(i-1.5)*.14,xerr=[[x-row.coverage_min],[row.coverage_max-x]],color=C[i],marker=M[i],capsize=2.5,linestyle='none',markersize=5)
ax.axvline(.95,color='#66788B',ls='--',lw=1.25);ax.set_yticks(range(3),panel_labels);ax.invert_yaxis();ax.set_xlim(.905,.975);ax.xaxis.set_major_formatter(PercentFormatter(1));grid(ax,'x')
ax.set_title('B. All-fit interval coverage',fontsize=11);ax.set_xlabel('Coverage rate')
fig.legend(handles=[Line2D([0],[0],color=C[i],marker=M[i],linestyle='none',label='Profile '+p) for i,p in enumerate(profiles)],loc='lower center',bbox_to_anchor=(.5,.10),ncol=4,frameon=False)
fig.text(.055,.03,'Panel B whiskers: minimum–maximum among constituent cells, not confidence intervals. Invalid inference counts as noncoverage.',fontsize=8.3,color='#4C6075')
fig.subplots_adjust(top=.76,bottom=.27,left=.085,right=.97,wspace=.41)
save(fig,'05_independent_calibration')
print('FIGURES=5; FORMATS=SVG,PNG,PDF; NEW_FITS=0')
