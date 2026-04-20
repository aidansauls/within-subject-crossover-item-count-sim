#!/usr/bin/env Rscript
# =============================================================================
# make_item_count_outputs.R
#
#   Single-entry reporting script for the item-count paper.
#   Reads exclusively from the authoritative threshold table — no simulation
#   data, no run directories, no config files.
#
# Usage (from within-subject-crossover-item-count-sim/):
#   Rscript src/pipeline/make_item_count_outputs.R
#
# Optional environment variable:
#   OUTPUT_PARENT   Parent folder under outputs/ for all generated files.
#                   Default: item_count_paper
#                   Example: SET OUTPUT_PARENT=my_custom_run
#
# Source of truth:
#   outputs/threshold_search/paper_main/final_thresholds_authoritative.csv
#   (200 rows: 10 k-values × 20 criteria)
#
# Main outputs  ->  outputs/item_count_paper/figures/main/
#   Fig1_threshold_ladder.{pdf,png}     Full 20-criterion ladder (all k)
#   Fig2_practical_planning.{pdf,png}   8-criterion practical subset (all k)
#   Fig3_diminishing_returns.{pdf,png}  4-panel Δn for pow/p30/p20/p10 at 95%
#
# Main tables   ->  outputs/item_count_paper/tables/main/
#   T1_core_planning.csv                10 × 8 practical planning thresholds
#   T2_transitions.csv                  9-pair adjacent-k Δn table
#
# Supplement    ->  outputs/item_count_paper/figures/supplement/
#   FigS1_full_audit.{pdf,png}          All 200 thresholds: first_n + stab_n
#
# Supplement    ->  outputs/item_count_paper/tables/supplement/
#   TS1_authoritative_full.csv          All 200 rows, readable column headers
#   TS2_full_criterion_matrix.csv       10 × 20 pivot (all criteria × all k)
#   TS3_burden_time.csv                 Assessment-time burden (assumed rate)
#   TS3_burden_time_note.txt            Documents the time-assumption value
#
# Log           ->  outputs/item_count_paper/logs/  (only if WRITE_REPORT_LOGS=1)
#   make_item_count_outputs_[timestamp].log
# =============================================================================

suppressPackageStartupMessages({
  library(ggplot2)
  library(dplyr)
  library(tidyr)
  library(scales)
})

# =============================================================================
# PATHS
# =============================================================================

SRC_FILE <- file.path("outputs", "threshold_search", "paper_main",
                      "final_thresholds_authoritative.csv")
if (!file.exists(SRC_FILE)) {
  stop(
    "Source file not found: ", SRC_FILE,
    "\nRun this script from the within-subject-crossover-item-count-sim/ directory.\n",
    "Required file is produced by src/pipeline/build_authoritative_thresholds.R."
  )
}

# Output parent folder. Default: "item_count_paper".
# Override by setting OUTPUT_PARENT before running, e.g.:
#   SET OUTPUT_PARENT=my_custom_run && Rscript src/pipeline/make_item_count_outputs.R
OUT_PARENT <- {
  p <- Sys.getenv("OUTPUT_PARENT")
  if (nchar(trimws(p)) == 0L) "item_count_paper" else trimws(p)
}

OUT_MAIN_FIG  <- file.path("outputs", OUT_PARENT, "figures", "main")
OUT_SUPP_FIG  <- file.path("outputs", OUT_PARENT, "figures", "supplement")
OUT_MAIN_TBL  <- file.path("outputs", OUT_PARENT, "tables", "main")
OUT_SUPP_TBL  <- file.path("outputs", OUT_PARENT, "tables", "supplement")
OUT_LOG       <- file.path("outputs", OUT_PARENT, "logs")
WRITE_LOGS    <- identical(Sys.getenv("WRITE_REPORT_LOGS"), "1")

output_dirs <- c(OUT_MAIN_FIG, OUT_SUPP_FIG, OUT_MAIN_TBL, OUT_SUPP_TBL)
if (WRITE_LOGS) output_dirs <- c(output_dirs, OUT_LOG)
for (d in output_dirs) {
  dir.create(d, recursive = TRUE, showWarnings = FALSE)
}

