# Output Map

**Study:** Item-count simulation for within-subject crossover educational designs  
**Scope:** Item-count paper only (k = 5–50, τ = 0.30, 20 planning criteria)

All committed outputs in this repository are derived from a single canonical
file. This document maps every output file to its location and description.

---

## Primary result file

| File | Description | Rows |
|---|---|---|
| `outputs/threshold_search/paper_main/final_thresholds_authoritative.csv` | **Canonical threshold table.** One row per (k, criterion). Columns: `k`, `criterion`, `first_n`, `stab_n`, `stability_label`, `stage`, `iter`, `log_file`. | 200 |

All figures and tables are derived from this file. **Start here.**

---

## Per-k integrated simulation grids

These files contain the full simulation data used by the threshold search
pipeline. They are committed for pipeline provenance and for independent
inspection of the Monte Carlo grid. They are not read directly by the
figure/table scripts.

| File | k |
|---|---|
| `outputs/threshold_search/paper_main/integrated/k5.csv` | 5 |
| `outputs/threshold_search/paper_main/integrated/k10.csv` | 10 |
| `outputs/threshold_search/paper_main/integrated/k15.csv` | 15 |
| `outputs/threshold_search/paper_main/integrated/k20.csv` | 20 |
| `outputs/threshold_search/paper_main/integrated/k25.csv` | 25 |
| `outputs/threshold_search/paper_main/integrated/k30.csv` | 30 |
| `outputs/threshold_search/paper_main/integrated/k35.csv` | 35 |
| `outputs/threshold_search/paper_main/integrated/k40.csv` | 40 |
| `outputs/threshold_search/paper_main/integrated/k45.csv` | 45 |
| `outputs/threshold_search/paper_main/integrated/k50.csv` | 50 |

Each file contains all simulation-grid rows for that k-value, with all
pipeline stages merged and priority-resolved.

---

## Manuscript figures

All figures are in `outputs/item_count_paper/figures/`. Committed as **PNG**
for GitHub rendering. PDF copies can be regenerated locally by running
`scripts/pipeline/make_item_count_outputs.R`.

> **Custom output folder:** By default, outputs go under `outputs/item_count_paper/`.
> Set the `OUTPUT_PARENT` environment variable to write to a different parent folder:
> `SET OUTPUT_PARENT=my_custom_run && run_paper_outputs.bat`
> This uses `outputs/my_custom_run/` instead. The internal subfolder structure is unchanged.

### Main figures

| File | Description |
|---|---|
| `figures/main/Fig1_threshold_ladder.png` | Full 20-criterion threshold ladder: minimum *n* by criterion and k |
| `figures/main/Fig2_practical_planning.png` | Eight-criterion practical planning subset across all k values |
| `figures/main/Fig3_diminishing_returns.png` | Four-panel bar chart: sample-size savings per 5-item increase in k |

### Supplement figure

| File | Description |
|---|---|
| `figures/supplement/FigS1_full_audit.png` | All 200 thresholds: `first_n` (filled) vs. `stab_n` (hollow), grouped by k |

---

## Manuscript tables

All tables are CSV files in `outputs/item_count_paper/tables/`.

### Main tables

| File | Description |
|---|---|
| `tables/main/T1_core_planning.csv` | Ten-row practical planning table: 8 selected criteria × 10 k-values |
| `tables/main/T2_transitions.csv` | Nine-pair adjacent-k transition table: Δn and per-item sample-size savings |

### Supplement tables

| File | Description |
|---|---|
| `tables/supplement/TS1_authoritative_full.csv` | All 200 rows of the authoritative threshold table with readable column headers |
| `tables/supplement/TS2_full_criterion_matrix.csv` | Full 10 × 20 pivot: all 20 criteria as columns, all 10 k-values as rows |
| `tables/supplement/TS3_burden_time.csv` | Assessment-time burden table (see `TS3_burden_time_note.txt` for assumptions) |
| `tables/supplement/TS3_burden_time_note.txt` | Documents the time-per-item assumption used to construct TS3 |

---

## Table images

Rendered PDF + PNG table images suitable for direct insertion into Word or
LaTeX manuscripts are **not committed** to this repository. They are generated
automatically as part of the reporting pipeline and can be recreated at any
time:

```r
Rscript src/pipeline/make_item_count_outputs.R   # regenerates figures, tables, AND table images
# or, for table images alone:
Rscript src/reporting/make_item_count_table_images.R
```

Generated images are written to `outputs/item_count_paper/table_images/`.
That directory is in `.gitignore`.

---

## Script-to-output map

| Script | Primary inputs | Primary outputs |
|---|---|---|
| `src/pipeline/run_threshold_search.R` | `src/core/` modules, `config/*.yml` | `outputs/threshold_search/paper_main/integrated/k{k}.csv` (one per k) |
| `src/pipeline/build_authoritative_thresholds.R` | `integrated/k{k}.csv` (all 10) | `outputs/threshold_search/paper_main/final_thresholds_authoritative.csv` |
| `src/pipeline/make_item_count_outputs.R` | `final_thresholds_authoritative.csv` | All files under `outputs/item_count_paper/figures/` and `tables/` |
| `src/reporting/make_item_count_table_images.R` | CSVs in `outputs/item_count_paper/tables/` | Table images in `outputs/item_count_paper/table_images/` (not committed; regenerated on demand) |
