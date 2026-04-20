#!/usr/bin/env Rscript
# =============================================================================
# build_authoritative_thresholds.R
#
# Produces the single authoritative threshold table for the item-count paper:
#   outputs/threshold_search/paper_main/final_thresholds_authoritative.csv
#
# Sources:
#   1. outputs/threshold_search/paper_main/all_thresholds_from_logs.csv
#      — 198 rows written by run_threshold_search.R:
#          k=5 (18 criteria, p10_99 and p10_100 skipped) +
#          k=10..50 (20 criteria each)
#   2. Two manually confirmed rows for k=5:
#      - p10_99 : finish_k5_p10_99.R   -> targeted CSV confirmed
#      - p10_100: finish_k5_p10_100.R  -> targeted CSV confirmed
#
# Output columns:
#   k, criterion, first_n, stab_n, stability_label, stage, iter, log_file
#
# Sorted: k ascending, then criterion in canonical 4-family × 5-threshold order.
# =============================================================================

script_path <- tryCatch({
  args     <- commandArgs(trailingOnly = FALSE)
  file_arg <- grep("^--file=", args, value = TRUE)
  if (length(file_arg) == 1L && file_arg != "--file=-")
    normalizePath(sub("^--file=", "", file_arg))
  else
    normalizePath(sys.frame(1)$ofile)
}, error = function(e) NULL)
repo_dir <- if (!is.null(script_path)) {
  normalizePath(file.path(dirname(script_path), "..", ".."), mustWork = FALSE)
} else {
  normalizePath(getwd(), mustWork = FALSE)
}

base_dir <- file.path(repo_dir, "outputs", "threshold_search", "paper_main")
src_csv  <- file.path(base_dir, "all_thresholds_from_logs.csv")
out_csv  <- file.path(base_dir, "final_thresholds_authoritative.csv")

cat("=== build_authoritative_thresholds.R ===\n")
cat(sprintf("repo_dir : %s\n", repo_dir))
cat(sprintf("source   : %s\n", src_csv))
cat(sprintf("output   : %s\n\n", out_csv))

if (!file.exists(src_csv))
  stop(sprintf("Source not found:\n  %s\nRun run_threshold_search.R first.", src_csv))

# ---------------------------------------------------------------------------
# 1. Load base table
# ---------------------------------------------------------------------------
base <- read.csv(src_csv, stringsAsFactors = FALSE)
cat(sprintf("Loaded %d rows from all_thresholds_from_logs.csv.\n", nrow(base)))

# Check for k=5 inventory
k5 <- base[base$k == 5, "criterion"]
cat(sprintf("k=5 criteria present (%d): %s\n\n", length(k5), paste(sort(k5), collapse = ", ")))

missing_cr <- setdiff(c("p10_99", "p10_100"), k5)
if (length(missing_cr) == 0L) {
  cat("All 20 k=5 criteria already present — no injection needed.\n")
} else {
  cat(sprintf("Injecting %d missing k=5 rows: %s\n", length(missing_cr), paste(missing_cr, collapse = ", ")))
}

# ---------------------------------------------------------------------------
# 2. Two confirmed rows from targeted scripts
#    Provenance:
#      p10_99 : finish_k5_p10_99.R
#               first_n=11504  (high_iter 5000-iter, seed_off=100000, es=0.9902 >= 0.99)
#               stab_n =11506  (n+1=11505 FAILS 0.9890; n+2=11506 PASSES 0.9916)
#               stability_label=stable_provisional
#      p10_100: finish_k5_p10_100.R
#               first_n=30000  (high_iter 5000-iter, all precision metrics = 1.0)
#               stab_n =30002  (n+30001=1.0 PASSES; n+30002=1.0 PASSES)
#               stability_label=stable_confirmed
# ---------------------------------------------------------------------------
extra_rows <- data.frame(
  k               = c(5L,                  5L),
  criterion       = c("p10_99",            "p10_100"),
  first_n         = c(11504L,              30000L),
  stab_n          = c(11506L,              30002L),
  stability_label = c("stable_provisional","stable_confirmed"),
  stage           = c("high_iter",         "high_iter"),
  iter            = c(5000L,               5000L),
  log_file        = c("targeted_k5_p10_99", "targeted_k5_p10_100"),
  stringsAsFactors = FALSE
)

# Only append rows for actually missing criteria
inject <- extra_rows[extra_rows$criterion %in% missing_cr, ]
if (nrow(inject) > 0L) {
  cat(sprintf("Appending %d row(s).\n\n", nrow(inject)))
}

combined <- rbind(base, inject)
cat(sprintf("Combined: %d rows across k = %s.\n",
            nrow(combined), paste(sort(unique(combined$k)), collapse = ", ")))

# Verify 20 criteria per k
counts <- tapply(combined$criterion, combined$k, length)
bad    <- names(counts[counts != 20L])
if (length(bad) > 0L) {
  warning(sprintf("k values with unexpected criterion count: %s", paste(bad, collapse = ", ")))
  print(counts)
} else {
  cat("Criteria count: 20 per k — OK.\n")
}

# ---------------------------------------------------------------------------
# 3. Sort: k asc, then criterion in canonical family × threshold order
# ---------------------------------------------------------------------------
CRITERION_ORDER <- c(
  "pow_50",  "pow_80",  "pow_95",  "pow_99",  "pow_100",
  "p30_50",  "p30_80",  "p30_95",  "p30_99",  "p30_100",
  "p20_50",  "p20_80",  "p20_95",  "p20_99",  "p20_100",
  "p10_50",  "p10_80",  "p10_95",  "p10_99",  "p10_100"
)
combined$crit_order <- match(combined$criterion, CRITERION_ORDER)
if (any(is.na(combined$crit_order))) {
  warning("Some criterion values not in CRITERION_ORDER — check spelling:")
  print(combined[is.na(combined$crit_order), c("k", "criterion")])
}
combined <- combined[order(combined$k, combined$crit_order), ]
combined$crit_order <- NULL

# ---------------------------------------------------------------------------
# 4. Write
# ---------------------------------------------------------------------------
write.csv(combined, out_csv, row.names = FALSE)
cat(sprintf("\nWrote %d rows to:\n  %s\n", nrow(combined), out_csv))

# ---------------------------------------------------------------------------
# 5. Quick sanity print
# ---------------------------------------------------------------------------
cat("\nSample rows (k=5, p10 family):\n")
print(combined[combined$k == 5 & grepl("^p10", combined$criterion), ], row.names = FALSE)

cat("\nfirst_n range by k:\n")
for (kk in sort(unique(combined$k))) {
  sub <- combined[combined$k == kk, ]
  cat(sprintf("  k=%-3d  first_n: [%5d, %6d]  stab_n: [%5d, %6d]\n",
              kk, min(sub$first_n), max(sub$first_n),
              min(sub$stab_n),   max(sub$stab_n)))
}

cat("\nDone.\n")
