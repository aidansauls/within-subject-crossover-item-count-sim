#!/usr/bin/env Rscript
# =============================================================================
# run_threshold_search.R
#   Adaptive Monte Carlo threshold-search pipeline for the balanced 2x2
#   crossover design (tau = 0.30, 2PL IRT scoring, clean condition).
#
# Usage (from within-subject-crossover-item-count-sim/):
#   Rscript scripts/run_threshold_search.R
#
# Pipeline stages performed per k:
#   1. coarse_scan   — ITER_COARSE MC iterations at each BASE_COARSE_GRID n value
#   2. serial_solve  — for each criterion (easier->harder order within each column):
#                        a. look up bracket from coarse scan (or expansion coarse)
#                        b. binary bisect to width <= STEP1_MAX_BRACKET_WIDTH
#                        c. step-1 confirm every remaining integer at ITER_FINAL
#                      criteria above BASE_COARSE_GRID fire one expansion tier
#                        at a time (coarse_exp) then immediately bisect+confirm
#   3. high_iter     — ITER_FINAL re-simulation at each resolved first-crossing n
#                      (seed_offset=100000L; seed-independent from Stage 2)
#      stability_window — ITER_FINAL at threshold_n+1 and +2 for stable_confirmed
#
# Serial solve rationale:
#   Each simulate_n_list call returns all 4 metric columns simultaneously.
#   new_only() ensures an n already in the cache is never re-simulated, so
#   cache sharing is automatic across criteria.  Harder criteria in the same
#   column inherit their lo bracket floor from the earlier resolved threshold.
#
# Expansion logic (Stage 2, per-criterion):
#   EXPANSION_MODE = "auto"  — when a criterion has no bracket after Stage 1,
#     tiers from EXPANSION_TIERS are scanned in order; expansion stops for that
#     criterion as soon as a bracket appears.  Tier coarse points are shared
#     across all criteria that need them via the common cache.
#
# Outputs written to outputs/threshold_search/:
#   coarse/k{k}_coarse.csv         Stage-1 coarse-scan rows
#   refined/k{k}_refined.csv       All post-coarse stage rows (2-3)
#   integrated/k{k}.csv            Priority-merged source of truth (all stages)
#   provenance.csv                 One row per (k x criterion)
#
# Column set in integrated CSVs:
#   k, n, sig_rate, es_within_30pct, es_within_20pct, es_within_10pct,
#   n_iter, stage, data_source
#   where data_source in {"coarse_grid", "dense_refinement"} for provenance
#   labelling.
# =============================================================================

suppressPackageStartupMessages({
  library(lme4)
  library(dplyr)
})

# Load config from YAML (src/utils/load_config.R -> config/{mode}.yml).
# To override mode: SET THRESHOLD_RUN_MODE=smoke_test (or any config basename).
local({
  args     <- commandArgs(trailingOnly = FALSE)
  file_arg <- grep("^--file=", args, value = TRUE)
  # When run directly: --file= points to this script (src/pipeline/run_threshold_search.R)
  #   -> repo_root = dirname(self)/../../  (2 levels up from src/pipeline/)
  # When source()d (e.g. from examples/):
  #   --file= points to the caller, NOT this file.
  #   The calling script (examples/run_smoke_test.R) calls setwd(repo_dir) before
  #   sourcing this file, so getwd() is the repo root.  Use that directly.
  directly_invoked <- (length(file_arg) == 1L && file_arg != "--file=-" &&
    grepl("src[/\\\\]pipeline", file_arg, ignore.case = TRUE))
  repo_root <- if (directly_invoked) {
    self <- tryCatch(normalizePath(sub("^--file=", "", file_arg[1L])), error = function(e) NULL)
    if (!is.null(self))
      normalizePath(file.path(dirname(self), "..", ".."), mustWork = FALSE)
    else
      normalizePath(getwd(), mustWork = FALSE)
  } else {
    # Sourced or interactive: trust getwd() (caller must set it to repo root)
    normalizePath(getwd(), mustWork = FALSE)
  }
  source(file.path(repo_root, "src", "utils", "load_config.R"), local = FALSE)
  mode_name <- Sys.getenv("THRESHOLD_RUN_MODE", unset = "paper_main")
  cfg_path  <- file.path(repo_root, "config", paste0(mode_name, ".yml"))
  if (!file.exists(cfg_path)) {
    stop(sprintf(
      "[config] Config not found: %s\nSet THRESHOLD_RUN_MODE to a valid mode name or provide a YAML config.\nSee config/README.md.",
      cfg_path
    ))
  }
  load_pipeline_config(cfg_path)
})

# =============================================================================
# CONFIGURATION
# =============================================================================

# K_LEVELS: use YAML value or override via env var THRESHOLD_K_LEVELS
K_LEVELS <- local({
  env_k <- Sys.getenv("THRESHOLD_K_LEVELS", unset = "")
  if (nchar(env_k) > 0L) {
    as.integer(strsplit(env_k, ",")[[1L]])
  } else {
    K_LEVELS_PAPER1   # set by load_pipeline_config() from YAML k_levels
  }
})
# TAU is set by load_pipeline_config() from YAML tau field

# ---------------------------------------------------------------------------
# BASE coarse grid: sub-20 + primary planning range up to n=160.
#   These are always simulated on every run.  No hard ceiling here.
#   Sub-20 (step 4):   covers pow_50/p30_50 for small/large k
#   20-160 (step 4-16): primary planning range
# ---------------------------------------------------------------------------
BASE_COARSE_GRID <- c(
  4L,  8L,  12L,  16L,
  20L, 28L,  36L,  44L,  52L,  60L,  68L,  76L,  84L, 100L, 116L, 132L, 160L
)

