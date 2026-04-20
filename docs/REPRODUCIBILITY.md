# Reproducibility Guide

**Study:** Item-count simulation for within-subject crossover educational designs  
**Scope:** This guide covers the item-count paper only (k = 5–50, τ = 0.30).

---

## What is the canonical output?

The single authoritative result file is:

```
outputs/threshold_search/paper_main/final_thresholds_authoritative.csv
```

This is a 200-row table (10 k-values × 20 planning criteria). All manuscript
figures and tables in this release are derived from this file. You do not
need to re-run the Monte Carlo simulation to reproduce the manuscript outputs.

---

## What is already committed

| Already committed | Location |
|---|---|
| Authoritative threshold table (200 rows) | `outputs/threshold_search/paper_main/final_thresholds_authoritative.csv` |
| Per-k integrated simulation grids | `outputs/threshold_search/paper_main/integrated/k{5,10,...,50}.csv` |
| Manuscript figures (PNG) | `outputs/item_count_paper/figures/` |
| Manuscript tables (CSV) | `outputs/item_count_paper/tables/` |

---

## Software requirements

| Software | Recommended version | Purpose |
|---|---|---|
| R | ≥ 4.4 (tested: 4.5.2) | All scripts |
| lme4 | any recent | Mixed-effects modeling |
| ggplot2, dplyr, tidyr, scales | any recent | Figure and table generation |
| gt | any recent | Table image rendering |
| webshot2 | any recent | Required by `gt` for PDF/PNG export |
| grid, gridExtra | base / any | Composite figure layout |

Install all required packages from CRAN:

```r
install.packages(c("lme4", "ggplot2", "dplyr", "tidyr", "scales",
                   "gt", "webshot2", "grid", "gridExtra", "yaml"))
```

> **Note on `yaml`:** Required by `src/utils/load_config.R` to read the YAML
> pipeline configuration files.

> **Note on `webshot2`:** This package requires a Chromium-based browser
> accessible to R. If rendering table images fails with a Chrome-related error,
> run `webshot2::install_chromote()` once to install a local browser.

---

## Fast path: regenerate all figures and tables (< 1 minute)

This is the recommended starting point. It reads the committed authoritative
CSV and writes all manuscript-facing outputs.

```r
# Set working directory to the repository root, then:
Rscript src/pipeline/make_item_count_outputs.R
```

What this script does:

- Reads `outputs/threshold_search/paper_main/final_thresholds_authoritative.csv`
- Writes all manuscript figures (PNG) to `outputs/item_count_paper/figures/`
- Writes all manuscript tables (CSV) to `outputs/item_count_paper/tables/`
- Calls `src/reporting/make_item_count_table_images.R` internally; table images are
  written to `outputs/item_count_paper/table_images/` locally but are not
  committed to the repository
- Logs progress to `outputs/item_count_paper/logs/`

---

## Full path: re-run the simulation from scratch

> ⚠ **Time warning.** The full pipeline takes approximately 20–40 hours with
> 10 parallel k-workers, or several days run sequentially. This step is only
> necessary for independent verification of the Monte Carlo results.

### Step 1 — Run the threshold search

```bash
# Linux / macOS:
THRESHOLD_RUN_MODE=paper_main Rscript src/pipeline/run_threshold_search.R
```

```r
# Windows:
Sys.setenv(THRESHOLD_RUN_MODE = "paper_main")
source("src/pipeline/run_threshold_search.R")
```

This runs the adaptive Monte Carlo threshold search for all 10 k-values and
20 planning criteria. Output is written to
`outputs/threshold_search/paper_main/integrated/k{k}.csv` (one file per k).

### Step 2 — Build the authoritative threshold table

```r
Rscript src/pipeline/build_authoritative_thresholds.R
```

This assembles the 10 per-k integrated CSVs into the single 200-row canonical
result file:
`outputs/threshold_search/paper_main/final_thresholds_authoritative.csv`

### Step 3 — Regenerate figures and tables

```r
Rscript src/pipeline/make_item_count_outputs.R
```

---

## Pipeline overview

```
src/pipeline/run_threshold_search.R   →   integrated/k{5..50}.csv (one per k-value)
                                                    ↓
src/pipeline/build_authoritative_thresholds.R   →   final_thresholds_authoritative.csv
                                                    ↓
src/pipeline/make_item_count_outputs.R   →   outputs/item_count_paper/ (all figures + tables)
```

---

## Scope note

This release covers the **item-count paper only**. A planned follow-up —
which examines how violations of clean-condition assumptions affect the
thresholds derived here — is maintained separately and is not included in
this repository.
