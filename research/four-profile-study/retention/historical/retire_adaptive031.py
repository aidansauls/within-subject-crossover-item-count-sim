"""Compact-retention migration for the eight audited Adaptive031 production roots.
Python 3.12, stdlib only. No scientific code invoked. Never archives raw checkpoint payloads.
"""
import argparse, contextlib, csv, gzip, hashlib, io, json, os, re, shutil
import sqlite3, stat, subprocess, sys, tarfile, tempfile, time, zipfile
from collections import Counter
from pathlib import Path, PurePosixPath

HERE = Path(__file__).resolve().parent
GIB = 2**30
ROOT = Path(r"C:\Research\Software\Tools\Active\Simulation")
REL_REPO = Path("_worktrees/item-count-four-profile-adaptive-production")
REL_PROD = Path("outputs/threshold_search/four_profile_adaptive_production_v1")
REL_STORE = Path("_retained_evidence/adaptive031_four_profile_compact_v1")
PAPER_SHA = "f5744a058c2ae65543ec18cacdca84e4e458ba6980dafcd341c407fc60b0eab4"
DLL_SHA = "46874bb541763385baa8f9ccd374299b5f05fdc659a4cb05b92d2675701fcab2"
COMMITS = ["d43d19342d99a870b6b5f4e22292af56347e45b6",
           "116c9bbe473782e2f750256017e0536113f2a032",
           "813f9bef47b18031b943110b656d64cdc94adac9",
           "3a0cc89c45658769c269e5e1facad20e86afdbec"]
RAW = re.compile(r"tau_(0p2|0p5|0p8)/bank_(\d{3})/checkpoints/k(5|10|20|40)/part_([a-zA-Z0-9_.-]+)_iter200_round(\d+)_block(\d+)_n(\d+)\.rds\Z")
MARKER = "COMPACT_RETENTION_RETIRED.json"
ACK = "RETIRE_RAW_ADAPTIVE031_CHECKPOINTS"
EXPECTED = json.loads((HERE / "EXPECTED_ROOTS.json").read_text())

def log(s): print(s, flush=True)
def require(ok, msg):
    if not ok: raise RuntimeError(msg)
def sha(path):
    with path.open("rb") as f: return hashlib.file_digest(f, "sha256").hexdigest()
def bytes_sha(b): return hashlib.sha256(b).hexdigest()
def atomic_json(p, obj):
    tmp = p.with_name(p.name + ".tmp")
    with tmp.open("w", encoding="utf-8") as f:
        json.dump(obj, f, indent=2); f.write("\n"); f.flush(); os.fsync(f.fileno())
    os.replace(tmp, p)
def csvrows(b):
    return list(csv.DictReader(io.StringIO(b.decode("utf-8-sig"))))
def safe_stat(p):
    s = p.lstat()
    require(not stat.S_ISLNK(s.st_mode) and not (getattr(s, "st_file_attributes", 0) & 0x400),
            f"Reparse point/symlink refused: {p}")
    return s
def safe_ancestors(p):
    for x in [p, *p.parents]:
        if x.exists(): safe_stat(x)
def walk(root):
    stack = [root]
    while stack:
        d = stack.pop()
        require(stat.S_ISDIR(safe_stat(d).st_mode), f"Not a directory: {d}")
        with os.scandir(d) as entries:
            for e in entries:
                p = Path(e.path); s = safe_stat(p)
                if stat.S_ISDIR(s.st_mode): stack.append(p)
                else:
                    require(stat.S_ISREG(s.st_mode), f"Non-regular file: {p}")
                    yield p, s
def raw_match(rel):
    m = RAW.fullmatch(rel)
    if "/checkpoints/" in "/" + rel and rel.lower().endswith(".rds"):
        require(m is not None, f"Unrecognized checkpoint: {rel}")
    return m
def signature(s): return (s.st_size, s.st_mtime_ns)
def same_stat(p, r):
    s = safe_stat(p)
    require(stat.S_ISREG(s.st_mode) and signature(s) == (r["bytes"], r["mtime_ns"]),
            f"Source changed: {p}")
