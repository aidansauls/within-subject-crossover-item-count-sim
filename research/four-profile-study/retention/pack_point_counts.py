"""Non-destructive export of a verified count CSV as reproducible gzip."""
import argparse, csv, gzip, hashlib, io, json, zipfile
from pathlib import Path

MEMBER = 'corrected/v2_final_point_evidence.csv'
def sha(b): return hashlib.sha256(b).hexdigest()

def pack(source, output, receipt):
    source=source.resolve(strict=True); output=output.resolve(); receipt=receipt.resolve()
    if len({source,output,receipt})!=3 or output.exists() or receipt.exists():
        raise ValueError('Use new distinct output and receipt paths')
    with zipfile.ZipFile(source) as z:
        manifest=list(csv.DictReader(io.StringIO(z.read('PACKAGE_SHA256.csv').decode('utf-8-sig'))))
        paths=[r['path'] for r in manifest]
        if len(set(paths))!=len(paths) or set(z.namelist())!=set(paths)|{'PACKAGE_SHA256.csv'} or len(z.namelist())!=len(paths)+1:
            raise ValueError('Invalid compact-evidence inventory')
        for r in manifest:
            b=z.read(r['path'])
            if len(b)!=int(r['bytes']) or sha(b)!=r['sha256'].lower():
                raise ValueError('Original compact evidence hash mismatch: '+r['path'])
        raw=z.read(MEMBER)
    rows=list(csv.DictReader(io.StringIO(raw.decode('utf-8-sig'))))
    keys={(r['profile'],r['bank_replicate'],r['tau'],r['k'],r['n']) for r in rows}
    conditions={k[:4] for k in keys}
    fits=sum(int(r['final_replications']) for r in rows)
    if len(rows)!=len(keys) or (len(rows),len(conditions),fits)!=(41538,1920,415380000):
        raise ValueError('Point/condition/replication accounting mismatch')
    for r in rows:
        total=int(r['final_replications'])
        valid=int(r['v2_inferential_valid']); invalid=int(r['v2_inferential_invalid'])
        if total!=10000 or int(r['canonical_blocks'])!=50 or valid+invalid!=total or not 0<=int(r['v2_power_success'])<=valid or not 0<=int(r['original_precision20_success'])<=int(r['original_precision20_usable'])<=total or r['status']!='exact_record_replay_pass':
            raise ValueError('Invalid count contract')
    compressed=gzip.compress(raw,compresslevel=9,mtime=0)
    if gzip.decompress(compressed)!=raw: raise ValueError('Gzip round-trip mismatch')
    with output.open('xb') as f: f.write(compressed)
    if gzip.decompress(output.read_bytes())!=raw: raise ValueError('Persisted gzip round-trip mismatch')
    info={'schema':'adaptive031-count-gzip-v1','source_zip_sha256':sha(source.read_bytes()),
          'source_member':MEMBER,'uncompressed_bytes':len(raw),'uncompressed_sha256':sha(raw),
          'gzip_bytes':len(compressed),'gzip_sha256':sha(compressed),
          'compression_ratio':len(raw)/len(compressed),'rows':len(rows),
          'conditions':len(conditions),'represented_final_fits':fits,
          'roundtrip':'PASS_EXACT_BYTES','raw_checkpoint_retirement_performed':False,'scientific_fits':0}
    with receipt.open('x',encoding='utf-8') as f: json.dump(info,f,indent=2); f.write('\n')
    print(json.dumps(info,indent=2))
    return info

if __name__=='__main__':
    p=argparse.ArgumentParser(description=__doc__)
    p.add_argument('--compact',type=Path,required=True);p.add_argument('--out',type=Path,required=True);p.add_argument('--receipt',type=Path,required=True)
    a=p.parse_args();pack(a.compact,a.out,a.receipt)