# ---------------------------------------------------------------------------
# EXPANSION TIERS — appended adaptively when criteria are still unresolved
#   after BASE_COARSE_GRID + bracket refinement.
#
# Each tier is a list with:
#   from  — first n value in this tier (must be > last tier's last point)
#   to    — last n value in this tier
#   step  — spacing between tier points
#
# Rationale for spacing schedule:
#   Tier 1  (160-500,   step 40):  moderate spacing; brackets pow_99 / p30_80
#                                   for k=15 and p20_50 for k=10
#   Tier 2  (500-1200,  step 100): coarser scan for the first p10_50 crossing
#                                   and p20_80 for k=10/k=15
#   Tier 3  (1200-3000, step 200): p20_95 / p10_80 territory for k=10
#   Tier 4  (3000-8000, step 500): p10_95 worst case for k=10
#   Tier 5  (8000-20000,  step 2000): extreme fringe for k=10/k=15
#   Tier 6  (20000-35000, step 5000): strict low-k tails (p10_99/100 for k<=10)
#   Tier 7  (35000-50000, step 5000): deep fringe; last resort before ceiling
#
# Tiers fire sequentially.  After each tier scan the pipeline runs
# midpoint-bisection + step-1 integer confirmation on all fresh brackets
# before moving to the next tier.  A tier that resolves all remaining
# criteria terminates expansion early.
# ---------------------------------------------------------------------------
EXPANSION_TIERS <- list(
  list(from =   160L, to =   500L, step =    40L),
  list(from =   500L, to =  1200L, step =   100L),
  list(from =  1200L, to =  3000L, step =   200L),
  list(from =  3000L, to =  8000L, step =   500L),
  list(from =  8000L, to = 20000L, step =  2000L),
  list(from = 20000L, to = 35000L, step =  5000L),
  list(from = 35000L, to = 50000L, step =  5000L)
)

# EXPANSION_MODE:
#   "auto"   — tiers fire automatically when criteria remain unresolved
#   "manual" — only BASE_COARSE_GRID is scanned; no tier expansion
EXPANSION_MODE <- "auto"

# EMERGENCY_MAX_N: absolute safety stop.  Treated as a compute safeguard
# only — not as an analytic ceiling.  Unresolved criteria at this point are
# labelled "unreached within current search range" in all outputs.
# Set above the last expansion tier (50,000) to allow all tiers to complete.
EMERGENCY_MAX_N <- 52000L

# For backward compatibility, COARSE_GRID is set to BASE_COARSE_GRID.
# Stage 4 adaptive expansion appends EXPANSION_TIERS points dynamically.
COARSE_GRID   <- BASE_COARSE_GRID
INITIAL_MAX_N <- max(BASE_COARSE_GRID)  # last point of base grid

# MIN_VALID_N, ITER_*, and STAGE_PRIORITY are set by load_pipeline_config().
# Values come from the YAML config file (see config/README.md).
EXTEND_STEP   <- 4L    # step size for integer bracket confirmation
EXTEND_BATCH  <- 8L    # unused by expansion loop (kept for compatibility)

# Near-threshold window: points with |rate - threshold| <= this value are
# included in the high-iteration rerun (stage 5).
NEAR_THRESHOLD_MARGIN <- 0.05

# Maximum bracket width (in n units) that triggers step-1 integer confirmation.
# Brackets wider than this are narrowed by iterative midpoint bisection first
# (budget: ITER_REFINE if width > 20; ITER_CONFIRM if width 6-20).
# At width <= 5 the loop exits and step-1 covers at most 6 integers at ITER_FINAL.
# Set to 5 (reduced from 10) so step-1 never wastes 5000-iter budget on wide
# brackets that bisection can cheaply narrow further.
STEP1_MAX_BRACKET_WIDTH <- 5L

# Feature flags
ADAPTIVE_SEARCH_ENABLED   <- TRUE   # stages 2-5 (bracket-and-refine). FALSE = coarse only.
MIDPOINT_REFINE_ENABLED   <- TRUE   # stage 2 bisection pass within each bracket
DYNAMIC_EXTENSION_ENABLED <- TRUE   # stage 4 expansion (uses EXPANSION_TIERS when EXPANSION_MODE="auto")

# Seeds (fully deterministic; change only to start a fresh independent run)
#   Items:  set.seed(ITEM_SEED + k)         for items_a;
#           set.seed(ITEM_SEED + k + 100L)  for items_b
#   Truth:  set.seed(TRUTH_SEED + k)
#   Sims:   set.seed(SIM_SEED + k*1000L + n)             (stages 1-4)
#           set.seed(SIM_SEED + k*1000L + n + 100000L)   (stage 5 high-iter)
ITEM_SEED  <- 42L
TRUTH_SEED <- 1001L
SIM_SEED   <- 2001L

# Smoke-test mode is now controlled entirely by config/smoke_test.yml.
# Set THRESHOLD_RUN_MODE=smoke_test and run smoke_test.bat.
# SMOKE_TEST_MODE is set by load_pipeline_config() from the YAML smoke_test field.
if (isTRUE(SMOKE_TEST_MODE)) {
  cat("[config] smoke_test=true — outputs are for validation only; NOT for analysis.\n")
}

# =============================================================================
# CRITERIA
# =============================================================================
# All (metric, threshold) combinations searched simultaneously per k.
# "col" must match column names produced by simulate_n_list().
# Active set is selected by RUN_MODE above.

# =============================================================================
# CRITERION UNIVERSE — full 5-threshold ladder (50 / 80 / 95 / 99 / 100)
# applied to all four metric families.
#
# Threshold semantics (uniform across all families):
#   50%  — lower feasibility floor
#   80%  — conventional practical target
#   95%  — strong practical target
#   99%  — near-guarantee benchmark
#   100% — deterministic upper bound under simulation assumptions
#
# Family codes:
#   pow   sig_rate              — statistical power (detection rate)
#   p30   es_within_30pct       — ±30% precision hit rate  (permissive)
#   p20   es_within_20pct       — ±20% precision hit rate  (practical)
#   p10   es_within_10pct       — ±10% precision hit rate  (stringent)
#
# Expansion-tier context (k=10, τ=0.30):
#   Tier 0  (n ≤ 160):   pow_50/80/95, p30_50/80, p20_50        all resolve
#   Tier 1  (160–500):   pow_99, p30_95, p20_80                  resolve
#   Tier 2  (500–1200):  pow_100, p30_99, p20_95, p10_50/80      resolve
#   Tier 3  (1200–3000): p30_100, p20_99, p10_95                 resolve
#   Tier 4  (3000–8000): p20_100, p10_99                         resolve (large k only)
#   Tier 5+ (>8000):     p10_99/100 for small k  (archival only)
# =============================================================================