# =============================================================================
# LOAD + VALIDATE SOURCE DATA
# =============================================================================

auth <- read.csv(SRC_FILE, stringsAsFactors = FALSE)

if (nrow(auth) != 200L) {
  stop("Expected 200 rows in authoritative CSV; got ", nrow(auth),
       ". Run build_authoritative_thresholds.R first.")
}
needed_cols <- c("k", "criterion", "first_n", "stab_n", "stability_label")
missing_cols <- setdiff(needed_cols, names(auth))
if (length(missing_cols) > 0L) {
  stop("Missing columns in source CSV: ", paste(missing_cols, collapse = ", "))
}

cat(sprintf("Loaded %d rows from %s\n", nrow(auth), SRC_FILE))

# =============================================================================
# CONSTANTS: criterion ordering, labels, colors
# =============================================================================

K_LEVELS <- seq(5L, 50L, by = 5L)

# Canonical display order: grouped by family, ascending threshold within family.
# Least demanding at bottom of y-axis (row 1), most demanding at top (row 20).
CRITERION_ORDER <- c(
  "pow_50",  "pow_80",  "pow_95",  "pow_99",  "pow_100",
  "p30_50",  "p30_80",  "p30_95",  "p30_99",  "p30_100",
  "p20_50",  "p20_80",  "p20_95",  "p20_99",  "p20_100",
  "p10_50",  "p10_80",  "p10_95",  "p10_99",  "p10_100"
)

CRITERION_LABELS <- c(
  "pow_50"  = "Power \u226550%",
  "pow_80"  = "Power \u226580%",
  "pow_95"  = "Power \u226595%",
  "pow_99"  = "Power \u226599%",
  "pow_100" = "Power = 100%",
  "p30_50"  = "\u00b130% at \u226550%",
  "p30_80"  = "\u00b130% at \u226580%",
  "p30_95"  = "\u00b130% at \u226595%",
  "p30_99"  = "\u00b130% at \u226599%",
  "p30_100" = "\u00b130% at 100%",
  "p20_50"  = "\u00b120% at \u226550%",
  "p20_80"  = "\u00b120% at \u226580%",
  "p20_95"  = "\u00b120% at \u226595%",
  "p20_99"  = "\u00b120% at \u226599%",
  "p20_100" = "\u00b120% at 100%",
  "p10_50"  = "\u00b110% at \u226550%",
  "p10_80"  = "\u00b110% at \u226580%",
  "p10_95"  = "\u00b110% at \u226595%",
  "p10_99"  = "\u00b110% at \u226599%",
  "p10_100" = "\u00b110% at 100%"
)

# Viridis-inspired palette: k=5 (lime-green, clearly visible on white) to k=50 (deep purple).
# Shifted from the standard viridis start to avoid near-invisible bright yellow (#FDE725) on
# white backgrounds. The dark end (k>=40) is unchanged.
K_COLORS <- c(
  "5"  = "#8CCD48",  # lime green   -- clearly legible on white
  "10" = "#4BBF6B",  # medium green
  "15" = "#26AF7F",  # green-teal
  "20" = "#1F9B8A",  # teal
  "25" = "#228C8D",  # cool teal
  "30" = "#287BA4",  # medium blue  (more distinct from teal than #26828E)
  "35" = "#3263A5",  # royal blue
  "40" = "#3D4989",  # slate blue   (unchanged)
  "45" = "#462878",  # blue-purple  (unchanged)
  "50" = "#440154"   # deep purple  (unchanged)
)

# Log-scale x-axis breaks and compact labels (e.g. 1000 -> "1K")
N_BREAKS <- c(10, 20, 50, 100, 200, 500, 1000, 2000, 5000, 10000, 30000)
n_label <- function(x) {
  ifelse(x >= 1000, paste0(x / 1000, "K"), as.character(x))
}

# Separator y-positions between criterion families (between rows 5/6, 10/11, 15/16)
FAMILY_SEPS <- c(5.5, 10.5, 15.5)