def read_manifest(p):
    with gzip.open(p, "rt", encoding="utf-8") as f:
        for line in f: yield json.loads(line)
def member_path(root, name):
    p = PurePosixPath(name)
    require(not p.is_absolute() and ".." not in p.parts and "\\" not in name and ":" not in name,
            "Invalid relative path")
    return root.joinpath(*p.parts)
def check_package():
    for r in csv.DictReader((HERE / "PACKAGE_SHA256.csv").open(encoding="utf-8-sig", newline="")):
        require(sha(HERE / r["path"]) == r["sha256"], "Package integrity: " + r["path"])
def paper_check(path):
    safe_ancestors(path)
    require(sha(path) == PAPER_SHA, "Compact evidence ZIP differs from verified original")
    with zipfile.ZipFile(path) as z:
        man = csvrows(z.read("PACKAGE_SHA256.csv"))
        require(len({r["path"] for r in man}) == len(man), "Duplicate paper manifest paths")
        require(set(z.namelist()) == {r["path"] for r in man} | {"PACKAGE_SHA256.csv"}, "Paper inventory")
        for r in man:
            b = z.read(r["path"])
            require(len(b) == int(r["bytes"]) and bytes_sha(b) == r["sha256"].lower(), "Paper member mismatch")
        points = csvrows(z.read("corrected/v2_final_point_evidence.csv"))
        require(len(points) == 41538 and sum(int(r["final_replications"]) for r in points) == 415380000,
                "Paper replay accounting")
        require(all(r["status"] == "exact_record_replay_pass" for r in points), "Point replay status")
        counters = {p: Counter() for p in "abcd"}
        for r in points:
            require(r["final_replications"] == "10000" and r["canonical_blocks"] == "50", "Point budget")
            key = (r["tau"].replace(".", "p"), int(r["bank_replicate"]), int(r["k"]), int(r["n"]))
            require(key not in counters[r["profile"].lower()], "Duplicate point")
            counters[r["profile"].lower()][key] = 50
        hashes = {}
        for p in "abcd":
            base = "original/raw/profile_" + p
            for stage, names in (("search", {"provenance.csv":"provenance.csv","condition_status_latest.csv":"condition_status.csv","control/RUN_STATUS.csv":"run_status.csv"}),
                                 ("final", {"independent_final_thresholds.csv":"thresholds.csv","postrun_audit.rds":"postrun_audit.rds","run_signature.rds":"run_signature.rds","control/RUN_STATUS.csv":"run_status.csv"})):
                hashes[stage+"/"+p] = {k:bytes_sha(z.read(base+"_"+stage+"_"+v)) for k,v in names.items()}
        log("PAPER_EVIDENCE=PASS; points=41538; FINAL_FITS=415380000")
        return counters, hashes

def no_writers():
    if os.name != "nt": return
    cmd = r"""$ErrorActionPreference='Stop'; @(Get-CimInstance Win32_Process | Where-Object { $_.Name -match '^(R|Rscript|Rterm|Rgui|rsession)\.exe$' -or $_.Name -match 'Item.?count.*Planner' -or ($_.Name -match '^(powershell|pwsh)\.exe$' -and $_.CommandLine -match 'run_four_profile_adaptive_production\.ps1|run_threshold_search\.R|run_four_profile_independent_final\.R|Run-Adaptive031-Final-V2-Replay\.ps1') } | Select-Object Name,ProcessId,CommandLine) | ConvertTo-Json -Compress"""
    # The short PowerShell query itself contains the match expressions; exclude its parent-independent
    # process by matching the exact query text rather than bypassing other powershell processes.
    out = subprocess.check_output(["powershell.exe","-NoProfile","-NonInteractive","-Command",cmd], text=True).strip()
    jobs = json.loads(out) if out else []
    if isinstance(jobs, dict): jobs = [jobs]
    bad = []
    for j in jobs:
        c = j.get("CommandLine") or ""
        if "Get-CimInstance Win32_Process" in c and "ConvertTo-Json -Compress" in c: continue
        if re.search(r"[\\/]reditorsupport\.r-[^\\/]+[\\/]R[\\/](help[\\/]helpServer|languageServer)\.R",c,re.I): continue
        bad.append((j["Name"], j["ProcessId"]))
    require(not bad, f"Close active R/planner/simulation processes normally: {bad}. No process killed.")