# ── Power family ---------------------------------------------------------
POW_50  <- list(col = "sig_rate", threshold = 0.50, name = "pow_50")
POW_80  <- list(col = "sig_rate", threshold = 0.80, name = "pow_80")
POW_95  <- list(col = "sig_rate", threshold = 0.95, name = "pow_95")
POW_99  <- list(col = "sig_rate", threshold = 0.99, name = "pow_99")
POW_100 <- list(col = "sig_rate", threshold = 1.00, name = "pow_100")  # all MC reps

# ── ±30% precision family ------------------------------------------------
P30_50  <- list(col = "es_within_30pct", threshold = 0.50, name = "p30_50")
P30_80  <- list(col = "es_within_30pct", threshold = 0.80, name = "p30_80")
P30_95  <- list(col = "es_within_30pct", threshold = 0.95, name = "p30_95")
P30_99  <- list(col = "es_within_30pct", threshold = 0.99, name = "p30_99")   # NEW
P30_100 <- list(col = "es_within_30pct", threshold = 1.00, name = "p30_100")  # NEW

# ── ±20% precision family ------------------------------------------------
P20_50  <- list(col = "es_within_20pct", threshold = 0.50, name = "p20_50")
P20_80  <- list(col = "es_within_20pct", threshold = 0.80, name = "p20_80")
P20_95  <- list(col = "es_within_20pct", threshold = 0.95, name = "p20_95")
P20_99  <- list(col = "es_within_20pct", threshold = 0.99, name = "p20_99")   # NEW
P20_100 <- list(col = "es_within_20pct", threshold = 1.00, name = "p20_100")  # NEW

# ── ±10% precision family ------------------------------------------------
P10_50  <- list(col = "es_within_10pct", threshold = 0.50, name = "p10_50")
P10_80  <- list(col = "es_within_10pct", threshold = 0.80, name = "p10_80")
P10_95  <- list(col = "es_within_10pct", threshold = 0.95, name = "p10_95")
P10_99  <- list(col = "es_within_10pct", threshold = 0.99, name = "p10_99")   # NEW
P10_100 <- list(col = "es_within_10pct", threshold = 1.00, name = "p10_100")  # NEW

# =============================================================================
# MODE CRITERION SETS — canonical item-count paper modes
# =============================================================================
#
# All three canonical run modes (paper_main / baseline / archival) use the
# same complete 20-criterion grid.  The item-count paper requires the full
# 5-threshold ladder across all four metric families to fully characterise
# how k affects power and precision.  Do NOT reduce this set for runtime
# reasons — instead, parallelise across k-levels (each k is independent).
#
# Runtime note (τ=0.30, paper_main full iter budgets, k=5–50 step-5):
#   k=50–20  ~0.5–3 h each    (all thresholds resolve in Tier 0–2)
#   k=15     ~4–6 h           (p10_95/99/100 enter Tier 3–4)
#   k=10     ~8–14 h          (p10_95 in Tier 4; p10_99/100 may use Tier 5)
#   k=5      ~20–40 h         (p20_99/100, p10_xx all in Tier 3–5)
#   Sequential total: ~60–100 h over all 10 k-levels
#   Parallel (10 workers): ~20–40 h wall time
#
# Execution strategy:
#   1. Run k=50,45,…,20 in parallel first (fast; validate search works).
#   2. Run k=15 and k=10 as separate long jobs.
#   3. Run k=5 last alone — it is the slowest by ~5x.
#   4. Outputs accumulate in outputs/threshold_search/{mode}/; each k writes
#      independently so any single-k failure does not affect others.
#
# Legacy mode sets (default / extended / extreme) are preserved below for
# backward compatibility.  New code should use the canonical names above.
# =============================================================================

# Canonical 20-criterion grid — the single source of truth for the item-count paper.
CRITERIA_FULL_20 <- list(
  # Power: 50% / 80% / 95% / 99% / 100%
  POW_50, POW_80, POW_95, POW_99, POW_100,
  # ±30% precision: 50% / 80% / 95% / 99% / 100%
  P30_50, P30_80, P30_95, P30_99, P30_100,
  # ±20% precision: 50% / 80% / 95% / 99% / 100%
  P20_50, P20_80, P20_95, P20_99, P20_100,
  # ±10% precision: 50% / 80% / 95% / 99% / 100%
  P10_50, P10_80, P10_95, P10_99, P10_100
)

CRITERIA_PAPER_MAIN <- CRITERIA_FULL_20   # canonical item-count paper run
CRITERIA_BASELINE   <- CRITERIA_FULL_20   # authoritative record run (same criterion set)
CRITERIA_ARCHIVAL   <- CRITERIA_FULL_20   # final long run (same criterion set)

# =============================================================================
# LEGACY CRITERION SETS — kept for backward compatibility
# =============================================================================
# These three sets predate the 5-threshold ladder redesign.
# Prefer the canonical sets above for all new runs.
# "default" (5):  original sparse manuscript set
# "extended" (11): original supplement set
# "extreme" (13): original archival set (now superseded by CRITERIA_ARCHIVAL)
# =============================================================================

CRITERIA_DEFAULT <- list(
  POW_50, POW_95, P20_50, P20_95, P10_50
)

CRITERIA_EXTENDED <- c(CRITERIA_DEFAULT, list(
  POW_80, POW_99, P30_50, P30_80, P30_95, P20_80
))

CRITERIA_EXTREME <- c(CRITERIA_EXTENDED, list(
  P10_80, P10_95
))

CRITERIA <- switch(
  # Prefer new PIPELINE_MODE (set by baseline_config.R); fall back to legacy
  # RUN_MODE for backward compatibility with the old threshold_search_config.R.
  if (exists("PIPELINE_MODE")) PIPELINE_MODE else RUN_MODE,

  # ── Canonical mode names (set by config/baseline_config.R) ─────────────
  # paper_main = canonical item-count paper run; 20 criteria (CRITERIA_FULL_20)
  # baseline   = authoritative record run; 20 criteria (same as paper_main)
  # archival   = final long run; 20 criteria (same as paper_main)
  # dev_fast   = CI/integration testing only; 5 legacy criteria (fast only)
  paper_main = CRITERIA_PAPER_MAIN,
  baseline   = CRITERIA_BASELINE,
  archival   = CRITERIA_ARCHIVAL,
  dev_fast   = CRITERIA_DEFAULT,
  smoke_test = CRITERIA_DEFAULT,   # fast validation: 5 criteria

  # ── Legacy mode names — kept for backward compatibility ──────────────────
  default  = CRITERIA_DEFAULT,
  extended = CRITERIA_EXTENDED,
  extreme  = CRITERIA_EXTREME,

  stop(sprintf(
    "Unknown mode '%s'.  Valid configs: paper_main.yml, smoke_test.yml (see config/).",
    if (exists("PIPELINE_MODE")) PIPELINE_MODE else RUN_MODE
  ))
)

