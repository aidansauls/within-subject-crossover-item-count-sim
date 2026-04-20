# QUICKSTART

A step-by-step guide to verifying, exploring, and (optionally) re-running the
within-subject crossover item-count simulation pipeline.

---

## Prerequisites

- **R ≥ 4.3.0** with the packages listed in `docs/REPRODUCIBILITY.md`
- Windows (bat launchers) or any OS (direct `Rscript` calls)
- No Python, Docker, or internet access required after package installation

---

## 1 — Verify the environment (2 min)

Open a terminal in the repo root and run:

```bat
Rscript -e "source('src/utils/load_config.R'); load_pipeline_config('config/paper_main.yml'); cat('OK\n')"
```

Expected output: `OK`  
If you see package-not-found errors, install the missing packages first (see
`docs/REPRODUCIBILITY.md § Package installation`).

---

## 2 — Smoke test: fast end-to-end check (2–5 min)

Double-click **`smoke_test.bat`**, or from a terminal:

```bat
smoke_test.bat
```

This runs the Monte Carlo engine for k=10 only with a reduced iteration budget
(config/smoke_test.yml). It verifies:

- YAML config loads without errors
- All core modules in `src/core/` are importable
- The Monte Carlo engine completes at least one k-level
- Output directories are created under `outputs/threshold_search/smoke_test/`

**The smoke-test outputs are for pipeline validation only. Do not use them
for analysis.**

---

## 3 — Inspect pre-computed results (instant)

The published results are already present at:

```
outputs/threshold_search/paper_main/    — raw threshold search data (10 k-levels)
outputs/item_count_paper/tables/        — manuscript tables (CSV)
outputs/item_count_paper/figures/       — manuscript figures (PNG)
```

Open any CSV in Excel or R:

```r
thresholds <- read.csv("outputs/threshold_search/paper_main/final_thresholds_authoritative.csv")
head(thresholds)
```

See `docs/OUTPUT_MAP.md` for a description of every output file.

---

## 4 — Regenerate figures and tables only (5–10 min)

To regenerate all manuscript figures and tables from the pre-computed threshold
data (no simulation required):

```bat
run_paper_outputs.bat
```

Or directly:

```bat
Rscript src/pipeline/make_item_count_outputs.R
```

Outputs overwrite `outputs/item_count_paper/` in place.

---

## 5 — Full pipeline re-run (~20–40 h)

To reproduce everything from scratch (threshold search → authoritative table →
figures and tables):

```bat
run_full_search.bat
```

This runs sequentially. For parallel execution across k-levels see
`docs/REPRODUCIBILITY.md § Parallel execution`.

---

## Directory structure

```
config/                   YAML configuration files
  paper_main.yml            Canonical pipeline config (k=5-50, full iter budgets)
  smoke_test.yml            Smoke-test config (k=10, reduced iter budgets)
  templates/
    user_config_template.yml  Starting point for custom runs
  README.md                 Documents all config settings

src/
  core/                   Core R modules (sourced by pipeline scripts)
    crossover_data_generation.R
    item_generation_2pl.R
    paired_coupled_allocation.R
    pipeline_logger.R
    threshold_search_engine.R
  pipeline/               Main pipeline entry points
    run_threshold_search.R      Step 1: adaptive Monte Carlo threshold search
    build_authoritative_thresholds.R  Step 2: consolidate results
    make_item_count_outputs.R   Step 3: generate figures and tables
  reporting/              Reporting helper (called by make_item_count_outputs.R)
    make_item_count_table_images.R
  utils/
    load_config.R           YAML config loader

examples/               Runnable examples
  run_smoke_test.R

docs/
  QUICKSTART.md           This file
  METHODS_OVERVIEW.md     Statistical methods
  OUTPUT_MAP.md           Description of all output files
  REPRODUCIBILITY.md      Full reproducibility guide
```

---

## Common issues

| Symptom | Fix |
|---------|-----|
| `Error: could not find function` | Install missing R packages (see REPRODUCIBILITY.md) |
| `Source not found` errors | Run from the repo root directory |
| Smoke test passes but full run fails at k=5 | Expected — k=5 has very long Tier 3–4 searches; see REPRODUCIBILITY.md |
| Figures look different from paper | Check that you are using the pre-computed data, not smoke-test output |