@contextlib.contextmanager
def lock(store):
    p = store / "retirement.lock"
    with p.open("a+b") as f:
        if f.tell() == 0: f.write(b"0"); f.flush()
        f.seek(0)
        if os.name == "nt":
            import msvcrt
            msvcrt.locking(f.fileno(), msvcrt.LK_NBLCK, 1)
        else:
            import fcntl
            fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
        try: yield
        finally:
            if os.name == "nt": f.seek(0); msvcrt.locking(f.fileno(), msvcrt.LK_UNLCK, 1)

def preflight_run(src, spec, hashes):
    safe_ancestors(src)
    for rel,h in hashes.items():
        p=member_path(src,rel); safe_ancestors(p)
        require(sha(p)==h, "Frozen source artifact differs: "+str(p))
    status = csvrows((src/"control/RUN_STATUS.csv").read_bytes())
    require(len(status)==1 and status[0]["status"]=="COMPLETE" and status[0]["source_commit"]==spec["commit"], "Source status differs")

def ledger_summary(src, workspace, raw_count, stage):
    db = src/"control/scientific_fit_authorization/authorization_ledger_v2.sqlite"
    safe_ancestors(db)
    # Inspect a copy; do not let SQLite create or modify sidecars in original evidence.
    with tempfile.TemporaryDirectory(dir=workspace) as t:
        copy = Path(t)/db.name
        for suffix in ("","-wal","-shm"):
            p=Path(str(db)+suffix)
            if p.exists():
                s=safe_stat(p); shutil.copyfile(p,Path(str(copy)+suffix))
                require(signature(safe_stat(p))==signature(s),"Ledger changed")
        with contextlib.closing(sqlite3.connect(copy.as_uri()+"?mode=ro",uri=True)) as con:
            require(con.execute("PRAGMA quick_check").fetchall()==[("ok",)], "Ledger quick_check failed")
            g=con.execute("SELECT attempted_fits,completed_fits,next_event_id FROM global_accounting WHERE id=1").fetchone()
            rows=con.execute("SELECT state,count(*),sum(requested_fits) FROM reservations GROUP BY state").fetchall()
            counts={s:{"blocks":n,"fits":f} for s,n,f in rows}
            require(g is not None and "RESERVED" not in counts and counts.get("COMPLETED",{}).get("fits")==g[1]
                    and sum(r["fits"] for r in counts.values())==g[0], "Ledger accounting mismatch")
            require(counts["COMPLETED"]["blocks"]==raw_count and g[1]==raw_count*200, "Ledger/checkpoint reconciliation mismatch")
            last=con.execute("SELECT event_id,event_sha256 FROM authorization_events ORDER BY event_id DESC LIMIT 1").fetchone()
            require(last is not None and last[0]+1==g[2], "Ledger terminal event mismatch")
            require(stage!="final" or g[0]==g[1], "FINAL attempted/completed mismatch")
    return {"attempted_fits":g[0],"completed_fits":g[1],"states":counts,"last_event_id":last[0],"last_event_sha256":last[1]}

class HashReader:
    def __init__(self, f): self.f=f; self.h=hashlib.sha256()
    def read(self,n=-1):
        b=self.f.read(n); self.h.update(b); return b