# SKIP_CRITERIA — optional comma-separated list of criterion names to exclude.
# Set via environment variable, e.g.:
#   $env:SKIP_CRITERIA = "p10_100"
# Useful when a criterion has already been confirmed by a targeted run and you
# want to compute the remaining criteria without re-running the long search.
# Has no effect when the env var is unset or empty.
{
  skip_env <- Sys.getenv("SKIP_CRITERIA", unset = "")
  skip_names <- trimws(strsplit(skip_env, ",", fixed = TRUE)[[1L]])
  skip_names <- skip_names[nchar(skip_names) > 0L]
  if (length(skip_names) > 0L) {
    before_n <- length(CRITERIA)
    CRITERIA <- CRITERIA[!vapply(CRITERIA, function(cr) cr$name %in% skip_names, logical(1L))]
    message(sprintf(
      "[SKIP_CRITERIA] Excluded %d criterion/criteria: %s  (%d remaining)",
      before_n - length(CRITERIA), paste(skip_names, collapse = ", "), length(CRITERIA)
    ))
  }
}

# STAGE_PRIORITY is set by load_pipeline_config() — see src/utils/load_config.R.

# =============================================================================
# PATH RESOLUTION
# =============================================================================

script_path <- tryCatch({
  args     <- commandArgs(trailingOnly = FALSE)
  file_arg <- grep("^--file=", args, value = TRUE)
  if (length(file_arg) == 1L && file_arg != "--file=-")
    normalizePath(sub("^--file=", "", file_arg))
  else
    normalizePath(sys.frame(1)$ofile)
}, error = function(e) NULL)

# When sourced (e.g. from examples/run_smoke_test.R), script_path points to the
# calling script, NOT this file.  The caller sets setwd(repo_dir) before sourcing,
# so getwd() is already the repo root.  Only use script_path-based resolution
# when this script was invoked directly (path contains src/pipeline).
directly_invoked <- !is.null(script_path) &&
  grepl("src[/\\\\]pipeline", script_path, ignore.case = TRUE)
if (directly_invoked) {
  repo_dir <- normalizePath(file.path(dirname(script_path), "..", ".."), mustWork = FALSE)
} else {
  repo_dir <- normalizePath(getwd(), mustWork = FALSE)
}

r_dir    <- file.path(repo_dir, "src", "core")
out_base <- file.path(repo_dir, SEARCH_OUT_DIR, RUN_MODE)

for (sub in c("coarse", "refined", "integrated")) {
  dir.create(file.path(out_base, sub), recursive = TRUE, showWarnings = FALSE)
}

# =============================================================================
# SOURCE R INFRASTRUCTURE
# =============================================================================

source(file.path(r_dir, "pipeline_logger.R"))
source(file.path(r_dir, "threshold_search_engine.R"))
source(file.path(r_dir, "item_generation_2pl.R"))
source(file.path(r_dir, "paired_coupled_allocation.R"))
source(file.path(r_dir, "crossover_data_generation.R"))

# Initialise logger — full trace to disk, summaries only to console.
# LOG_DEBUG=1 (or -Verbose in run_pipeline.ps1) mirrors debug/trace to terminal.
log_path <- file.path(repo_dir, "outputs", "logs", RUN_MODE,
                      sprintf("search_%s.log", format(Sys.time(), "%Y%m%d-%H%M%S")))
init_log(log_path, verbose = (Sys.getenv("LOG_DEBUG", unset = "") != ""))

pipeline_mode_label <- if (exists("PIPELINE_MODE")) PIPELINE_MODE else RUN_MODE

# Resolve git commit hash for provenance (falls back to "unknown" safely).
git_commit <- tryCatch(
  system2("git", c("rev-parse", "--short", "HEAD"), stdout = TRUE, stderr = FALSE),
  error   = function(e) "unknown",
  warning = function(w) "unknown"
)
git_commit <- if (length(git_commit) == 1L && nchar(git_commit) > 0L) git_commit else "unknown"

# CONFIG_PATH is set by load_pipeline_config() — use it directly for logging.
config_path_label <- if (exists("CONFIG_PATH")) CONFIG_PATH else "<config path unavailable>"

# Resolve TAU preset label (matches TAU_PRESETS in shared_config.R if present).
tau_preset_label <- if (exists("TAU_PRESETS")) {
  nm <- names(TAU_PRESETS)[which(abs(TAU_PRESETS - TAU) < 1e-9)]
  if (length(nm) == 1L) nm else "custom"
} else "unknown"

log_info("========================================")
log_info("  run_threshold_search.R")
log_info("========================================")
log_info(sprintf("Git commit    : %s", git_commit))
log_info(sprintf("Config        : %s", config_path_label))
log_info(sprintf("PIPELINE_MODE : %-12s  (RUN_MODE: %s)", pipeline_mode_label, RUN_MODE))
log_info(sprintf("Criteria      : %d -- %s",
                 length(CRITERIA),
                 paste(vapply(CRITERIA, `[[`, "", "name"), collapse = ", ")))
log_info(sprintf("K_LEVELS      : %s",   paste(K_LEVELS, collapse = ", ")))
log_info(sprintf("TAU           : %.2f  (%s)", TAU, tau_preset_label))
log_info(sprintf("Criterion     : 95%% Wald CI lower bound > %.1f  (null threshold)",
                 if (exists("NULL_EFFECT_BOUNDARY")) NULL_EFFECT_BOUNDARY else 0))
log_debug(sprintf("ITER          : coarse=%d  refine=%d  confirm=%d  final=%d",
                  ITER_COARSE, ITER_REFINE, ITER_CONFIRM, ITER_FINAL))
