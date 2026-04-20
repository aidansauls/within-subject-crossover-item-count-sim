#!/usr/bin/env Rscript
# =============================================================================
# load_config.R  —  YAML config loader for the threshold-search pipeline
#
# Provides: load_pipeline_config(config_path)
#
# Reads a YAML config file (see config/README.md) and sets the pipeline
# variables listed below in the calling environment.
#
# Required YAML keys:
#   mode, k_levels, tau, output_dir, iterations (coarse/refine/confirm/final),
#   smoke_test
#
# Variables set in the global environment:
#   PIPELINE_MODE, RUN_MODE
#   K_LEVELS_PAPER1    — integer vector of k values from YAML
#   TAU                — numeric treatment effect
#   SEARCH_OUT_DIR     — base output path (constant: "outputs/threshold_search")
#   ITER_COARSE, ITER_REFINE, ITER_CONFIRM, ITER_FINAL
#   SMOKE_TEST_MODE    — logical; TRUE when smoke_test: true in YAML
#   CONFIG_PATH        — absolute path to the loaded config file (for logging)
#   MIN_VALID_N        — 4L (minimum n for balanced crossover design)
#   STAGE_PRIORITY     — named integer vector (stage deduplication weights)
#   NULL_EFFECT_BOUNDARY — 0 (Wald CI lower bound threshold for detection)
#   TAU_PRESETS        — named numeric vector of canonical tau presets
# =============================================================================

load_pipeline_config <- function(config_path) {
  config_path <- normalizePath(config_path, mustWork = TRUE)

  if (!requireNamespace("yaml", quietly = TRUE)) {
    stop(paste0(
      "Package 'yaml' is required to read config files.\n",
      "Run setup.bat (or: install.packages('yaml')) to install it."
    ))
  }

  cfg <- yaml::read_yaml(config_path)

  # Validate required keys
  required <- c("mode", "k_levels", "tau", "iterations", "smoke_test")
  missing  <- setdiff(required, names(cfg))
  if (length(missing) > 0L) {
    stop(sprintf(
      "Config file is missing required key(s): %s\nFile: %s\nSee config/README.md.",
      paste(missing, collapse = ", "), config_path
    ))
  }
  iter_keys <- c("coarse", "refine", "confirm", "final")
  missing_iter <- setdiff(iter_keys, names(cfg$iterations))
  if (length(missing_iter) > 0L) {
    stop(sprintf(
      "Config file is missing iterations.%s\nFile: %s",
      paste(missing_iter, collapse = ", iterations."), config_path
    ))
  }

  # Resolve calling environment — assign to global env so variables are visible
  # at the script's top level regardless of whether this function is called
  # from inside local({}) or directly at the top level.
  e <- .GlobalEnv

  # ── Mode ─────────────────────────────────────────────────────────────────
  e$PIPELINE_MODE <- cfg$mode
  e$RUN_MODE      <- cfg$mode   # output subdirectory = mode name

  # ── K-levels ─────────────────────────────────────────────────────────────
  e$K_LEVELS_PAPER1 <- as.integer(unlist(cfg$k_levels))

  # ── Treatment effect ─────────────────────────────────────────────────────
  e$TAU <- as.numeric(cfg$tau)

  # ── Output path ──────────────────────────────────────────────────────────
  e$SEARCH_OUT_DIR <- "outputs/threshold_search"   # base; run dir = RUN_MODE

  # ── Iteration budgets ─────────────────────────────────────────────────────
  e$ITER_COARSE  <- as.integer(cfg$iterations$coarse)
  e$ITER_REFINE  <- as.integer(cfg$iterations$refine)
  e$ITER_CONFIRM <- as.integer(cfg$iterations$confirm)
  e$ITER_FINAL   <- as.integer(cfg$iterations$final)

  # ── Smoke-test flag ───────────────────────────────────────────────────────
  e$SMOKE_TEST_MODE <- isTRUE(cfg$smoke_test)

  # ── Config path (for log headers) ─────────────────────────────────────────
  e$CONFIG_PATH <- config_path

  # ── Shared mechanical constants ───────────────────────────────────────────
  # These do not vary between runs and are not exposed in user config files.

  # Minimum valid n for the balanced two-period paired crossover design.
  e$MIN_VALID_N <- 4L

  # Stage deduplication weights for build_integrated_k().
  # At each n the row with the highest priority is retained.
  e$STAGE_PRIORITY <- c(
    coarse        = 1L,
    coarse_exp    = 1L,
    midpoint      = 2L,
    step1         = 3L,
    extended      = 3L,
    step1_ext     = 4L,
    high_iter_ext = 4L,
    high_iter     = 5L,
    stab_confirm  = 5L
  )

  # Null-effect boundary for the detection criterion.
  # Criterion met at n when 95% Wald CI lower bound > NULL_EFFECT_BOUNDARY.
  e$NULL_EFFECT_BOUNDARY <- 0

  # Named tau presets for log labelling.
  e$TAU_PRESETS <- c(small = 0.20, moderate = 0.30, large = 0.50)

  cat(sprintf("[config] loaded  : %s\n", basename(config_path)))
  cat(sprintf("[config] mode    : %s\n", cfg$mode))
  cat(sprintf("[config] k_levels: %s\n", paste(as.integer(unlist(cfg$k_levels)), collapse = ", ")))
  cat(sprintf("[config] tau     : %.2f\n", as.numeric(cfg$tau)))
  cat(sprintf("[config] iters   : coarse=%d  refine=%d  confirm=%d  final=%d\n",
              as.integer(cfg$iterations$coarse), as.integer(cfg$iterations$refine),
              as.integer(cfg$iterations$confirm), as.integer(cfg$iterations$final)))
  if (isTRUE(cfg$smoke_test)) {
    cat("[config] WARNING : smoke_test=true — outputs are for validation only\n")
  }

  invisible(cfg)
}
