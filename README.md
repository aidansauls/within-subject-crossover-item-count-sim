# Item-count and two-occasion sample-size simulation

Research software by Aidan Sauls for studying the trade-off between assessment item count and participant sample size in paired two-occasion research.

**Current numerical backend: C++17 with an R/Rcpp interface (crossoverAccel 0.3.2).**

The compiled backend generates clean binary 2PL scores and computes specialized complete-pair regression/REML estimates. The R layer handles public inputs, rank-dependent Student-t inference and result formatting. The historical R adaptive sample-size workflow is preserved separately in Git history and remains available at its original paths.

## Choose one implementation

| Implementation | Use it for |
| --- | --- |
| [Current C++17/R backend (0.3.2)](accelerated_backend/) | New complete-pair score simulations and estimation under the four supported designs. Recommended for new estimator use. |
| [Historical R-only workflow (April 2026)](docs/LEGACY_R_RELEASE.md) | Exact reproduction of the original crossover study and its released figures and thresholds. |

Download or clone this repository once. For only the modern estimator, install the package from `accelerated_backend/`; the historical pipeline is not a dependency. For only the original workflow, use the [frozen legacy source archive](https://github.com/aidansauls/within-subject-crossover-item-count-sim/archive/f705f0d494f261273a8267b7a76cbdc0d59083ae.zip).

## Supported designs

| Profile | Occasion design | Item forms | Model | Estimand |
| --- | --- | --- | --- | --- |
| A | Counterbalanced treatment order | Counterbalanced alternate forms | `score ~ treatment + period + form + (1 \| id)` | treatment |
| B | Counterbalanced treatment order | Same form | `score ~ treatment + period + (1 \| id)` | treatment |
| C | Fixed pre/post | Counterbalanced alternate forms | `score ~ post + form + (1 \| id)` | post |
| D | Fixed pre/post | Same form | `score ~ post + (1 \| id)` | post |

The backend requires complete participant pairs, identifiable designs and appropriate numeric coding. Its clean simulation assumes unidimensional 2PL binary responses with no nuisance loadings. C/D estimate change, not a separately identified causal treatment effect. Missing data, additional occasions, arbitrary random effects, carryover, and general mixed-model specifications are outside this implementation.

## Install the C++ backend

Requirements: R, Rcpp, and a working C++17 R package compiler (Rtools on Windows). The reported validation used Windows R 4.5.2 and GCC 14.3.0. Other platforms have not been independently checked for this release.

From an R session with the repository root as its working directory:

```r
# Use an isolated library so historical 0.3.1 installations are not replaced.
lib <- file.path(path.expand("~"), "R", "crossoverAccel-0.3.2")
dir.create(lib, recursive = TRUE, showWarnings = FALSE)
install.packages("Rcpp", repos = "https://cloud.r-project.org", lib = lib)
.libPaths(c(lib, .libPaths()))
install.packages("accelerated_backend", repos = NULL, type = "source", lib = lib)
library(crossoverAccel, lib.loc = lib)
stopifnot(as.character(packageVersion("crossoverAccel", lib.loc = lib)) == "0.3.2")
cpp_backend_capabilities()
```

Example: simulate one clean Profile A dataset and return an estimator result. This is an illustrative API call, not an adaptive sample-size search.

```r
RNGkind("L'Ecuyer-CMRG", "Inversion", "Rejection")
set.seed(15122026)
bank_a <- data.frame(discrimination = rlnorm(10, .25, .30),
                     difficulty = rnorm(10))
bank_b <- data.frame(discrimination = rlnorm(10, .25, .30),
                     difficulty = rnorm(10))
# 40 participants, ten in each of four treatment/form sequences
fit <- simulate_clean_two_period_cpp(
    allocation = rep(1:4, each = 10),
    items_form_a = bank_a, items_form_b = bank_b,
    treatment_effect = .20
)
fit[c("estimate", "se", "inference_df", "ci_lower", "ci_upper",
      "point_usable", "inference_usable")]
```

Use `estimate_two_period_cpp()` and `simulate_clean_two_period_cpp()` for A; use `estimate_two_occasion_profile_cpp()` and `simulate_clean_two_occasion_profile_cpp()` for B–D. See `help("crossoverAccel", package = "crossoverAccel")` or the [package documentation](accelerated_backend/man/crossoverAccel.Rd).

## Validation and interpretation

Version 0.3.2 retains the stable 0.3.1 C++ numerical kernels and corrects the public inferential layer: Student-t intervals and tests with within-person residual degrees of freedom, rather than normal critical values. Point estimation and valid inference are distinct. Invalid inferential decisions are NA; all-generated decision indicators count them as nonsuccess.

The compiled backend passed a separate Windows build and 144 paired fused/direct fixture comparisons (288 estimator calls). See [validation evidence and limits](docs/CPP_BACKEND_VALIDATION.md).

The rank-specific t reference is an empirically calibrated approximation for the supported clean data-generating process, not an exact universal test. Sample-size planning results are conditional on design, banks, effect sizes and Monte Carlo uncertainty; they are not guarantees of an exact minimum participant count.

**Compatibility:** the standalone package is not a drop-in replacement for the historical checkpointed adaptive runner. Do not resume a historical 0.3.1 SEARCH or FINAL run with 0.3.2. The full corrected adaptive launcher and expanded paper's reproducibility deposit are not included in this estimator release. Existing committed threshold data are historical R-study outputs, not corrected four-profile results.

## Repository paths

- [`accelerated_backend/src/`](accelerated_backend/src/) — C++17 numerical code and R native registration.
- [`accelerated_backend/R/`](accelerated_backend/R/) — R interface and corrected inference.
- [`validation/crossoverAccel-0.3.2/`](validation/crossoverAccel-0.3.2/) — synthetic fixture tests and results.
- [Legacy R release](docs/LEGACY_R_RELEASE.md) — preserved adaptive workflow, configurations, outputs and historical reproduction instructions.


## Four-profile research reproducibility

The [four-profile study reproduction workflow](research/four-profile-study/) contains the count-to-table analysis, scientific figure generation, run logs, SHA-256 verification and compact-evidence retention documentation. The standalone C++ estimator release remains separate. The revised research-results deposit will be linked when publicly released.

## Citation and license

If using the software, cite the applicable accompanying research manuscript when available and identify the software revision and version. The original study and newer four-profile research are distinct.

[MIT License](LICENSE).
