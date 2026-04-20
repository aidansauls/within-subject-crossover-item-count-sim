# within-subject-crossover-item-count-sim

Monte Carlo simulation study of item-count effects on sample size requirements
in within-subject crossover educational research.

This repository contains the complete, reproducible simulation pipeline for an
item-count study of balanced 2×2 within-subject crossover designs. The study
evaluates how the number of items on each test form — ranging from 5 to 50
items — changes the minimum sample size required to satisfy common planning
criteria for statistical power and estimation precision.

---

## What this repository contains

- **Full simulation pipeline** (`src/pipeline/run_threshold_search.R`) for
  computing minimum sample sizes across 10 item-count levels (k = 5 to 50,
  in steps of 5) and 20 planning criteria.
- **Authoritative threshold results** — 200 (k, criterion) pairs committed
  directly to
  `outputs/threshold_search/paper_main/final_thresholds_authoritative.csv`.
- **All manuscript figures and tables**, regenerable from the committed
  threshold data in under one minute.
- **YAML configuration files** (`config/`) and a **shared R module library** to
  support full independent reproduction.

---

## What this repository does NOT contain

- **Failure-mode analyses.** A planned follow-up paper will examine
  how violations of clean-condition assumptions (attrition, carryover,
  noncompliance, ceiling/floor effects, and others) affect the thresholds
  derived here. Those scripts and outputs are maintained separately.

- **Manuscript drafts.** This is a reproducibility and code release, not a
  manuscript bundle. The manuscript is maintained separately and is not
  required to verify or rerun the released results.

---

## Study focus

The study asks a single practical question: **How does the number of items per
test form affect the sample size a researcher needs for a within-subject
crossover study?**

- **Design:** Balanced 2×2 within-subject crossover. Each participant completes
  two test forms (treatment and control) in counterbalanced order across two
  periods.
- **Item counts evaluated:** k = 5, 10, 15, 20, 25, 30, 35, 40, 45, 50.
- **Treatment effect:** τ = 0.30, fixed (moderate effect size on the IRT logit
  scale).
- **Item response model:** Two-parameter logistic (2PL) IRT, with item
  parameters sampled from realistic educational test distributions.
- **Analysis model:** Mixed-effects model with a random participant intercept
  for the within-subject comparison.
- **Planning criteria:** 20 criteria spanning four metric families — statistical
  power and ±30 %, ±20 %, ±10 % estimation precision — each evaluated at five
  replication-probability targets (50 %, 80 %, 95 %, 99 %, 100 %).

---

## Design summary

```
                Period 1          Period 2
Sequence AB:    Form A (Trt)      Form B (Ctl)
Sequence BA:    Form B (Ctl)      Form A (Trt)
```

Participants are randomly assigned to a sequence arm. The treatment effect is
estimated as the within-subject contrast, controlling for period and sequence.

---

## Main authoritative output

The single canonical result file is:

```
outputs/threshold_search/paper_main/final_thresholds_authoritative.csv
```

This file contains **200 rows** (10 k-values × 20 criteria). Each row records
the minimum sample size at which a given planning criterion is first met and
then confirmed as stable. All manuscript figures and tables are derived from
this file alone.

Key columns:

| Column | Description |
|---|---|
| `k` | Items per form |
| `criterion` | Planning criterion (e.g., `pow_95`, `p30_80`) |
| `first_n` | Smallest n at which the criterion is met |
| `stab_n` | Smallest n at which the criterion is stably confirmed |
| `stability_label` | Stability classification (e.g., `confirmed`, `boundary`) |
| `stage` | Pipeline stage that produced this row |

---

## Repository structure

