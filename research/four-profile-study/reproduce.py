"""Check immutable inputs, reproduce all tables and figures, and save audit logs.
Run in an ordinary Python environment with requirements.txt installed.
"""
import argparse, csv, datetime as dt, hashlib, json, platform, subprocess, sys, time
from pathlib import Path, PurePosixPath
import importlib.metadata as md
ROOT=Path(__file__).resolve().parent
def now(): return dt.datetime.now(dt.timezone.utc).isoformat()
def sha(p):
    with p.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
def write_json(p,v): p.write_text(json.dumps(v,indent=2)+'\n',encoding='utf-8')
def validate(bundle):
    manifest=bundle/'PACKAGE_SHA256.csv'
    rows=list(csv.DictReader(manifest.open(encoding='utf-8-sig',newline='')))
    seen=set()
    for r in rows:
        name=r['path']; p=PurePosixPath(name)
        if p.is_absolute() or '..' in p.parts or '\\' in name or ':' in name or name in seen:
            raise ValueError('Unsafe or duplicate manifest path '+name)
        q=bundle.joinpath(*p.parts)
        if not q.is_file() or q.stat().st_size!=int(r['bytes']) or sha(q)!=r['sha256'].lower():
            raise ValueError('Manifest mismatch: '+name)
        seen.add(name)
    for name in ['evidence/final_point_counts.csv.gz','evidence/calibration_summary.csv','tables/profile_range_summary.csv','tables/grid_range_evidence.csv']:
        if name not in seen: raise ValueError('Missing required manifest input: '+name)
    return len(rows),sha(manifest)
def main():
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--bundle',type=Path,default=ROOT)
    p.add_argument('--output',type=Path,required=True)
    a=p.parse_args(); bundle=a.bundle.resolve(strict=True); output=a.output.resolve()
    if output==bundle or bundle in output.parents or ROOT in output.parents:
        raise ValueError('Use a new output directory outside the evidence and source trees')
    output.mkdir(parents=True,exist_ok=False)
    state={'status':'RUNNING','started_utc':now(),'python':platform.python_version(),'platform':platform.platform(),'scientific_fits':0,'stages':[]}
    state['code_sha256']={p.relative_to(ROOT).as_posix():sha(p) for p in
        [ROOT/'reproduce.py',ROOT/'verify_tables.py',ROOT/'make_figures.py',*sorted((ROOT/'analysis').glob('*.py'))]}
    log=output/'RUN_LOG.txt'
    with log.open('x',encoding='utf-8') as f:
        def emit(s): print(s,flush=True);f.write(s+'\n');f.flush()
        def run(label,script,*args):
            start=time.monotonic();emit(f'=== {label} {now()} ===')
            with subprocess.Popen([sys.executable,'-B',str(ROOT/script),*map(str,args)],stdout=subprocess.PIPE,stderr=subprocess.STDOUT,text=True,encoding='utf-8',errors='replace',env={**__import__('os').environ,'PYTHONIOENCODING':'utf-8'}) as proc:
                for line in proc.stdout: emit(line.rstrip('\r\n'))
                code=proc.wait()
            state['stages'].append({'stage':label,'exit_code':code,'elapsed_seconds':round(time.monotonic()-start,3)})
            write_json(output/'RUN_RECEIPT.json',state)
            if code: raise RuntimeError(label+' failed with exit code '+str(code))
        try:
            state['dependencies']={x:md.version(x) for x in ['numpy','pandas','scipy','matplotlib']}
            count,digest=validate(bundle);state['input_manifest_sha256']=digest
            emit(f'INPUT_MANIFEST=PASS FILES={count}')
            run('Reconstruct and verify tables','verify_tables.py','--bundle',bundle,'--out',output/'tables')
            run('Render figures from regenerated tables','make_figures.py','--tables',output/'tables','--out',output/'figures')
            if len(list((output/'tables').glob('*.csv')))!=9 or len(list((output/'figures').iterdir()))!=15:
                raise ValueError('Unexpected generated output inventory')
            with (output/'OUTPUT_SHA256.csv').open('x',encoding='utf-8',newline='') as m:
                w=csv.writer(m);w.writerow(['path','bytes','sha256'])
                for sub in ['tables','figures']:
                    for q in sorted((output/sub).iterdir()):w.writerow([q.relative_to(output).as_posix(),q.stat().st_size,sha(q)])
            state.update(status='PASS',tables=9,figures=5,figure_files=15)
            emit('REPRODUCTION=PASS TABLES=9 FIGURES=5 NEW_SCIENTIFIC_FITS=0')
        except Exception as e:
            state.update(status='FAIL',error=str(e));emit('REPRODUCTION=FAIL: '+str(e));raise
        finally:
            state['finished_utc']=now();write_json(output/'RUN_RECEIPT.json',state)
if __name__=='__main__': main()
