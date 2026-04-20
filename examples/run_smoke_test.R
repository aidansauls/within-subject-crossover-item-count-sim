#!/usr/bin/env Rscript
# =============================================================================
# examples/run_smoke_test.R
#
# Fast end-to-end pipeline smoke test.
# Verifies the pipeline loads and runs without errors in under 5 minutes.
#
# Usage (from repo root):
#   Rscript examples/run_smoke_test.R
#   -- or double-click --
#   smoke_test.bat
#
# What this tests:
#   - YAML config loading (config/smoke_test.yml)
#   - All core modules load (src/core/)
#   - Monte Carlo engine runs for k=10, reduced iteration budgets
#   - Output directories are created; at least one CSV is written
#
# What this does NOT test:
#   - Full threshold search (all k-levels, full iteration budgets)
#   - Authoritative table construction (build_authoritative_thresholds.R)
#   - Figure/table generation (make_item_count_outputs.R)
#
# IMPORTANT: outputs go to outputs/threshold_search/smoke_test/ (gitignored)
# DO NOT use smoke-test outputs for any analysis.
# =============================================================================

cat("=================================================================\n")
cat("  SMOKE TEST — within-subject crossover item-count pipeline\n")
cat("=================================================================\n")
cat("Config: config/smoke_test.yml\n")
cat("Mode  : smoke_test  (5 criteria, reduced iteration budgets)\n")
cat("K     : 10 only\n")
cat("TAU   : 0.30  (from config/smoke_test.yml)\n")
cat("Output: outputs/threshold_search/smoke_test/  (gitignored)\n")
cat("WARNING: DO NOT use smoke-test outputs for analysis.\n")
cat("-----------------------------------------------------------------\n\n")

# Resolve repo root from this script's location
script_path <- tryCatch({
  args     <- commandArgs(trailingOnly = FALSE)
  file_arg <- grep("^--file=", args, value = TRUE)
  if (length(file_arg) == 1L && file_arg != "--file=-")
    normalizePath(sub("^--file=", "", file_arg))
  else
    normalizePath(sys.frame(1)$ofile)
}, error = function(e) NULL)

repo_dir <- if (!is.null(script_path)) {
  normalizePath(file.path(dirname(script_path), ".."), mustWork = FALSE)
} else {
  normalizePath(getwd(), mustWork = FALSE)
}

# Set working directory to repo root (required for relative output paths)
setwd(repo_dir)
cat(sprintf("repo_dir : %s\n\n", repo_dir))

# Select smoke_test YAML config
Sys.setenv(THRESHOLD_RUN_MODE = "smoke_test")

# Run the threshold search pipeline
pipeline_script <- file.path(repo_dir, "src", "pipeline", "run_threshold_search.R")
if (!file.exists(pipeline_script)) {
  stop(sprintf("Pipeline script not found:\n  %s\nRun from the repo root.", pipeline_script))
}

cat("--- Starting pipeline (run_threshold_search.R) ---\n")
source(pipeline_script, local = FALSE)
cat("\n--- Smoke test complete ---\n")
cat("Check outputs/threshold_search/smoke_test/ for results.\n")