def build(src, dest, spec, label, expected_points, hashes, check_ledger=True):
    # Dest is a new directory. A failed attempt leaves only these derived files; no source changes.
    dest.mkdir()
    archive=dest/"retained_artifacts.tar.gz"; manifest=dest/"file_inventory.jsonl.gz"
    if check_ledger: ledger=ledger_summary(src,dest,spec["raw_files"],label.split("/")[0])
    else: ledger={}
    count=raw_count=total=raw_bytes=0; point_counts=Counter(); final_blocks={}
    with gzip.open(archive,"wb",compresslevel=3) as g, tarfile.open(fileobj=g,mode="w|",format=tarfile.PAX_FORMAT) as tf, gzip.open(manifest,"wt",encoding="utf-8",compresslevel=3,newline="\n") as m:
        for p,s in walk(src):
            rel=p.relative_to(src).as_posix(); match=raw_match(rel)
            r={"path":rel,"bytes":s.st_size,"mtime_ns":s.st_mtime_ns,"retired_raw":bool(match)}
            if match:
                tau,bank,k,stage,round_,block,n=match.groups()
                require(int(bank) in range(1,41) and int(block)>0 and int(n)>0, "Checkpoint identity: "+rel)
                if expected_points is not None:
                    require(stage=="independent_final_scientific_block" and round_=="0" and 1<=int(block)<=9801 and (int(block)-1)%200==0,"FINAL block identity")
                    key=(tau,int(bank),int(k),int(n))
                    require(key in expected_points,"Unexpected FINAL point: "+rel)
                    mask=1<<((int(block)-1)//200); old=final_blocks.get(key,0)
                    require(not old & mask,"Duplicate FINAL block: "+rel)
                    final_blocks[key]=old|mask; point_counts[key]+=1
                r["sha256"]=sha(p); raw_count+=1; raw_bytes+=s.st_size
            else:
                ti=tarfile.TarInfo(rel); ti.size=s.st_size; ti.mtime=s.st_mtime_ns//10**9; ti.mode=0o644
                with p.open("rb") as f:
                    reader=HashReader(f); tf.addfile(ti,reader); r["sha256"]=reader.h.hexdigest()
                if rel in hashes: require(r["sha256"]==hashes[rel],"Frozen retained artifact changed: "+rel)
            same_stat(p,r); m.write(json.dumps(r,separators=(",",":"))+"\n")
            count+=1; total+=s.st_size
            if count%25000==0: log(f"PACK {label} files={count:,}/{spec['files']:,} raw={raw_count:,}")
    require((count,total,raw_count,raw_bytes)==tuple(spec[k] for k in ("files","bytes","raw_files","raw_bytes")), f"Inspection inventory differs: {label}: {(count,total,raw_count,raw_bytes)}")
    if expected_points is not None:
        require(point_counts==expected_points and all(v==(1<<50)-1 for v in final_blocks.values()),"FINAL point/block mismatch")
    verify_archive(archive, manifest, spec, label, hashes)
    verify_snapshot(src, manifest, spec)
    rec={"schema":"adaptive031_compact_retirement_v1","label":label,"source":str(src),"expected":spec,"ledger":ledger,
         "archive_sha256":sha(archive),"manifest_sha256":sha(manifest),"archive_bytes":archive.stat().st_size,
         "manifest_bytes":manifest.stat().st_size,"raw_payloads_preserved":False,"verification":"PASS_ALL_RETAINED_FILE_HASHES_AND_SOURCE_INVENTORY"}
    atomic_json(dest/"VERIFIED.json",rec)
    return rec

def verify_archive(a,m,spec,label, hashes):
    count=raw_count=total=raw_bytes=0; checked=set()
    with tarfile.open(a,mode="r|gz") as tf:
        for r in read_manifest(m):
            count+=1;total+=r["bytes"]
            if r["retired_raw"]: raw_count+=1;raw_bytes+=r["bytes"];continue
            e=tf.next()
            require(e is not None and e.isfile() and e.name==r["path"] and e.size==r["bytes"],"Retained archive member mismatch")
            with tf.extractfile(e) as f: require(hashlib.file_digest(f,"sha256").hexdigest()==r["sha256"],"Retained content hash mismatch: "+e.name)
            if e.name in hashes: require(r["sha256"]==hashes[e.name],"Frozen evidence mismatch");checked.add(e.name)
            if count%100000==0: log(f"VERIFY {label} inventory_rows={count:,}")
        require(tf.next() is None,"Unexpected archive member")
    require(checked==set(hashes),"Missing frozen artifact in retained archive")
    require((count,total,raw_count,raw_bytes)==tuple(spec[k] for k in ("files","bytes","raw_files","raw_bytes")),"Verification accounting mismatch")

def verify_snapshot(src, manifest, spec):
    for r in read_manifest(manifest): same_stat(member_path(src,r["path"]),r)
    n=sum(1 for _ in walk(src))
    require(n==spec["files"],"Source inventory changed before retirement")

def verified_receipt(dest,src,spec,label):
    safe_ancestors(dest)
    for name in ("VERIFIED.json","retained_artifacts.tar.gz","file_inventory.jsonl.gz"): safe_ancestors(dest/name)
    r=json.loads((dest/"VERIFIED.json").read_text())
    require(r["schema"]=="adaptive031_compact_retirement_v1" and r["label"]==label and r["source"]==str(src) and r["expected"]==spec and not r["raw_payloads_preserved"] and r["verification"]=="PASS_ALL_RETAINED_FILE_HASHES_AND_SOURCE_INVENTORY","Receipt scope mismatch")
    for name,k in (("retained_artifacts.tar.gz","archive_sha256"),("file_inventory.jsonl.gz","manifest_sha256")):
        require(sha(dest/name)==r[k],"Verified artifact changed: "+name)
    return r

def marker(src,dest,rec):
    if not src.exists(): src.mkdir()
    safe_ancestors(src)
    names={p.name for p in src.iterdir()}
    require(names <= {MARKER,MARKER+".tmp"},"Original path is not an empty retirement marker")
    atomic_json(src/MARKER,{"schema":"adaptive031_compact_retirement_v1","status":"RETIRED_NOT_RESUMABLE","evidence":str(dest),"receipt_sha256":sha(dest/"VERIFIED.json"),"raw_payloads_permanently_retired":True,"instruction":"Use retained summaries; never Resume this run."})

def check_remaining(q, manifest):
    # Recovery after interrupted deletion: any remaining file must match its recorded identity.
    # All remaining files must match the recorded inventory, including byte hashes.
    found=0
    for r in read_manifest(manifest):
        p=member_path(q,r["path"])
        if p.exists():
            same_stat(p,r); require(sha(p)==r["sha256"],"Changed quarantine artifact: "+str(p));found+=1
    require(found==sum(1 for _ in walk(q)),"Unexpected quarantine artifact")

def retire_one(src,dest,spec,label,points,hashes,apply,check_ledger=True):
    q=src.with_name(src.name+".compact_retirement_pending")
    built_now = False
    if dest.exists():
        if not (dest/"VERIFIED.json").is_file():
            require(not q.exists() and not (src/MARKER).exists(),"Incomplete retained archive with retirement already begun")
            raise RuntimeError(f"Incomplete derived archive at {dest}; source untouched. Use --discard-incomplete {label} to remove only the incomplete derived archive, then rerun.")
        rec=verified_receipt(dest,src,spec,label)
    else:
        require(not q.exists() and not (src/MARKER).exists(),"Retired or pending source has no verified archive")
        preflight_run(src,spec,hashes)
        require(shutil.disk_usage(dest.parent).free > spec["bytes"]-spec["raw_bytes"]+GIB,"Insufficient space for one run's retained artifacts")
        rec=build(src,dest,spec,label,points,hashes,check_ledger)
        built_now=True
    if not apply: return rec
    if check_ledger: no_writers()
    if (dest/"RETIRED.json").exists():
        require(not q.exists() and (src/MARKER).is_file(),"Retired receipt does not match source marker")
        mark=json.loads((src/MARKER).read_text())
        require(mark.get("receipt_sha256")==sha(dest/"VERIFIED.json") and mark.get("status")=="RETIRED_NOT_RESUMABLE","Retired marker differs")
        log(f"ALREADY_RETIRED {label}");return rec
    if q.exists():
        log(f"RECOVER_PENDING_RETIREMENT {label}")
        check_remaining(q,dest/"file_inventory.jsonl.gz")
    elif (src/MARKER).is_file():
        # Deletion finished, receipt not yet published.
        marker(src,dest,rec)
        atomic_json(dest/"RETIRED.json",{"label":label,"status":"RETIRED","completed_unix":time.time(),"raw_files_retired":spec["raw_files"]})
        return rec
    else:
        preflight_run(src,spec,hashes)
        if not built_now: verify_snapshot(src,dest/"file_inventory.jsonl.gz",spec)
        safe_ancestors(q); require(not q.exists(),"Pending path exists")
        src.rename(q)
    marker(src,dest,rec)
    log(f"RETIRING {label} raw_checkpoints={spec['raw_files']:,}; all other file bytes verified and retained")
    shutil.rmtree(q)
    require(not q.exists(),"Pending source still exists")
    atomic_json(dest/"RETIRED.json",{"label":label,"status":"RETIRED","completed_unix":time.time(),"raw_files_retired":spec["raw_files"]})
    log(f"RETIRED {label} estimated logical reduction={(spec['bytes']-rec['archive_bytes']-rec['manifest_bytes'])/GIB:.3f} GiB")
    return rec

def preserve_repro(repo,store,paper):
    d=store/"reproducibility";d.mkdir(exist_ok=True)
    rec=d/"IDENTITIES.json"
    if rec.exists():
        for n,h in json.loads(rec.read_text())["sha256"].items(): require(sha(d/n)==h,"Reproducibility artifact differs")
        return
    # New derived copies only; no source modification, no remote/push.
    expected={}
    def verified_copy(src,name,h):
        safe_ancestors(src); require(sha(src)==h,"Input identity differs: "+str(src))
        dest=d/name
        if not dest.exists(): shutil.copyfile(src,dest)
        require(sha(dest)==h,"Copied input mismatch: "+name); expected[name]=h
    verified_copy(paper,"Adaptive031_Compact_Paper_Evidence.zip",PAPER_SHA)
    dll=repo/".cpp-r-library-0.3.1/crossoverAccel/libs/x64/crossoverAccel.dll"
    verified_copy(dll,"crossoverAccel_0.3.1.dll",DLL_SHA)
    for commit in COMMITS:
        require(subprocess.check_output(["git","-C",str(repo),"rev-parse",commit],text=True).strip()==commit,"Git commit missing")
        name=commit+".zip";out=d/name
        # Rebuild if no completed receipt exists; never overwrite source.
        tmp=d/(name+".tmp")
        subprocess.run(["git","-C",str(repo),"archive","--format=zip","--output="+str(tmp),commit],check=True)
        with zipfile.ZipFile(tmp) as z: require(z.testzip() is None and len(z.namelist())>0,"Git source archive failed")
        os.replace(tmp,out);expected[name]=sha(out)
    atomic_json(rec,{"sha256":expected,"source_commits":COMMITS})
    log("REPRODUCIBILITY_SNAPSHOTS=PASS")

def main():
    ap=argparse.ArgumentParser()
    ap.add_argument("--root",type=Path,default=ROOT);ap.add_argument("--paper",type=Path,default=Path.home()/"Downloads/Adaptive031_Compact_Paper_Evidence.zip")
    ap.add_argument("--apply",action="store_true");ap.add_argument("--authorization");ap.add_argument("--discard-incomplete",choices=EXPECTED)
    ap.add_argument("--run",choices=list(EXPECTED)+["all"],default="all")
    a=ap.parse_args()
    check_package()
    require(not (a.apply or a.discard_incomplete) or a.authorization==ACK,"Explicit compact-retirement authorization required")
    root=a.root.resolve();repo=root/REL_REPO;prod=repo/REL_PROD;store=root/REL_STORE
    safe_ancestors(root);safe_ancestors(prod);safe_ancestors(store)
    require(repo.is_dir() and prod.is_dir(),"Repository/production missing")
    points,hashes=paper_check(a.paper)
    no_writers()
    require(not subprocess.check_output(["git","-C",str(repo),"ls-files","--",REL_PROD.as_posix()],text=True).strip(),"Tracked production files exist: refusal")
    if not a.apply and not a.discard_incomplete:
        for label,spec in EXPECTED.items():
            stage,p=label.split("/");src=prod/stage/("profile_"+p)
            d=store/label.replace("/","_")
            q=src.with_name(src.name+".compact_retirement_pending")
            if d.exists() and (d/"VERIFIED.json").exists(): verified_receipt(d,src,spec,label)
            else: preflight_run(src,spec,hashes[label])
        log("PREFLIGHT=PASS; NO SOURCE OR RETAINED OUTPUT WRITES; NO DELETIONS");return
    store.mkdir(parents=True,exist_ok=True)
    with lock(store):
        if a.discard_incomplete:
            label=a.discard_incomplete;stage,p=label.split("/");src=prod/stage/("profile_"+p);d=store/label.replace("/","_")
            require(d.is_dir() and not (d/"VERIFIED.json").exists() and not src.with_name(src.name+".compact_retirement_pending").exists(),"Cannot discard verified or pending archive")
            preflight_run(src,EXPECTED[label],hashes[label]);safe_ancestors(d)
            require(all(p.name in {"retained_artifacts.tar.gz","file_inventory.jsonl.gz","VERIFIED.json.tmp"} or p.name.startswith("tmp") for p in d.iterdir()),"Unexpected incomplete archive content")
            # Refuse reparse points in derived tree.
            for _ in walk(d): pass
            shutil.rmtree(d);log("INCOMPLETE_DERIVED_ARCHIVE_DISCARDED");return
        preserve_repro(repo,store,a.paper)
        # Check every untouched run against the earlier audited evidence before any retirement.
        for label,spec in EXPECTED.items():
            stage,p=label.split("/");src=prod/stage/("profile_"+p);d=store/label.replace("/","_")
            if (d/"VERIFIED.json").exists(): verified_receipt(d,src,spec,label)
            else: preflight_run(src,spec,hashes[label])
        start=shutil.disk_usage(root).free
        result=[]
        for label in sorted(EXPECTED, key=lambda x: (not x.startswith("final/"), x)):
            spec=EXPECTED[label]
            if a.run!="all" and label!=a.run:continue
            stage,p=label.split("/");src=prod/stage/("profile_"+p);d=store/label.replace("/","_")
            rec=retire_one(src,d,spec,label,points[p] if stage=="final" else None,hashes[label],True)
            result.append({"run":label,"original_bytes":spec["bytes"],"archived_bytes":rec["archive_bytes"]+rec["manifest_bytes"],"raw_files_retired":spec["raw_files"],"completed_fits":rec["ledger"]["completed_fits"]})
        all_done=all((store/label.replace("/","_")/"RETIRED.json").exists() for label in EXPECTED)
        atomic_json(store/"LATEST_REPORT.json",{"run_results":result,"all_eight_retired":all_done,"free_bytes_before":start,"free_bytes_after":shutil.disk_usage(root).free,"scientific_fits":0})
        log("COMPACT_RETENTION="+("ALL_EIGHT_COMPLETE" if all_done else "SELECTED_RUN_COMPLETE"))
        log("REPORT="+str(store/"LATEST_REPORT.json")); log(f"FREE_GIB_NOW={shutil.disk_usage(root).free/GIB:.3f}")
if __name__=="__main__":
    try: main()
    except (Exception,KeyboardInterrupt) as e:
        log("STOPPED: "+str(e));sys.exit(1)
