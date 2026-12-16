# Evidence retention and compression

## Three separate layers

| Layer | Method | What survives |
|---|---|---|
| Active scientific run | Canonical 200-replication RDS checkpoints and authorization ledger | Raw per-replication evidence, required for exact resumption and arbitrary per-fit reanalysis |
| Historical completed-run retention | SHA-256 inventory of every file; streaming PAX tar + gzip (level 3) of **every non-checkpoint file**; compressed JSONL inventory | Seed and ledger evidence, point/criterion summaries, diagnostics, source/backend identity, logs; raw checkpoint identities and hashes but not payloads |
| Compact research deposit | Consolidated corrected point-count CSV, gzip level 9, timestamp zero | Every evaluated FINAL point and its numerator/denominator/validity counts, plus calibration and derived result tables |

The second layer is **not lossless compression of every replication**. The original raw RDS payloads were deliberately retired after complete-run and independent evidence validation. Their file hashes cannot recreate them. The retained non-checkpoint files can be extracted byte-for-byte. The third layer is lossless compression of an already aggregated CSV, not recovery of individual estimates or standard errors.

## Checkpoint retirement transaction used in December 2026

1. Bind the completed source commit and frozen result hashes to the previously audited evidence; stop competing processes.
2. Copy and inspect the SQLite ledger with a read-only connection; require terminal reservations, exact fit accounting and valid last event.
3. Stream a source inventory (relative name, size, mtime, SHA-256, raw-retirement flag); hash raw canonical checkpoint files but omit their contents from the tar stream. All other regular file contents enter the compressed archive.
4. Independently read the compressed archive and verify every retained member's bytes against the manifest. Reconcile the complete expected inventory and, for FINAL, all 50 canonical blocks at every expected 10,000-replication point.
5. Check the original snapshot has not changed; write VERIFIED.json binding the archive and manifest hashes, counts and ledger.
6. Only with explicit authorization rename the completed tree to a pending-retirement directory, write RETIRED_NOT_RESUMABLE marker, remove the quarantined raw tree, and publish RETIRED.json. Interrupted retirement can be resumed only after checking remaining contents against the verified inventory.
7. Retain source revisions, backend identity and corrected count evidence. This does not alter the science.

The exact historical tool is preserved in `historical/`, including its pinned inspection inventory, original manifest and test suite. **For reference only; do not run Apply against a live or unrelated run.** It is a historical one-time migration, not a universal retention implementation or automatic postprocessing stage of the current public estimator. The archived tool has its original machine-specific defaults and may differ from local process-guard adjustments during execution. Its synthetic fixture tests use only temporary fake files. The older source-snapshot mechanism used Git archive; exact raw Git blob source exports were subsequently independently verified and preserved.

The pinned historical contract covers eight completed SEARCH/FINAL roots: 5,886,101 files, 50,926,590,630 logical bytes (47.43 GiB); 3,125,725 canonical raw files of 34,958,573,847 logical bytes (32.56 GiB), representing 625,145,000 completed SEARCH and FINAL fits together. The corrected publication tables analyze only the 415,380,000 independent FINAL fits. These are source inventory sizes, not the measured final disk saving. The per-run measured archive size/verification receipts are on the original machine; the user reported `ALL_EIGHT_COMPLETE`. No new disk scan or retirement was performed while making this documentation.

## Reproduce the count compression (safe and read-only)

The original verified compact evidence ZIP must be available. Use a new output filename. This script never deletes or replaces a scientific artifact:

```text
python -B retention/pack_point_counts.py --compact /path/to/Adaptive031_Compact_Paper_Evidence.zip --out final_point_counts.csv.gz --receipt COUNT_COMPRESSION.json
```

The script verifies the original ZIP inventory and every SHA-256, validates the point counts and replication budget, compresses the exact CSV bytes with gzip, reads them back and requires byte equality. The JSON receipt records both SHA-256 values, both sizes, ratio, conditions, point and replication counts. The stored corrected CSV is 5,084,940 bytes; regenerated gzip is 546,919 bytes (~9.30:1, ~89.24% reduction). This ratio is for **the point CSV only**. Gzip implementation/version may change the archive byte hash, even when decompressed content is identical.

## What to retain from future research

Keep the raw checkpoint tree until independent validation is complete. If arbitrary replication-level reassessment is needed, retain raw files or losslessly archive them. Any future automatic compact mode must be explicit, validate supported inference metrics and bind source/data provenance, and transition the completed run to non-resumable only after verification. Do not delete raw evidence to improve reported storage statistics.