# =============================================================================
# BASE THEME
# =============================================================================

theme_ic <- function(base_size = 11) {
  theme_bw(base_size = base_size) +
    theme(
      panel.grid.minor   = element_blank(),
      panel.grid.major.y = element_line(linewidth = 0.25, colour = "grey90"),
      panel.grid.major.x = element_line(linewidth = 0.25, colour = "grey88"),
      legend.position    = "right",
      legend.key.size    = unit(0.55, "lines"),
      axis.text          = element_text(size = 9),
      axis.text.y        = element_text(size = 8.5, hjust = 1),
      strip.background   = element_rect(fill = "grey95", colour = "grey70"),
      strip.text         = element_text(size = 9, face = "bold"),
      plot.title         = element_text(size = 11.5, face = "bold"),
      plot.subtitle      = element_text(size = 9,    colour = "grey30"),
      plot.caption       = element_text(size = 7.5,  colour = "grey40", hjust = 0)
    )
}

# =============================================================================
# HELPER: save figure as PDF + PNG
# =============================================================================

save_fig <- function(p, stem, dir, width, height) {
  ggsave(file.path(dir, paste0(stem, ".pdf")), plot = p,
         width = width, height = height, device = "pdf", units = "in")
  ggsave(file.path(dir, paste0(stem, ".png")), plot = p,
         width = width, height = height, dpi = 300, units = "in")
  cat(sprintf("  -> %s.{pdf,png}\n", file.path(dir, stem)))
  invisible(NULL)
}

# =============================================================================
# PREPARE BASE DATA FRAME
# =============================================================================

df <- auth %>%
  mutate(
    criterion  = factor(criterion, levels = CRITERION_ORDER),
    crit_label = factor(
      CRITERION_LABELS[as.character(criterion)],
      levels = CRITERION_LABELS[CRITERION_ORDER]
    ),
    k_fac      = factor(k, levels = K_LEVELS)
  )

# =============================================================================
# FIGURE 1 — Full threshold ladder (all 20 criteria × all 10 k)
#   x-axis:  first_n, log10 scale
#   y-axis:  all 20 criterion labels (least demanding at bottom)
#   color:   k (10-level sequential blue)
#   design:  dot strip; no connecting lines (200 points total — lines add clutter)
# =============================================================================

cat("\nBuilding Fig1_threshold_ladder ...\n")

fig1 <- ggplot(df, aes(x = first_n, y = crit_label, colour = k_fac)) +
  # Alternating light-grey bands highlight the +-30% (rows 6-10) and +-10% (rows 16-20) families
  annotate("rect", xmin = 1, xmax = 1e6, ymin =  5.5, ymax = 10.5,
           fill = "grey93", colour = NA) +
  annotate("rect", xmin = 1, xmax = 1e6, ymin = 15.5, ymax = 20.5,
           fill = "grey93", colour = NA) +
  geom_hline(
    yintercept = FAMILY_SEPS,
    colour = "grey45", linewidth = 0.45, linetype = "dotted"
  ) +
  geom_point(size = 2.8, alpha = 0.85) +
  scale_x_log10(
    breaks = N_BREAKS,
    labels = n_label,
    limits = c(8, 38000),
    expand = expansion(mult = c(0.02, 0.04))
  ) +
  scale_colour_manual(
    values  = K_COLORS,
    name    = "Items\nper form (k)",
    guide   = guide_legend(reverse = TRUE, override.aes = list(size = 3.5))
  ) +
  labs(
    x = "Required sample size (n, log scale)",
    y = NULL
  ) +
  theme_ic()

save_fig(fig1, "Fig1_threshold_ladder", OUT_MAIN_FIG, width = 8.5, height = 7.5)

# =============================================================================
# FIGURE 2 — Practical planning subset (8 criteria × all 10 k)
#   x-axis:  first_n, log10 scale
#   y-axis:  8 selected criterion labels
#   color:   k (10-level sequential blue)
#   design:  connected lines within each k show the n range across criteria
# =============================================================================

cat("Building Fig2_practical_planning ...\n")