log_debug(sprintf("BASE_COARSE_GRID (%d pts): [%d, %d]",
                  length(BASE_COARSE_GRID), BASE_COARSE_GRID[1L], rev(BASE_COARSE_GRID)[1L]))
log_debug(sprintf("EXPANSION_MODE : %s  (%d tiers, up to n=%d)",
                  EXPANSION_MODE, length(EXPANSION_TIERS),
                  EXPANSION_TIERS[[length(EXPANSION_TIERS)]]$to))
log_debug(sprintf("EMERGENCY_MAX_N: %d", EMERGENCY_MAX_N))
log_debug(sprintf("Flags          : adaptive=%-5s  midpoint=%-5s  extend=%s",
                  ADAPTIVE_SEARCH_ENABLED, MIDPOINT_REFINE_ENABLED, DYNAMIC_EXTENSION_ENABLED))
log_info(sprintf("Output        : %s", out_base))
log_info(sprintf("Log           : %s", log_path))
log_info("")

# =============================================================================
# PER-K SUMMARY (console-visible structured output — required deliverable)
# =============================================================================
# Engine helpers (new_only, build_integrated_k, find_brackets,
# bracket_midpoints, bracket_step1_n, near_threshold_n, build_provenance_k,
# simulate_n_list) are provided by R/threshold_search_engine.R sourced above.

print_k_summary <- function(k, prov_df, criteria, max_n_searched) {
  pow_crit   <- Filter(function(cr) cr$col == "sig_rate", criteria)
  pow_thresh <- unique(vapply(pow_crit, `[[`, numeric(1), "threshold"))

  sig_cutoff <- if (exists("NULL_EFFECT_BOUNDARY")) NULL_EFFECT_BOUNDARY else 0

  log_info("")
  log_info(sprintf("--- k=%d COMPLETE ---", k))
  crit_names <- vapply(criteria, `[[`, "", "name")
  crit_str   <- paste(crit_names, collapse = "  ")
  if (nchar(crit_str) > 60L) {
    log_info(sprintf("Criteria searched (%d): %s  +%d more",
                     length(criteria),
                     paste(head(crit_names, 5L), collapse = "  "),
                     length(criteria) - 5L))
  } else {
    log_info(sprintf("Criteria searched (%d): %s", length(criteria), crit_str))
  }
  log_info(sprintf("Power definition  : sig_rate >= threshold  |  thresholds: %s",
                   paste(sprintf("%.0f%%", pow_thresh * 100), collapse = "  ")))
  log_info(sprintf("Detection rule    : 95%% Wald CI lower bound > %.1f  (null threshold)",
                   sig_cutoff))
  log_info(sprintf("Max n searched    : %d", max_n_searched))
  log_info("")

  # Column widths for aligned output.
  log_info(sprintf("  %-10s  %-7s  %-7s  %-18s  %-11s  %s",
                   "criterion", "first_n", "stab_n", "stability_label", "stage", "iter"))
  log_info(sprintf("  %s", strrep("-", 80)))

  for (i in seq_len(nrow(prov_df))) {
    r <- prov_df[i, ]

    stab_n_str   <- if (!is.na(r$stability_n))    as.character(r$stability_n)    else "NA"
    first_n_str  <- if (r$resolved)               as.character(r$n_threshold)    else "UNRESOLVED"
    stab_lbl     <- if (!is.null(r$stability_label)) r$stability_label           else "NA"
    stage_str    <- if (!is.na(r$stage))           r$stage                       else "—"
    iter_str     <- if (!is.na(r$n_iter_at_threshold)) as.character(r$n_iter_at_threshold) else "—"

    if (r$resolved) {
      log_info(sprintf("  %-10s  %-7s  %-7s  %-18s  %-11s  %s",
                       r$criterion, first_n_str, stab_n_str, stab_lbl, stage_str, iter_str))
    } else {
      hit_ceiling  <- !is.na(r$max_n_searched) && r$max_n_searched >= EMERGENCY_MAX_N
      ceiling_note <- if (hit_ceiling) "EMERGENCY_MAX_N reached" else "LOCAL CAP — rerun needed"
      log_warn(sprintf("  %-10s  %-7s  %-7s  %-18s  (%s  max_n=%d)",
                       r$criterion, "UNRESOL.", "—", "indeterminate",
                       ceiling_note, r$max_n_searched))
    }
  }

  # Stability legend — printed once per k at DEBUG level to avoid cluttering
  # the console on every run while remaining visible in the log file.
  log_debug(paste0(
    "  Stability legend: ",
    "stable_confirmed = integer-dense coverage, all pass  |  ",
    "stable_provisional = all pass but gaps in search coverage  |  ",
    "indeterminate = too few points, last fails, or gap with dip"
  ))

  unresolved_names <- prov_df$criterion[!prov_df$resolved]
  if (length(unresolved_names) > 0L) {
    hit_ceiling <- !is.na(max_n_searched) && max_n_searched >= EMERGENCY_MAX_N
    log_warn(sprintf("Unresolved (%d): %s  — %s at max_n=%d",
                     length(unresolved_names),
                     paste(unresolved_names, collapse = ", "),
                     if (hit_ceiling) "EMERGENCY_MAX_N reached" else "PREMATURE STOP (bug — rerun with fixed engine)",
                     max_n_searched))
  } else {
    log_info("All criteria resolved.")
  }
}

# =============================================================================
# =============================================================================
# PER-K SEARCH PIPELINE
# =============================================================================