```
within-subject-crossover-item-count-sim/
├── README.md
├── LICENSE
├── .gitignore
├── setup.bat                 # Check R install and packages
├── smoke_test.bat            # Fast end-to-end validation (~2-5 min)
├── run_paper_outputs.bat     # Regenerate figures/tables from committed data (~1 min)
├── run_full_search.bat       # Full pipeline from scratch (~20-40 h)
├── make_user_config.bat      # Create a custom config from the template
│
├── config/              # YAML pipeline configuration files
│   ├── paper_main.yml          # Canonical config (k=5-50, full iter budgets)
│   ├── smoke_test.yml          # Fast validation config (k=10, reduced budgets)
│   ├── templates/
│   │   └── user_config_template.yml  # Starting point for custom runs
│   └── README.md               # Documents all config settings
│
├── src/
│   ├── core/            # R modules sourced by pipeline (not run directly)
│   │   ├── threshold_search_engine.R
│   │   ├── item_generation_2pl.R
│   │   ├── paired_coupled_allocation.R
│   │   ├── pipeline_logger.R
│   │   └── crossover_data_generation.R
│   ├── pipeline/        # Main pipeline entry points (run via bat launchers)
│   │   ├── run_threshold_search.R            # Step 1: adaptive Monte Carlo search
│   │   ├── build_authoritative_thresholds.R  # Step 2: assemble 200-row result
│   │   └── make_item_count_outputs.R         # Step 3: figures and tables
│   ├── reporting/       # Reporting helpers (called by make_item_count_outputs.R)
│   │   └── make_item_count_table_images.R
│   └── utils/           # Shared utilities
│       └── load_config.R   # YAML config loader
│
├── examples/            # Runnable examples
│   └── run_smoke_test.R
│
├── outputs/
│   ├── threshold_search/paper_main/
│   │   ├── final_thresholds_authoritative.csv  # ← PRIMARY RESULT (200 rows)
│   │   └── integrated/                         # Per-k grids (k5–k50)
│   └── item_count_paper/
│       ├── figures/main/        # Released figures (PNG)
│       ├── figures/supplement/  # Released supplement figure (PNG)
│       ├── tables/main/         # Released tables (CSV)
│       └── tables/supplement/   # Released supplement tables (CSV)
│
├── docs/                # Methods overview, quickstart, reproducibility guide
└── future_work/         # Notes on planned follow-up research
```

See [docs/OUTPUT_MAP.md](docs/OUTPUT_MAP.md) for a complete file-by-file
listing of every committed output.

---

## Getting started

See [docs/QUICKSTART.md](docs/QUICKSTART.md) for a step-by-step guide.
See [docs/REPRODUCIBILITY.md](docs/REPRODUCIBILITY.md) for the full guide.

**Step 0 — Check environment (once):**

```bat
setup.bat
```

**Step 1 — Smoke test: fast end-to-end validation (~2–5 min):**

```bat
smoke_test.bat
```

**Step 2 — Regenerate figures and tables from committed data (< 1 min):**

```bat
run_paper_outputs.bat
```

Or directly:

```r
# From the repository root:
Rscript src/pipeline/make_item_count_outputs.R
```

This reads `outputs/threshold_search/paper_main/final_thresholds_authoritative.csv`
and writes all manuscript figures and tables to `outputs/item_count_paper/` by default.

To write to a different parent folder, set `OUTPUT_PARENT` before running:

```bat
SET OUTPUT_PARENT=my_custom_run
run_paper_outputs.bat
```

Outputs will go to `outputs/my_custom_run/figures/`, `outputs/my_custom_run/tables/`, etc.
The default (`item_count_paper`) is used when `OUTPUT_PARENT` is not set.

**Full path — re-run the simulation from scratch (~20–40 hours):**

```bat
run_full_search.bat
```

Or directly:

```bash
# Linux / macOS:
THRESHOLD_RUN_MODE=paper_main Rscript src/pipeline/run_threshold_search.R
Rscript src/pipeline/build_authoritative_thresholds.R
Rscript src/pipeline/make_item_count_outputs.R
```

```r
# Windows (set environment variable inside R session):
Sys.setenv(THRESHOLD_RUN_MODE = "paper_main")
source("src/pipeline/run_threshold_search.R")
```

For required R packages, run `setup.bat` or see
`docs/REPRODUCIBILITY.md`.

---

## Current release status

The threshold simulation results are final (April 2026). This repository
contains everything needed to verify, rerun, and extend the released results.
The manuscript is maintained separately and is not part of this
reproducibility release.

---

## Future work

A planned follow-up will examine how violations of clean-condition assumptions
affect the thresholds derived here.

See [future_work/README_future_work.md](future_work/README_future_work.md) for
more detail.

---

## Citation

If you use this simulation pipeline or its outputs, please cite the
accompanying manuscript. Citation details will be added here on publication.

---

## License

[MIT License](LICENSE)