# Practical subset: three power levels + two precision bands at two thresholds
# (excludes ±10% precision — impractical n for most studies,
#  excludes 50%/100% extremes, excludes p99/p100 precision as supplementary)
PRACTICAL_CRITERIA <- c(
  "pow_80", "pow_95", "pow_99",
  "p30_80", "p30_95", "p30_99",
  "p20_80", "p20_95"
)

df2 <- df %>%
  filter(as.character(criterion) %in% PRACTICAL_CRITERIA) %>%
  droplevels() %>%
  mutate(
    crit_label = factor(
      CRITERION_LABELS[as.character(criterion)],
      levels = CRITERION_LABELS[PRACTICAL_CRITERIA]
    )
  )

# Family separator position between row 3 (pow_99) and row 4 (p30_80)
FIG2_SEPS <- c(3.5, 6.5)

fig2 <- ggplot(df2, aes(x = first_n, y = crit_label, colour = k_fac)) +
  # Shade the +-30% precision group (rows 4-6) for family grouping clarity
  annotate("rect", xmin = 1, xmax = 1e6, ymin = 3.5, ymax = 6.5,
           fill = "grey93", colour = NA) +
  geom_hline(
    yintercept = FIG2_SEPS,
    colour = "grey45", linewidth = 0.45, linetype = "dotted"
  ) +
  # Connecting lines within each k show how n scales across criteria
  geom_line(aes(group = k_fac), alpha = 0.20, linewidth = 0.3,
            orientation = "y") +
  geom_point(size = 3.2, alpha = 0.92) +
  scale_x_log10(
    breaks = N_BREAKS,
    labels = n_label,
    limits = c(8, 2200),
    expand = expansion(mult = c(0.02, 0.05))
  ) +
  scale_colour_manual(
    values = K_COLORS,
    name   = "Items\nper form (k)",
    guide  = guide_legend(reverse = TRUE, override.aes = list(size = 3.5))
  ) +
  labs(
    x = "Required sample size (n, log scale)",
    y = NULL
  ) +
  theme_ic()

save_fig(fig2, "Fig2_practical_planning", OUT_MAIN_FIG, width = 8.0, height = 5.0)

# =============================================================================
# FIGURE 3 — Diminishing returns (four 95%-criterion families, faceted)
#   x-axis:  adjacent-k pair label (k → k+5)
#   y-axis:  Δn saved by adding 5 items (free scale per panel)
#   panels:  pow_95 / p30_95 / p20_95 / p10_95 (one per family)
#   caption: must state explicitly which threshold is shown in each panel
# =============================================================================

cat("Building Fig3_diminishing_returns ...\n")

DR_CRITERIA     <- c("pow_95", "p30_95", "p20_95", "p10_95")
DR_PANEL_LABELS <- c(
  "pow_95" = "Power (95%-rate criterion)",
  "p30_95" = "+-30% precision (95%-rate)",
  "p20_95" = "+-20% precision (95%-rate)",
  "p10_95" = "+-10% precision (95%-rate)"
)

dr_df <- df %>%
  filter(as.character(criterion) %in% DR_CRITERIA) %>%
  arrange(criterion, k) %>%
  group_by(criterion) %>%
  mutate(
    k_to    = lead(k),
    delta_n = first_n - lead(first_n)   # positive: higher k needs less n
  ) %>%
  filter(!is.na(k_to)) %>%
  ungroup() %>%
  mutate(
    k_pair      = factor(
      paste0(k, "->", k_to),
      levels = paste0(K_LEVELS[-length(K_LEVELS)], "->",
                      K_LEVELS[-1L])
    ),
    panel_label = factor(
      DR_PANEL_LABELS[as.character(criterion)],
      levels = DR_PANEL_LABELS
    )
  )

