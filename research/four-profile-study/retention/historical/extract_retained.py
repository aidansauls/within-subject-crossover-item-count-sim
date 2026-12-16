"""Extract only selected archived analysis files into a new directory."""
import argparse,fnmatch,hashlib,json,tarfile
from pathlib import Path
import retire_adaptive031 as r
p=argparse.ArgumentParser()
p.add_argument("--archive-dir",type=Path,required=True)
p.add_argument("--destination",type=Path,required=True)
p.add_argument("--glob",action="append",required=True)
a=p.parse_args()
d=a.archive_dir.resolve();r.safe_ancestors(d)
rec=json.loads((d/"VERIFIED.json").read_text())
r.require(r.sha(d/"file_inventory.jsonl.gz")==rec["manifest_sha256"],"Manifest tamper")
r.require(r.sha(d/"retained_artifacts.tar.gz")==rec["archive_sha256"],"Archive tamper")
files={x["path"]:x for x in r.read_manifest(d/"file_inventory.jsonl.gz") if not x["retired_raw"] and any(fnmatch.fnmatchcase(x["path"],g) for g in a.glob)}
r.require(files,"No matching retained files")
out=a.destination.absolute()
r.safe_ancestors(out)
out.mkdir(parents=True,exist_ok=False)
seen=set()
with tarfile.open(d/"retained_artifacts.tar.gz",mode="r|gz") as t:
    for e in t:
        if e.name not in files:continue
        r.require(e.isfile() and e.size==files[e.name]["bytes"] and e.name not in seen,"Unexpected archive entry")
        f=r.member_path(out,e.name);f.parent.mkdir(parents=True,exist_ok=True)
        with t.extractfile(e) as s,f.open("xb") as w:
            h=hashlib.sha256()
            while b:=s.read(1024*1024):w.write(b);h.update(b)
        r.require(h.hexdigest()==files[e.name]["sha256"],"Extracted file mismatch")
        seen.add(e.name)
r.require(seen==set(files),"Incomplete extraction")
print(f"SELECTIVE_EXTRACTION=PASS FILES={len(seen)} DESTINATION={out}")