run_search_k <- function(k) {
  log_info(sprintf("\n========================================"))
  log_info(sprintf("  k = %d", k))
  log_info(sprintf("========================================"))

  # ---- Items and truth (fixed per k) ----------------------------------------
  set.seed(ITEM_SEED + k)
  items_a <- generate_2pl_items(k)
  set.seed(ITEM_SEED + k + 100L)
  items_b <- generate_2pl_items(k)

  set.seed(TRUTH_SEED + k)
  truth_res <- compute_mc_truth_clean(
    treatment_effect = TAU,
    items_form_a     = items_a,
    items_form_b     = items_b,
    n_sim            = 50000L
  )
  truth_val <- truth_res$truth_marginal
  log_debug(sprintf("  truth_marginal = %.6f", truth_val))

  base_seed <- SIM_SEED + k * 1000L

  # Shared accumulator — every simulate_n_list call appends here.
  # current_best is the priority-merged view; both are updated after each call.
  # new_only(proposed_n, current_best) ensures no n is ever simulated twice.
  acc <- list()

  # ---- Stage 1: Coarse scan --------------------------------------------------
  # Simulate all BASE_COARSE_GRID n-values in one pass.  All four metric columns
  # are produced simultaneously per n, so the coarse scan provides the starting
  # bracket information for all 20 criteria at zero extra cost.
  log_info(sprintf("  Stage 1: coarse scan (%d pts, %d iter each)",
                   length(COARSE_GRID), ITER_COARSE))
  coarse_df <- simulate_n_list(k, COARSE_GRID, items_a, items_b, TAU, truth_val,
                                ITER_COARSE, base_seed, 0L, "coarse")
  acc <- c(acc, list(coarse_df))

  # Save coarse CSV
  coarse_path <- file.path(out_base, "coarse", sprintf("k%d_coarse.csv", k))
  write.csv(coarse_df, coarse_path, row.names = FALSE)
  log_debug(sprintf("  Saved: %s", coarse_path))

  if (!ADAPTIVE_SEARCH_ENABLED) {
    log_info("  ADAPTIVE_SEARCH_ENABLED = FALSE. Stopping after coarse scan.")
    integrated_df <- build_integrated_k(acc)
    return(list(integrated = integrated_df, provenance = build_provenance_k(k, integrated_df, CRITERIA)))
  }

  current_best <- build_integrated_k(acc)

  # ---- Stage 2: Serial per-criterion refinement ------------------------------
  # For each criterion (easier-to-harder order within each metric column, then
  # columns in order sig_rate > es_within_30pct > es_within_20pct >
  # es_within_10pct), immediately solve the exact first-crossing integer the
  # moment its bracket is available.
  #
  # Execution per criterion:
  #   a. Look up the current bracket from current_best (inherited floor from
  #      previously resolved criteria in the same column, at zero extra code).
  #   b. bisect (ITER_REFINE if width > 20, ITER_CONFIRM if 6-20) until
  #      width <= STEP1_MAX_BRACKET_WIDTH, then step-1 at ITER_FINAL.
  #      Coarse-resolved brackets ARE included: their width is typically one
  #      full coarse step and must be narrowed before Stage 3 confirms the hi.
  #   c. If hi <= 20, step-1 at ITER_FINAL directly (low-n bypass).
  #   d. If no bracket exists after Stage 1 (criterion is above the base grid),
  #      fire expansion tiers until a first bracket appears, then apply (b/c).
  #
  # Cache reuse: solve_criterion_serial() always calls new_only() before any
  # simulate_n_list call.  An n already present in current_best is never
  # re-simulated — even if it was originally simulated for a different criterion.
  if (!ADAPTIVE_SEARCH_ENABLED) {
    log_info("  ADAPTIVE_SEARCH_ENABLED = FALSE. Skipping serial refinement.")
  } else {
    # Canonical solve order: within each col ascending by threshold; cols in
    # increasing family hardness.
    col_order  <- c("sig_rate", "es_within_30pct", "es_within_20pct", "es_within_10pct")
    solve_order <- CRITERIA[order(
      match(vapply(CRITERIA, `[[`, "", "col"), col_order),
      vapply(CRITERIA, `[[`, numeric(1L), "threshold")
    )]

    n_crit <- length(solve_order)
    log_info(sprintf("\n  Stage 2: serial exact-threshold solve (%d criteria)", n_crit))

    for (cr_i in seq_along(solve_order)) {
      cr  <- solve_order[[cr_i]]
      lbl <- sprintf("  [%d/%d %s]", cr_i, n_crit, cr$name)

      b <- find_bracket_one(current_best, cr)

      # Never skip coarse-resolved criteria: even if Stage 1 found a crossing at
      # a coarse gridpoint, the bracket width may be one full coarse step (e.g. 8
      # integers).  solve_criterion_serial() will bisect+step1 it down to integer
      # precision at ITER_FINAL, which is required before Stage 3 can issue a
      # meaningful mandatory confirmation.  When the bracket is already narrow
      # (width <= STEP1_MAX_BRACKET_WIDTH) and the step-1 integers are cached,
      # solve_criterion_serial() exits almost immediately at zero extra cost.
      needs_expansion <- is.na(b$hi)
      log_info(sprintf("%s bracket=[%s,%s]  width=%s  solving...",
                       lbl,
                       if (is.na(b$lo)) "?" else as.character(b$lo),
                       if (is.na(b$hi)) "?" else as.character(b$hi),
                       if (is.na(b$hi)) "unresolved"
                       else as.character(as.integer(b$hi) - as.integer(b$lo))))

      result <- solve_criterion_serial(
        criterion            = cr,
        acc                  = acc,
        current_best         = current_best,
        k                    = k,
        items_a              = items_a,
        items_b              = items_b,
        tau                  = TAU,
        truth_val            = truth_val,
        base_seed            = base_seed,
        label_prefix         = lbl,
        unresolved_after_base = needs_expansion
      )
      acc          <- result$acc
      current_best <- result$current_best

      b_after <- find_bracket_one(current_best, cr)
      if (!is.na(b_after$hi)) {
        log_info(sprintf("%s -> threshold n=%d", lbl, b_after$hi))
      } else {
        log_warn(sprintf("%s -> UNRESOLVED (max n searched=%d)", lbl, max(current_best$n)))
      }
    }
    log_info("\n  Stage 2: serial solve complete.")
  }

  # ---- Stage 3: Mandatory ITER_FINAL confirmation with upward march ---------
  # After Stage 2 every criterion's step-1 range is at ITER_FINAL, so the
  # bracket hi is already a precise first-hit integer.  Stage 3 runs an
  # independent ITER_FINAL rerun at each candidate as "high_iter" (seed_offset
  # 100000 * round ensures independent draws).  STAGE_PRIORITY["high_iter"] = 5
  # supersedes all earlier stages at that n.
  #
  # Upward march: if a candidate fails at ITER_FINAL (the earlier lower-iter
  # result was a statistical false positive), find_brackets will advance that
  # criterion's hi to the next passing row, which is still at a pre-confirmed
  # stage.  That row is added to the NEXT round.
  #
  # Extension: when the march exhausts all pre-existing passing rows and a
  # criterion's hi becomes NA (every coarse/step1 point in the search range
  # fails at ITER_FINAL), the loop extends the grid above max(current_best$n)
  # using EXPANSION_TIERS step widths, simulating at ITER_FINAL with stage
  # "high_iter_ext" (STAGE_PRIORITY = 4).  Any bracket found there is added to
  # next_cands; the following round overwrites it with a "high_iter" (priority 5)
  # simulation at a fresh seed_off, providing the required second independent
  # draw before the criterion is considered confirmed.  The extension continues
  # across rounds until the criterion resolves or EMERGENCY_MAX_N is reached.
  #
  # Termination: each round either confirms candidates, extends the ceiling, or
  # both.  Safety cap 20 rounds; 5-10 rounds suffice in practice.
  CONFIRMED_STAGES <- c("high_iter", "stab_confirm")

  final_brackets <- find_brackets(current_best, CRITERIA)
  pending_n      <- bracket_threshold_candidates(final_brackets)
  n_unresolved_0 <- sum(vapply(final_brackets, function(b) is.na(b$hi), logical(1L)))

  log_info(sprintf(
    "\n  Stage 3: mandatory ITER_FINAL confirmation  (%d candidate(s), %d unresolved entering)",
    length(pending_n), n_unresolved_0))

  confirm_round <- 0L
  new_brackets  <- final_brackets   # initialised here; updated every round

  repeat {
    any_unresolved <- any(vapply(new_brackets, function(b) is.na(b$hi), logical(1L)))
    room_to_extend <- max(current_best$n) < EMERGENCY_MAX_N
    if (length(pending_n) == 0L && !(any_unresolved && room_to_extend)) break

    confirm_round <- confirm_round + 1L
    if (confirm_round > 20L) {
      log_warn("  Stage 3: exceeded 20 confirmation rounds. Check logs for pathology.")
      break
    }
    seed_off <- 100000L * confirm_round

    # --- (a) Confirm resolved but not-yet-confirmed candidates ---------------
    if (length(pending_n) > 0L) {
      log_info(sprintf("  Stage 3 round %d: confirming %d candidate(s) at ITER_FINAL  (seed_off=%d)",
                       confirm_round, length(pending_n), seed_off))
      hi_df        <- simulate_n_list(k, pending_n, items_a, items_b, TAU, truth_val,
                                      ITER_FINAL, base_seed, seed_off, "high_iter")
      acc          <- c(acc, list(hi_df))
      current_best <- build_integrated_k(acc)
      new_brackets <- find_brackets(current_best, CRITERIA)
    }

    # Collect next-round candidates from brackets that are resolved but still
    # at a pre-confirmed stage.  A candidate that fails at ITER_FINAL causes its
    # bracket to advance to the next passing row (lower-priority stage); that
    # new hi enters next_cands for round+1.
    next_cands <- integer(0)
    for (i in seq_along(CRITERIA)) {
      hi_n <- new_brackets[[i]]$hi
      if (is.na(hi_n)) next
      row  <- current_best[as.integer(current_best$n) == as.integer(hi_n), , drop = FALSE]
      if (nrow(row) > 0L && !row$stage[1L] %in% CONFIRMED_STAGES)
        next_cands <- c(next_cands, as.integer(hi_n))
    }

    # --- (b) Extension: search above max(current_best$n) for unresolved ------
    # Fires when a criterion's hi is NA — meaning ITER_FINAL invalidated its
    # Stage 2 bracket and no pre-existing passing row survives above it.
    # Uses EXPANSION_TIERS step widths to determine how far to advance per round.
    # Stage "high_iter_ext" (priority 4) allows the next round's "high_iter"
    # (priority 5) to overwrite it, providing a second independent seed.
    if (any(vapply(new_brackets, function(b) is.na(b$hi), logical(1L))) &&
        max(current_best$n) < EMERGENCY_MAX_N) {

      cur_max  <- max(current_best$n)
      ext_step <- EXPANSION_TIERS[[length(EXPANSION_TIERS)]]$step   # fallback
      for (tier in EXPANSION_TIERS) {
        if (cur_max < as.integer(tier$to)) { ext_step <- as.integer(tier$step); break }
      }
      ext_to  <- min(cur_max + ext_step * 20L, EMERGENCY_MAX_N)
      ext_pts <- new_only(seq.int(cur_max + ext_step, ext_to, ext_step), current_best)

      if (length(ext_pts) > 0L) {
        ur_idx   <- which(vapply(new_brackets, function(b) is.na(b$hi), logical(1L)))
        ur_names <- paste(vapply(CRITERIA[ur_idx], `[[`, "", "name"), collapse = ", ")
        log_info(sprintf(
          "  Stage 3 round %d: extending [%d..%d] step=%d (%d pts)  unresolved: %s",
          confirm_round, min(ext_pts), max(ext_pts), ext_step, length(ext_pts), ur_names))
        ext_df       <- simulate_n_list(k, ext_pts, items_a, items_b, TAU, truth_val,
                                        ITER_FINAL, base_seed, seed_off, "high_iter_ext")
        acc          <- c(acc, list(ext_df))
        current_best <- build_integrated_k(acc)
        new_brackets <- find_brackets(current_best, CRITERIA)
        for (i in ur_idx) {
          hi_n <- new_brackets[[i]]$hi
          if (is.na(hi_n)) next
          row  <- current_best[as.integer(current_best$n) == as.integer(hi_n),
                               , drop = FALSE]
          if (nrow(row) > 0L && !row$stage[1L] %in% CONFIRMED_STAGES)
            next_cands <- c(next_cands, as.integer(hi_n))
        }
      }
    }

    pending_n <- sort(unique(next_cands))
    log_debug(sprintf("  Stage 3 round %d complete.  %d pending, %d still unresolved.",
                      confirm_round, length(pending_n),
                      sum(vapply(new_brackets, function(b) is.na(b$hi), logical(1L)))))
  }
  log_info(sprintf("  Stage 3 complete: %d round(s).", confirm_round))

  # ---- Stage 3 (stability window): forward confirmation at +1 and +2 --------
  # Simulates first_hit_n+1 and first_hit_n+2 for each unique resolved threshold n.
  # This provides integer-dense coverage immediately above the threshold, enabling
  # find_stability_threshold() to return stable_confirmed rather than the weaker
  # stable_provisional that would result from the coarse-grid gap above first_hit_n.
  #
  # Important: this establishes LOCAL forward stability only.  It confirms that
  # the criterion holds for three consecutive integers (first_hit_n, +1, +2).
  # It does not assert global monotonic stability for all n > first_hit_n.
  #
  # Uses post-march brackets so +1/+2 offsets track the confirmed threshold n,
  # not the initial Stage 1 candidate (which may have shifted upward).
  # seed_offset matches the LAST high_iter round so stab_confirm points (always
  # at different n) never collide with high_iter rows in the priority merge.
  post_march_brackets <- find_brackets(current_best, CRITERIA)
  confirmed_n         <- bracket_threshold_candidates(post_march_brackets)

  if (length(confirmed_n) > 0L) {
    stab_window_n <- new_only(
      sort(unique(c(confirmed_n + 1L, confirmed_n + 2L))),
      current_best
    )
    log_info(sprintf("  Stage 3 (stability window): %d forward-confirmation point(s)",
                     length(stab_window_n)))
    if (length(stab_window_n) > 0L) {
      stab_seed_off <- 100000L * max(confirm_round, 1L)
      stab_df      <- simulate_n_list(k, stab_window_n, items_a, items_b, TAU, truth_val,
                                      ITER_FINAL, base_seed, stab_seed_off, "stab_confirm")
      acc          <- c(acc, list(stab_df))
      current_best <- build_integrated_k(acc)
    } else {
      log_info("  All stability-window points already simulated.")
    }
  }

  # ---- Build and save outputs ------------------------------------------------
  integrated_df <- build_integrated_k(acc)

  coarse_only  <- integrated_df[integrated_df$stage == "coarse",  ]
  refined_only <- integrated_df[integrated_df$stage != "coarse",  ]

  refined_path    <- file.path(out_base, "refined",     sprintf("k%d_refined.csv",    k))
  integrated_path <- file.path(out_base, "integrated",  sprintf("k%d.csv",            k))

  if (nrow(refined_only) > 0L) write.csv(refined_only,    refined_path,    row.names = FALSE)
  write.csv(integrated_df, integrated_path, row.names = FALSE)

  if (nrow(refined_only) > 0L)
    log_debug(sprintf("\n  Saved: %s", refined_path))
  log_debug(sprintf("  Saved: %s",   integrated_path))

  provenance_df <- build_provenance_k(k, integrated_df, CRITERIA)
  print_k_summary(k, provenance_df, CRITERIA, max(integrated_df$n))

  list(integrated = integrated_df, provenance = provenance_df)
}