fig3 <- ggplot(dr_df, aes(x = k_pair, y = delta_n)) +
  geom_col(fill = "#4A7CB5", width = 0.65, colour = NA) +
  geom_text(aes(label = scales::comma(delta_n)),
            vjust = -0.4, size = 2.6, colour = "grey25") +
  facet_wrap(~panel_label, ncol = 2, scales = "free_y") +
  scale_y_continuous(
    expand = expansion(mult = c(0, 0.22)),
    labels = scales::comma
  ) +
  labs(
    x = "Adjacent item-count step (k -> k+5)",
    y = "Sample size saved (delta_n)"
  ) +
  theme_ic() +
  theme(
    axis.text.x     = element_text(size = 8, angle = 40, hjust = 1),
    panel.grid.major.x = element_blank()
  )

save_fig(fig3, "Fig3_diminishing_returns", OUT_MAIN_FIG, width = 8.5, height = 6.5)

# =============================================================================
# TABLE 1 — Core practical planning thresholds (10 k × 8 criteria)
# =============================================================================

cat("Building T1_core_planning ...\n")

T1_CRITERIA <- c(
  "pow_80", "pow_95", "pow_99",
  "p30_80", "p30_95", "p30_99",
  "p20_80", "p20_95"
)

t1 <- auth %>%
  filter(criterion %in% T1_CRITERIA) %>%
  select(k, criterion, first_n) %>%
  pivot_wider(names_from = criterion, values_from = first_n) %>%
  arrange(k) %>%
  select(k, all_of(T1_CRITERIA))

write.csv(t1, file.path(OUT_MAIN_TBL, "T1_core_planning.csv"), row.names = FALSE)
cat(sprintf("  -> T1_core_planning.csv  [%d rows x %d cols]\n", nrow(t1), ncol(t1)))

# =============================================================================
# TABLE 2 — Adjacent-k transition / diminishing-returns table
#   9 adjacent-k pairs × Δn for 7 criteria
#   Intended for the manuscript transition/planning discussion
# =============================================================================

cat("Building T2_transitions ...\n")

T2_CRITERIA <- c("pow_80", "pow_95", "p30_80", "p30_95", "p20_80", "p20_95", "p10_95")

t2 <- auth %>%
  filter(criterion %in% T2_CRITERIA) %>%
  arrange(criterion, k) %>%
  group_by(criterion) %>%
  mutate(
    k_to    = lead(k),
    delta_n = first_n - lead(first_n)
  ) %>%
  filter(!is.na(k_to)) %>%
  ungroup() %>%
  select(k_from = k, k_to, criterion, delta_n) %>%
  pivot_wider(
    names_from  = criterion,
    values_from = delta_n,
    names_prefix = "delta_"
  ) %>%
  arrange(k_from)

write.csv(t2, file.path(OUT_MAIN_TBL, "T2_transitions.csv"), row.names = FALSE)
cat(sprintf("  -> T2_transitions.csv  [%d rows x %d cols]\n", nrow(t2), ncol(t2)))

# =============================================================================
# SUPPLEMENT FIGURE S1 — Full audit: first_n and stab_n for all 200 thresholds
#   Filled points = first qualifying n
#   Open points   = stability-window n (stab_n)
#   Coincident filled + open = stable_confirmed
#   Separated           = stable_provisional
# =============================================================================

cat("Building FigS1_full_audit ...\n")

df_audit <- auth %>%
  mutate(
    criterion  = factor(criterion, levels = CRITERION_ORDER),
    crit_label = factor(
      CRITERION_LABELS[as.character(criterion)],
      levels = CRITERION_LABELS[CRITERION_ORDER]
    ),
    k_fac = factor(k, levels = K_LEVELS)
  ) %>%
  pivot_longer(
    cols      = c(first_n, stab_n),
    names_to  = "n_type",
    values_to = "n_val"
  ) %>%
  mutate(
    n_type = factor(
      n_type,
      levels = c("first_n", "stab_n"),
      labels = c("first qualifying n", "stability window n")
    )
  )

