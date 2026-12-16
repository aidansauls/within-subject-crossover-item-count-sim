"""Regenerate tables from the curated counts and compare to audited outputs."""
import argparse,csv,gzip,hashlib,io,shutil,subprocess,sys,tempfile,zipfile
from pathlib import Path
import pandas as pd
root=Path(__file__).resolve().parent
p=argparse.ArgumentParser(description=__doc__)
p.add_argument("--bundle",type=Path,default=root);p.add_argument("--out",type=Path)
a=p.parse_args(); bundle=a.bundle.resolve(strict=True)
if a.out is not None and a.out.exists(): raise FileExistsError(a.out)
def run(script,*args):
 subprocess.run([sys.executable,'-B',str(root/'analysis'/script),*map(str,args)],check=True)
with tempfile.TemporaryDirectory(prefix='adaptive031_aggregate_') as td:
 work=Path(td); (work/'evidence').mkdir(); out=work/'results'
 b=gzip.decompress((bundle/'evidence/final_point_counts.csv.gz').read_bytes())
 name='corrected/v2_final_point_evidence.csv'
 f=io.StringIO(); w=csv.writer(f,lineterminator='\n'); w.writerow(['path','bytes','sha256']);w.writerow([name,len(b),hashlib.sha256(b).hexdigest()])
 compact=work/'evidence/Adaptive031_Compact_Paper_Evidence.zip'
 with zipfile.ZipFile(compact,'w',zipfile.ZIP_DEFLATED) as z:
  z.writestr(name,b);z.writestr('PACKAGE_SHA256.csv',f.getvalue())
 cal=work/'evidence/Adaptive031_Publication_Calibration_Full_20261214_092712.zip'
 with zipfile.ZipFile(cal,'w',zipfile.ZIP_DEFLATED) as z:
  z.write(bundle/'evidence/calibration_summary.csv','calibration_summary.csv')
 run('range_analysis.py','--compact',compact,'--out',out)
 run('summarize.py','--root',work,'--ranges',out/'grid_range_evidence.csv','--out',out)
 run('scaling_analysis.py','--ranges',out/'grid_range_evidence.csv','--out',out/'paired_scaling_by_profile_effect.csv')
 verified=0
 for f in sorted((bundle/'tables').glob('*.csv')):
  expected=pd.read_csv(f); actual=pd.read_csv(out/f.name)
  pd.testing.assert_frame_equal(expected,actual,check_exact=False,rtol=1e-12,atol=1e-12,check_dtype=False)
  print('TABLE_MATCH=PASS',f.name);verified+=1
 if verified!=9: raise ValueError('Expected exactly nine reference tables')
 if a.out is not None:
  a.out.mkdir(parents=True,exist_ok=False)
  for f in sorted((bundle/'tables').glob('*.csv')): shutil.copyfile(out/f.name,a.out/f.name)
print('ALL_NINE_TABLES_REPRODUCED=PASS; NEW_FITS=0')