# =============================================================================
# MAIN: RUN ALL K, COLLECT PROVENANCE
# =============================================================================

prov_list <- list()

for (k in K_LEVELS) {
  result       <- run_search_k(k)
  prov_list[[length(prov_list) + 1L]] <- result$provenance
}

# Write combined provenance CSV
prov_all  <- do.call(rbind, prov_list)
prov_path <- file.path(out_base, "provenance.csv")
write.csv(prov_all, prov_path, row.names = FALSE)
log_info(sprintf("\nProvenance written: %s", prov_path))

# Write run metadata — records mode, criteria, and key settings for provenance.
meta_path <- file.path(out_base, "run_metadata.txt")
writeLines(c(
  sprintf("run_mode        : %s", RUN_MODE),
  sprintf("pipeline_mode   : %s", if (exists("PIPELINE_MODE")) PIPELINE_MODE else RUN_MODE),
  sprintf("n_criteria      : %d", length(CRITERIA)),
  sprintf("criteria        : %s", paste(vapply(CRITERIA, `[[`, "", "name"), collapse = ", ")),
  sprintf("timestamp       : %s", format(Sys.time(), "%Y-%m-%dT%H:%M:%S")),
  sprintf("k_levels        : %s", paste(K_LEVELS, collapse = ", ")),
  sprintf("tau             : %.2f", TAU),
  sprintf("iter_coarse     : %d", ITER_COARSE),
  sprintf("iter_refine     : %d", ITER_REFINE),
  sprintf("iter_confirm    : %d", ITER_CONFIRM),
  sprintf("iter_final      : %d", ITER_FINAL),
  sprintf("criterion_rule  : 95%% Wald CI lower bound > %.1f | H0 threshold; not alpha | implied alpha ~= 0.025 (consequence of 95%% CI width, not a configured value)",
          if (exists("NULL_EFFECT_BOUNDARY")) NULL_EFFECT_BOUNDARY else 0),
  sprintf("expansion_mode  : %s", EXPANSION_MODE),
  sprintf("emergency_max_n : %d", EMERGENCY_MAX_N),
  sprintf("log_path        : %s", if (exists(".pipeline_log") && !is.null(.pipeline_log$path)) .pipeline_log$path else ""),
  sprintf("out_base        : %s", out_base)), meta_path)
log_info(sprintf("Run metadata written: %s", meta_path))

# =============================================================================
# FINAL SUMMARY TABLE
# =============================================================================

log_info("")
log_info("========================================")
log_info("  THRESHOLD SUMMARY")
log_info("========================================")

hdr <- paste0(sprintf("%-10s", "criterion"),
              paste0(sprintf(" k=%-4d", K_LEVELS), collapse = ""))
log_info(hdr)
log_info(strrep("-", 10 + 7 * length(K_LEVELS)))

for (cr in CRITERIA) {
  cells <- sprintf("%-10s", cr$name)
  for (k in K_LEVELS) {
    row <- prov_all[prov_all$k == k & prov_all$criterion == cr$name, ]
    if (nrow(row) == 0L) {
      cells <- paste0(cells, sprintf(" %-6s", "?"))
    } else if (row$resolved) {
      cells <- paste0(cells, sprintf(" %-6d", row$n_threshold))
    } else {
      cells <- paste0(cells, sprintf(" >%-5d", row$max_n_searched))
    }
  }
  log_info(cells)
}

log_info("")
log_info("Done.")
close_log()