figs1 <- ggplot(df_audit,
                aes(x = n_val, y = crit_label,
                    colour = k_fac,
                    shape  = n_type,
                    alpha  = n_type)) +
  # Same alternating family shading as Fig1 for visual consistency
  annotate("rect", xmin = 1, xmax = 1e6, ymin =  5.5, ymax = 10.5,
           fill = "grey93", colour = NA) +
  annotate("rect", xmin = 1, xmax = 1e6, ymin = 15.5, ymax = 20.5,
           fill = "grey93", colour = NA) +
  geom_hline(
    yintercept = FAMILY_SEPS,
    colour = "grey45", linewidth = 0.45, linetype = "dotted"
  ) +
  geom_point(size = 1.6) +
  scale_x_log10(
    breaks = N_BREAKS,
    labels = n_label,
    limits = c(8, 38000),
    expand = expansion(mult = c(0.02, 0.04))
  ) +
  scale_colour_manual(
    values = K_COLORS,
    name   = "Items\nper form (k)",
    guide  = guide_legend(reverse = TRUE, override.aes = list(size = 3))
  ) +
  scale_shape_manual(
    values = c("first qualifying n" = 16L, "stability window n" = 1L),
    name   = "Threshold type"
  ) +
  scale_alpha_manual(
    values = c("first qualifying n" = 0.90, "stability window n" = 0.55),
    name   = "Threshold type"
  ) +
  labs(
    x = "n (log scale)",
    y = NULL
  ) +
  theme_ic()

save_fig(figs1, "FigS1_full_audit", OUT_SUPP_FIG, width = 9.0, height = 8.0)

# =============================================================================
# SUPPLEMENT TABLE S1 — Full authoritative table (200 rows, readable headers)
# =============================================================================

cat("Building TS1_authoritative_full ...\n")

ts1 <- auth %>%
  rename(
    items_per_form     = k,
    planning_criterion = criterion,
    threshold_first_n  = first_n,
    stability_window_n = stab_n,
    stability_status   = stability_label,
    search_stage       = stage,
    iterations         = iter,
    source_log         = log_file
  )

write.csv(ts1, file.path(OUT_SUPP_TBL, "TS1_authoritative_full.csv"),
          row.names = FALSE)
cat(sprintf("  -> TS1_authoritative_full.csv  [%d rows]\n", nrow(ts1)))

# =============================================================================
# SUPPLEMENT TABLE S2 — Full 20-criterion threshold matrix (10 k × 20 criteria)
# =============================================================================

cat("Building TS2_full_criterion_matrix ...\n")

ts2 <- auth %>%
  select(k, criterion, first_n) %>%
  pivot_wider(names_from = criterion, values_from = first_n) %>%
  arrange(k) %>%
  select(k, all_of(CRITERION_ORDER))

write.csv(ts2, file.path(OUT_SUPP_TBL, "TS2_full_criterion_matrix.csv"),
          row.names = FALSE)
cat(sprintf("  -> TS2_full_criterion_matrix.csv  [%d rows x %d cols]\n",
            nrow(ts2), ncol(ts2)))

# =============================================================================
# SUPPLEMENT TABLE S3 — Assessment burden / time (with explicit time assumption)
#
# ASSUMPTION: total assessment time is estimated as 2 * k * BURDEN_MINUTES_PER_ITEM.
#   - Factor of 2: both forms are administered (pre/post crossover design).
#   - BURDEN_MINUTES_PER_ITEM: a fixed planning assumption, not an empirically
#     measured value. Adjust this constant to reflect the item type in your study.
#   - The assumed rate is recorded in both the CSV header and the companion note.
# =============================================================================

cat("Building TS3_burden_time ...\n")

BURDEN_MINUTES_PER_ITEM <- 2.0   # ASSUMED: minutes per item, per form

BURDEN_NOTE <- paste0(
  "Assessment time assumption: ",
  BURDEN_MINUTES_PER_ITEM, " minutes per item per form (FIXED PLANNING ASSUMPTION). ",
  "Total = 2 * k * ", BURDEN_MINUTES_PER_ITEM, " min. ",
  "This value is not empirically measured. Revise BURDEN_MINUTES_PER_ITEM in ",
  "scripts/make_item_count_outputs.R to match your study's item format."
)

