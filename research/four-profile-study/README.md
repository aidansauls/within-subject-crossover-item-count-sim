# Four-profile study: reproducibility and evidence retention

This directory contains the analysis scripts for the corrected four-profile study, distinct from the legacy R-only study and the standalone crossoverAccel 0.3.2 estimator. The scripts regenerate tables and figures from the retained aggregate count evidence, not by running a scientific simulation.

## Source and outputs

- `reproduce.py`: one-command checksum validation, aggregate reconstruction and figure export. Writes a timestamped readable log, JSON receipt with source hashes/dependency versions/stage exit codes, and SHA-256 inventory of generated outputs.
- `analysis/`: the original selected-grid table, conservative comparison, and scaling scripts.
- `verify_tables.py`: calls the original scripts and independently compares nine reference tables against regenerated tables.
- `make_figures.py`: generates five scientific figures in SVG, PDF and 300-DPI PNG from the result tables.
- `retention/`: historical storage workflow specification, original one-time retirement source and fixture tests, and safe, non-destructive gzip count export.
- `logs/RETENTION_FIXTURES.txt`: actual newly executed synthetic storage tests, with no production fits.

The corrected study's compact research data, paper tables, figures and result-bearing audit records are in a separate research deposit pending release. The code is public now so the method is inspectable. This source-only directory alone does **not** reproduce numbers without the count dataset and reference tables.

## Run after obtaining the research deposit

Python 3.12 recommended. From this directory:

```text
python -m pip install -r requirements.txt
python -B reproduce.py --bundle /path/to/extracted-study-deposit --output /path/to/new-reproduced-results
```

The output directory must be new and external to the source and evidence trees. The script checks the manifest supplied with the data bundle; writes to the new output directory only; and fails if any reference table disagrees. It never calls R, performs new model fits, or retires raw data.

## Storage

See [evidence retention and compression](retention/README.md). The study used compressed archives of all non-checkpoint evidence after verification and deliberate post-audit retirement of raw checkpoint payloads, not lossless compression of every replication. The analysis deposit retains corrected aggregate counts, which can be independently reanalyzed without millions of raw files.

**Historical deletion code is archived for provenance only. Do not run Apply against a live or unrelated run.** New compact count compression is safe and non-destructive.
