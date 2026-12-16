"""Tiny synthetic fixtures; no simulations or user data."""
import tempfile, tarfile, json, sqlite3
from pathlib import Path
import retire_adaptive031 as r

def fixture(d):
    src=d/"profile_a";src.mkdir()
    (src/"control").mkdir()
    status=b"status,source_commit\nCOMPLETE,abc\n"
    (src/"control/RUN_STATUS.csv").write_bytes(status)
    ck=src/"tau_0p2/bank_001/checkpoints/k10";ck.mkdir(parents=True)
    for i in range(1,51): (ck/f"part_independent_final_scientific_block_iter200_round0_block{1+(i-1)*200}_n178.rds").write_bytes(b"raw"+bytes([i]))
    (src/"summary.csv").write_text("x,y\n1,3\n")
    items=list(r.walk(src));spec={"commit":"abc","files":len(items),"bytes":sum(s.st_size for p,s in items),"raw_files":50,"raw_bytes":200}
    return src,d/"compact",spec,{("0p2",1,10,178):50},{"control/RUN_STATUS.csv":r.bytes_sha(status)}

def fail(fn,expected):
    try: fn()
    except RuntimeError as e: assert expected in str(e),str(e)
    else: raise AssertionError("Expected failure: "+expected)
def run(src,dest,spec,pts,hashes,apply=False):
    return r.retire_one(src,dest,spec,"final/a",pts,hashes,apply,False)

with tempfile.TemporaryDirectory() as tmp:
    d=Path(tmp);src,dest,spec,pts,h=fixture(d)
    run(src,dest,spec,pts,h)
    assert len(list(r.walk(src)))==52
    with tarfile.open(dest/"retained_artifacts.tar.gz") as tf:
        assert set(tf.getnames())=={"control/RUN_STATUS.csv","summary.csv"}
        assert tf.extractfile("summary.csv").read()==(src/"summary.csv").read_bytes()
    run(src,dest,spec,pts,h,True)
    assert {p.name for p in src.iterdir()}=={r.MARKER}
    run(src,dest,spec,pts,h,True)
    print("FIXTURE_RETIREMENT_IDEMPOTENCY=PASS")
with tempfile.TemporaryDirectory() as tmp:
    src,dest,spec,pts,h=fixture(Path(tmp));run(src,dest,spec,pts,h)
    with (dest/"retained_artifacts.tar.gz").open("ab") as f:f.write(b"corrupt")
    fail(lambda:run(src,dest,spec,pts,h,True),"Verified artifact changed")
    assert len(list(r.walk(src)))==52
    print("TAMPER_REJECTED_SOURCE_PRESERVED=PASS")
with tempfile.TemporaryDirectory() as tmp:
    src,dest,spec,pts,h=fixture(Path(tmp));run(src,dest,spec,pts,h)
    (src/"summary.csv").write_text("changed")
    fail(lambda:run(src,dest,spec,pts,h,True),"Source changed")
    assert len(list(r.walk(src)))==52
    print("CHANGED_SOURCE_REJECTED=PASS")
with tempfile.TemporaryDirectory() as tmp:
    src,dest,spec,pts,h=fixture(Path(tmp));run(src,dest,spec,pts,h)
    q=src.with_name(src.name+".compact_retirement_pending");src.rename(q)
    next(q.glob("tau_*/bank_*/checkpoints/k*/*.rds")).unlink()
    run(src,dest,spec,pts,h,True)
    assert not q.exists() and (src/r.MARKER).exists()
    print("INTERRUPTED_RETIREMENT_RECOVERY=PASS")
with tempfile.TemporaryDirectory() as tmp:
    src,dest,spec,pts,h=fixture(Path(tmp))
    fail(lambda:run(src,dest,spec,{("0p2",1,10,177):50},h),"Unexpected FINAL point")
    assert len(list(r.walk(src)))==52 and not (dest/"VERIFIED.json").exists()
    print("WRONG_POINT_REJECTED=PASS")
with tempfile.TemporaryDirectory() as tmp:
    d=Path(tmp);src,dest,spec,pts,h=fixture(d)
    db=src/"control/scientific_fit_authorization/authorization_ledger_v2.sqlite";db.parent.mkdir()
    con=sqlite3.connect(db)
    con.executescript("CREATE TABLE global_accounting(id,attempted_fits,completed_fits,next_event_id); INSERT INTO global_accounting VALUES(1,10000,10000,2); CREATE TABLE reservations(state,requested_fits); CREATE TABLE authorization_events(event_id,event_sha256); INSERT INTO authorization_events VALUES(1,'abc');")
    con.executemany("INSERT INTO reservations VALUES('COMPLETED',200)",[()]*50);con.commit();con.close()
    assert r.ledger_summary(src,d,50,"final")["completed_fits"]==10000
    fail(lambda:r.ledger_summary(src,d,49,"final"),"Ledger/checkpoint reconciliation mismatch")
    print("LEDGER_RECONCILIATION_FIXTURE=PASS")
print("COMPACT_RETENTION_FIXTURES=PASS; SCIENTIFIC_FITS=0")