ts3 <- auth %>%
  filter(criterion %in% c("pow_80", "pow_95", "p30_95", "p20_95", "p10_95")) %>%
  select(k, criterion, first_n) %>%
  pivot_wider(names_from = criterion, values_from = first_n) %>%
  arrange(k) %>%
  mutate(
    total_items_both_forms = 2L * k,
    assumed_min_per_item   = BURDEN_MINUTES_PER_ITEM,
    est_assess_time_min    = total_items_both_forms * BURDEN_MINUTES_PER_ITEM
  ) %>%
  select(
    k,
    total_items_both_forms,
    assumed_min_per_item,
    est_assess_time_min,
    n_pow80  = pow_80,
    n_pow95  = pow_95,
    n_p30_95 = p30_95,
    n_p20_95 = p20_95,
    n_p10_95 = p10_95
  )

# Write note file alongside the table (not embedded in CSV to keep it parseable)
writeLines(
  c("TS3_burden_time.csv - time assumption note",
    "",
    BURDEN_NOTE,
    "",
    paste0("Source: ", SRC_FILE)),
  file.path(OUT_SUPP_TBL, "TS3_burden_time_note.txt")
)

write.csv(ts3, file.path(OUT_SUPP_TBL, "TS3_burden_time.csv"), row.names = FALSE)
cat(sprintf("  -> TS3_burden_time.csv  [%d rows x %d cols]\n", nrow(ts3), ncol(ts3)))
cat(sprintf("  -> TS3_burden_time_note.txt\n"))

# =============================================================================
# TABLE IMAGES — companion script
# =============================================================================

cat("\nSourcing make_item_count_table_images.R ...\n")
source(file.path("src", "reporting", "make_item_count_table_images.R"))

# =============================================================================
# RUN LOG  (written only when WRITE_REPORT_LOGS=1)
# =============================================================================

if (WRITE_LOGS) {
  log_ts   <- format(Sys.time(), "%Y%m%d-%H%M%S")
  log_path <- file.path(OUT_LOG, paste0("make_item_count_outputs_", log_ts, ".log"))

  log_lines <- c(
    paste0("make_item_count_outputs.R  completed at ", format(Sys.time())),
    paste0("R version: ", R.version$version.string),
    paste0("Source file: ", normalizePath(SRC_FILE)),
    paste0("Source rows: ", nrow(auth)),
    "",
    "--- Main outputs ---",
    paste0("Fig1_threshold_ladder.{pdf,png}     -> ", OUT_MAIN_FIG),
    paste0("Fig2_practical_planning.{pdf,png}   -> ", OUT_MAIN_FIG),
    paste0("Fig3_diminishing_returns.{pdf,png}  -> ", OUT_MAIN_FIG),
    paste0("T1_core_planning.csv                -> ", OUT_MAIN_TBL),
    paste0("T2_transitions.csv                  -> ", OUT_MAIN_TBL),
    "",
    "--- Supplement outputs ---",
    paste0("FigS1_full_audit.{pdf,png}          -> ", OUT_SUPP_FIG),
    paste0("TS1_authoritative_full.csv          -> ", OUT_SUPP_TBL),
    paste0("TS2_full_criterion_matrix.csv       -> ", OUT_SUPP_TBL),
    paste0("TS3_burden_time.csv                 -> ", OUT_SUPP_TBL),
    paste0("TS3_burden_time_note.txt            -> ", OUT_SUPP_TBL),
    "",
    "--- Table images ---",
    paste0("T1_core_planning.{pdf,png}          -> outputs/", OUT_PARENT, "/table_images"),
    paste0("T2_transitions.{pdf,png}            -> outputs/", OUT_PARENT, "/table_images"),
    paste0("TS2_full_criterion_matrix.{pdf,png} -> outputs/", OUT_PARENT, "/table_images"),
    paste0("TS3_burden_time.{pdf,png}           -> outputs/", OUT_PARENT, "/table_images"),
    "",
    paste0("Burden assumption: ", BURDEN_MINUTES_PER_ITEM, " min/item (TS3 only)"),
    "",
    "Status: COMPLETE"
  )

  writeLines(log_lines, log_path)
  cat(sprintf("\nAll outputs complete. Log: %s\n", log_path))
} else {
  cat("\nAll outputs complete.\n")
}
