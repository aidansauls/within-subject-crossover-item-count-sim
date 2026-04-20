#!/usr/bin/env Rscript
# =============================================================================
# make_item_count_table_images.R
#
#   Renders PNG + PDF image versions of all item-count tables.
#   Reads CSV files produced by make_item_count_outputs.R.
#
#   DATA INTEGRITY: no values are altered.
#   DISPLAY ONLY: column names remapped to compact readable labels; integers
#   formatted with comma separators.
#
#   Each image contains ONLY the table body -- no title, no caption.
#
# Usage (from within-subject-crossover-item-count-sim/):
#   Rscript scripts/make_item_count_table_images.R
#   (also sourced at the end of make_item_count_outputs.R)
#
# Requires: grid, gridExtra
#
# Output: outputs/item_count_paper/table_images/
#   T1_core_planning.{pdf,png}          -- 10 rows x 9 cols
#   T2_transitions.{pdf,png}            -- 9 rows x 9 cols
#   TS2_full_criterion_matrix.{pdf,png} -- 10 rows x 21 cols (full, wide canvas)
#   TS2_family_power.{pdf,png}          -- 10 rows x 6 cols  (Power family panel)
#   TS2_family_p30.{pdf,png}            -- 10 rows x 6 cols  (+/-30% family panel)
#   TS2_family_p20.{pdf,png}            -- 10 rows x 6 cols  (+/-20% family panel)
#   TS2_family_p10.{pdf,png}            -- 10 rows x 6 cols  (+/-10% family panel)
#   TS3_burden_time.{pdf,png}           -- 10 rows x 9 cols
# =============================================================================

if (!requireNamespace("gridExtra", quietly = TRUE)) {
  stop("Package 'gridExtra' is required.\nInstall with: install.packages('gridExtra')")
}

suppressPackageStartupMessages({
  library(grid)
  library(gridExtra)
})

# =============================================================================
# PATHS
# =============================================================================

# Output parent folder. Inherits OUTPUT_PARENT from the environment (set by
# run_paper_outputs.bat or the calling script). Default: "item_count_paper".
OUT_PARENT <- {
  p <- Sys.getenv("OUTPUT_PARENT")
  if (nchar(trimws(p)) == 0L) "item_count_paper" else trimws(p)
}

TBL_MAIN <- file.path("outputs", OUT_PARENT, "tables", "main")
TBL_SUPP <- file.path("outputs", OUT_PARENT, "tables", "supplement")
OUT_DIR  <- file.path("outputs", OUT_PARENT, "table_images")

for (src in c(TBL_MAIN, TBL_SUPP)) {
  if (!dir.exists(src))
    stop("Source table directory not found: ", src,
         "\nRun make_item_count_outputs.R first.")
}
dir.create(OUT_DIR, recursive = TRUE, showWarnings = FALSE)

# =============================================================================
# DISPLAY LABEL MAP  (compact, ASCII-safe, display-only -- no data changed)
#
# Keys   = column names exactly as they appear in the CSV files.
# Values = short readable display labels used only in rendered headers.
# =============================================================================

COL_LABELS <- c(
  # ---- identity ----
  "k"                      = "Items per form (k)",
  "k_from"                 = "k (from)",
  "k_to"                   = "k (to)",

  # ---- power criteria ----
  "pow_50"                 = "Power >=50%",
  "pow_80"                 = "Power >=80%",
  "pow_95"                 = "Power >=95%",
  "pow_99"                 = "Power >=99%",
  "pow_100"                = "Power =100%",

  # ---- +/-30% precision criteria ----
  "p30_50"                 = "+/-30% in >=50%",
  "p30_80"                 = "+/-30% in >=80%",
  "p30_95"                 = "+/-30% in >=95%",
  "p30_99"                 = "+/-30% in >=99%",
  "p30_100"                = "+/-30% in 100%",

  # ---- +/-20% precision criteria ----
  "p20_50"                 = "+/-20% in >=50%",
  "p20_80"                 = "+/-20% in >=80%",
  "p20_95"                 = "+/-20% in >=95%",
  "p20_99"                 = "+/-20% in >=99%",
  "p20_100"                = "+/-20% in 100%",

  # ---- +/-10% precision criteria ----
  "p10_50"                 = "+/-10% in >=50%",
  "p10_80"                 = "+/-10% in >=80%",
  "p10_95"                 = "+/-10% in >=95%",
  "p10_99"                 = "+/-10% in >=99%",
  "p10_100"                = "+/-10% in 100%",

  # ---- T2 transition delta columns ----
  "delta_pow_80"           = "Delta n | Power >=80%",
  "delta_pow_95"           = "Delta n | Power >=95%",
  "delta_pow_99"           = "Delta n | Power >=99%",
  "delta_p30_80"           = "Delta n | +/-30% at >=80%",
  "delta_p30_95"           = "Delta n | +/-30% at >=95%",
  "delta_p30_99"           = "Delta n | +/-30% at >=99%",
  "delta_p20_80"           = "Delta n | +/-20% at >=80%",
  "delta_p20_95"           = "Delta n | +/-20% at >=95%",
  "delta_p20_99"           = "Delta n | +/-20% at >=99%",
  "delta_p10_95"           = "Delta n | +/-10% at >=95%",

  # ---- TS3 burden columns ----
  "total_items_both_forms" = "Total items (both forms)",
  "assumed_min_per_item"   = "Assumed min per item",
  "est_assess_time_min"    = "Est. assess. time (min)",
  "n_pow80"                = "Min n | Power >=80%",
  "n_pow95"                = "Min n | Power >=95%",
  "n_p30_95"               = "Min n | +/-30% at >=95%",
  "n_p20_95"               = "Min n | +/-20% at >=95%",
  "n_p10_95"               = "Min n | +/-10% at >=95%"
)

apply_labels <- function(nm) {
  ifelse(nm %in% names(COL_LABELS), COL_LABELS[nm], nm)
}

# =============================================================================
# COLOR SCHEME  (display only -- no data changed)
#
#   ONE flat color per metric FAMILY in the header row.
#   Body cells are neutral only (uniform zebra stripe -- see ROW_TINT below).
#
#   Family         Header color   Hue
#   ----------     ------------   ----
#   Identity/k     #4B5563        dark neutral grey
#   Power          #2B7BC8        blue
#   +/-30%         #2E8A47        green
#   +/-20%         #C47A1E        orange/amber
#   +/-10%         #8E3554        red/rose
#
#   A single color per family makes family membership immediately readable.
#   White header text is clearly legible on all five shades.
# =============================================================================

# Named vector: raw CSV column name -> header fill hex color
HDR_FILL <- c(
  # identity
  "k"                      = "#4B5563",
  "k_from"                 = "#4B5563",
  "k_to"                   = "#4B5563",
  "total_items_both_forms" = "#4B5563",
  "assumed_min_per_item"   = "#4B5563",
  "est_assess_time_min"    = "#4B5563",

  # power -- one flat blue for all 5 threshold columns
  "pow_50"                 = "#2B7BC8",
  "pow_80"                 = "#2B7BC8",
  "pow_95"                 = "#2B7BC8",
  "pow_99"                 = "#2B7BC8",
  "pow_100"                = "#2B7BC8",

  # +/-30% -- one flat green for all 5 threshold columns
  "p30_50"                 = "#2E8A47",
  "p30_80"                 = "#2E8A47",
  "p30_95"                 = "#2E8A47",
  "p30_99"                 = "#2E8A47",
  "p30_100"                = "#2E8A47",

  # +/-20% -- one flat orange/amber for all 5 threshold columns
  "p20_50"                 = "#C47A1E",
  "p20_80"                 = "#C47A1E",
  "p20_95"                 = "#C47A1E",
  "p20_99"                 = "#C47A1E",
  "p20_100"                = "#C47A1E",

  # +/-10% -- one flat red/rose for all 5 threshold columns
  "p10_50"                 = "#8E3554",
  "p10_80"                 = "#8E3554",
  "p10_95"                 = "#8E3554",
  "p10_99"                 = "#8E3554",
  "p10_100"                = "#8E3554",

  # T2 delta cols -- same family color as their criterion
  "delta_pow_80"           = "#2B7BC8",
  "delta_pow_95"           = "#2B7BC8",
  "delta_pow_99"           = "#2B7BC8",
  "delta_p30_80"           = "#2E8A47",
  "delta_p30_95"           = "#2E8A47",
  "delta_p30_99"           = "#2E8A47",
  "delta_p20_80"           = "#C47A1E",
  "delta_p20_95"           = "#C47A1E",
  "delta_p20_99"           = "#C47A1E",
  "delta_p10_95"           = "#8E3554",

  # TS3 n_ cols -- same family color as their criterion
  "n_pow80"                = "#2B7BC8",
  "n_pow95"                = "#2B7BC8",
  "n_p30_95"               = "#2E8A47",
  "n_p20_95"               = "#C47A1E",
  "n_p10_95"               = "#8E3554"
)

# Named vector: raw CSV column name -> alternating-row tint (zebra stripe only)
# ALL columns map to the same neutral grey.
# Odd body rows: uniform #F5F6F7; even body rows: white.
# Body shading: NONE -- all body cells plain white.
# Color appears only in the header row (HDR_FILL).
ZEBRA_ODD  <- "white"
ZEBRA_EVEN <- "white"

# =============================================================================
# HELPERS
# =============================================================================

fmt_col <- function(col) {
  if (!is.numeric(col)) return(as.character(col))
  if (all(col == floor(col), na.rm = TRUE)) {
    formatC(col, format = "d", big.mark = ",")
  } else {
    formatC(col, format = "f", digits = 1)
  }
}

fmt_df <- function(df) {
  as.data.frame(lapply(df, fmt_col), stringsAsFactors = FALSE, check.names = FALSE)
}

# Build a styled tableGrob.
#   Header fill: looked up per raw column name from HDR_FILL (family colors).
#   Body fill:   row-parity ONLY -- odd rows ZEBRA_ODD, even rows ZEBRA_EVEN.
#   No column-based body coloring of any kind.
make_tgrob <- function(df, base_size = 9, pad_h = 5, pad_v = 3) {
  orig_names <- names(df)
  disp       <- fmt_df(df)
  nr         <- nrow(disp)
  nc         <- ncol(disp)

  names(disp) <- apply_labels(orig_names)

  # Per-column header fills (fallback to dark grey)
  hdr_fills <- ifelse(orig_names %in% names(HDR_FILL),
                      HDR_FILL[orig_names], "#4B5563")

  # Body fill vector (row-major: row1_col1..nc, row2_col1..nc, ...)
  # Pure row-parity zebra: odd = ZEBRA_ODD, even = ZEBRA_EVEN.
  # Column identity plays NO role here.
  body_fills <- unlist(lapply(seq_len(nr), function(i) {
    rep(if (i %% 2 == 1) ZEBRA_ODD else ZEBRA_EVEN, nc)
  }))

  mytheme <- ttheme_minimal(
    base_size = base_size,
    padding   = unit(c(pad_h, pad_v), "mm"),
    core = list(
      bg_params = list(fill = body_fills, col = "#D1D5DB", lwd = 0.3),
      fg_params = list(col  = "#111111",  fontsize = base_size,
                       hjust = 0.5, x = 0.5)
    ),
    colhead = list(
      bg_params = list(fill = hdr_fills,  col = "#888888", lwd = 0.35),
      fg_params = list(col  = "white",    fontsize = base_size,
                       fontface = "bold", hjust = 0.5, x = 0.5)
    )
  )

  tableGrob(disp, rows = NULL, theme = mytheme)
}

# Render table ONLY (no title, no caption) to PDF + PNG.
# Canvas dimensions are measured from the grob's natural size.
save_timg <- function(df, stem, base_size = 9, pad_h = 5, pad_v = 3,
                      extra_w = 0.2, extra_h = 0.15) {
  tg <- make_tgrob(df, base_size = base_size, pad_h = pad_h, pad_v = pad_v)

  tmp <- tempfile(fileext = ".pdf")
  on.exit(unlink(tmp), add = TRUE)
  pdf(tmp, width = 60, height = 60, onefile = FALSE)
  nat_w <- as.numeric(convertWidth( sum(tg$widths),  "in", valueOnly = TRUE))
  nat_h <- as.numeric(convertHeight(sum(tg$heights), "in", valueOnly = TRUE))
  invisible(dev.off())

  w <- nat_w + extra_w
  h <- nat_h + extra_h

  pdf(file.path(OUT_DIR, paste0(stem, ".pdf")),
      width = w, height = h, onefile = FALSE)
  grid.newpage()
  grid.draw(tg)
  invisible(dev.off())

  png(file.path(OUT_DIR, paste0(stem, ".png")),
      width = w, height = h, units = "in", res = 200)
  grid.newpage()
  grid.draw(tg)
  invisible(dev.off())

  cat(sprintf("  -> %-36s  [%.2f in x %.2f in]\n",
              paste0(stem, ".{pdf,png}"), w, h))
  invisible(list(w = w, h = h))
}

# =============================================================================
# LOAD TABLES  (raw CSV data -- values never modified)
# =============================================================================

t1  <- read.csv(file.path(TBL_MAIN, "T1_core_planning.csv"),         check.names = FALSE)
t2  <- read.csv(file.path(TBL_MAIN, "T2_transitions.csv"),            check.names = FALSE)
ts2 <- read.csv(file.path(TBL_SUPP, "TS2_full_criterion_matrix.csv"), check.names = FALSE)
ts3 <- read.csv(file.path(TBL_SUPP, "TS3_burden_time.csv"),           check.names = FALSE)

# =============================================================================
# DISPLAY-ONLY COLUMN REORDERING  (no CSV values or row order changed)
#
#   T2: criterion columns are reordered from easiest/most-permissive planning
#   target (left) to hardest/most-demanding (right).
#
#   Logic: Power family first (lowest precision demand), then +/-30%, +/-20%,
#   +/-10% (increasing precision demand).  Within each family the >=80%
#   threshold column precedes >=95% (less strict before more strict).
#   Left-to-right reads as escalating planning ambition, mirroring the paper.
# =============================================================================

T2_COL_ORDER <- c(
  "k_from", "k_to",
  "delta_pow_80", "delta_pow_95",
  "delta_p30_80", "delta_p30_95",
  "delta_p20_80", "delta_p20_95",
  "delta_p10_95"
)
t2_disp <- t2[, T2_COL_ORDER[T2_COL_ORDER %in% names(t2)], drop = FALSE]

# =============================================================================
# FAMILY-GROUPED TS2 SUBSETS
#
#   Each panel shows k + the 5 threshold-level columns for one criterion family.
#   A 6-column panel is much easier to read than the 21-column full matrix when
#   exploring a single family.  The full matrix remains the required artifact.
# =============================================================================

ts2_sel <- function(prefix) {
  cols <- c("k", paste0(prefix, c("_50", "_80", "_95", "_99", "_100")))
  ts2[, cols[cols %in% names(ts2)], drop = FALSE]
}

ts2_power <- ts2_sel("pow")
ts2_p30   <- ts2_sel("p30")
ts2_p20   <- ts2_sel("p20")
ts2_p10   <- ts2_sel("p10")

# =============================================================================
# RENDER TABLE IMAGES
# =============================================================================

cat("\nBuilding table images ...\n")

# T1 -- Core planning thresholds  (10 rows x 9 cols)
save_timg(t1,        stem = "T1_core_planning",         base_size = 9, pad_h = 6, pad_v = 3)

# T2 -- Adjacent-k transitions, cols reordered easy->hard  (9 rows x 9 cols)
save_timg(t2_disp,   stem = "T2_transitions",            base_size = 9, pad_h = 6, pad_v = 3)

# TS2 full -- Complete 20-criterion matrix  (10 rows x 21 cols)  MANDATORY
save_timg(ts2,       stem = "TS2_full_criterion_matrix", base_size = 7, pad_h = 3, pad_v = 2)

# TS2 family panels  (10 rows x 6 cols each -- k + 5 thresholds per family)
save_timg(ts2_power, stem = "TS2_family_power",          base_size = 9, pad_h = 6, pad_v = 3)
save_timg(ts2_p30,   stem = "TS2_family_p30",            base_size = 9, pad_h = 6, pad_v = 3)
save_timg(ts2_p20,   stem = "TS2_family_p20",            base_size = 9, pad_h = 6, pad_v = 3)
save_timg(ts2_p10,   stem = "TS2_family_p10",            base_size = 9, pad_h = 6, pad_v = 3)

# TS3 -- Assessment burden / time  (10 rows x 9 cols)
save_timg(ts3,       stem = "TS3_burden_time",           base_size = 9, pad_h = 6, pad_v = 3)

# =============================================================================
# VERIFICATION: confirm in-memory values match authoritative spot-checks
# =============================================================================

cat("\nVerifying rendered values against CSV source ...\n")

all_ok <- TRUE
chk <- function(label, got, exp) {
  ok <- as.integer(got) == as.integer(exp)
  if (!ok) all_ok <<- FALSE
  cat(sprintf("  %-52s  exp=%6s  got=%6s  %s\n",
              label, exp, got, ifelse(ok, "PASS", "FAIL")))
}

# T1
chk("T1   k=5   pow_95",                 t1[t1$k ==  5, "pow_95"],  258)
chk("T1   k=10  pow_95",                 t1[t1$k == 10, "pow_95"],  117)
chk("T1   k=40  p20_95",                 t1[t1$k == 40, "p20_95"],  216)
chk("T1   k=50  p30_95",                 t1[t1$k == 50, "p30_95"],   76)

# T2 -- checks on raw t2 (column reorder is display-only)
chk("T2   k_from=5   delta_pow_95",      t2[t2$k_from ==  5, "delta_pow_95"],  141)
chk("T2   k_from=10  delta_p20_95",      t2[t2$k_from == 10, "delta_p20_95"],  370)
chk("T2   k_from=40  delta_p20_95",      t2[t2$k_from == 40, "delta_p20_95"],   15)
chk("T2   k_from=45  delta_p10_95",      t2[t2$k_from == 45, "delta_p10_95"],   85)

# T2 display object -- values must survive column reorder
chk("T2d  k_from=5   delta_pow_95",      t2_disp[t2_disp$k_from ==  5, "delta_pow_95"],  141)
chk("T2d  k_from=45  delta_p10_95",      t2_disp[t2_disp$k_from == 45, "delta_p10_95"],   85)

# TS2 raw CSV
chk("TS2  k=5   p10_100",                ts2[ts2$k ==  5, "p10_100"], 30000)
chk("TS2  k=10  p30_95",                 ts2[ts2$k == 10, "p30_95"],    382)
chk("TS2  k=40  pow_95",                 ts2[ts2$k == 40, "pow_95"],     31)
chk("TS2  k=50  p20_95",                 ts2[ts2$k == 50, "p20_95"],    177)

# TS2 family subsets -- values must survive subset extraction
chk("TS2_power  k=5   pow_95",           ts2_power[ts2_power$k ==  5, "pow_95"],     258)
chk("TS2_p30    k=10  p30_95",           ts2_p30  [ts2_p30$k   == 10, "p30_95"],     382)
chk("TS2_p20    k=40  p20_95",           ts2_p20  [ts2_p20$k   == 40, "p20_95"],     216)
chk("TS2_p10    k=5   p10_100",          ts2_p10  [ts2_p10$k   ==  5, "p10_100"], 30000)

# TS3
chk("TS3  k=5   n_p10_95",              ts3[ts3$k ==  5, "n_p10_95"],            7000)
chk("TS3  k=5   est_assess_time_min",   ts3[ts3$k ==  5, "est_assess_time_min"],   20)
chk("TS3  k=50  n_p10_95",              ts3[ts3$k == 50, "n_p10_95"],             700)
chk("TS3  k=50  est_assess_time_min",   ts3[ts3$k == 50, "est_assess_time_min"],  200)

cat(sprintf("\n==> Table image verification: %s\n",
            ifelse(all_ok, "ALL PASS", "SOME FAIL")))

if (FALSE) { # ---- legacy duplicate code: disabled ----

COL_LABELS <- c(
  # ---- identity ----
  "k"                      = "Items per form (k)",
  "k_from"                 = "k (from)",
  "k_to"                   = "k (to)",

  # ---- power criteria ----
  "pow_50"                 = "Power >=50%",
  "pow_80"                 = "Power >=80%",
  "pow_95"                 = "Power >=95%",
  "pow_99"                 = "Power >=99%",
  "pow_100"                = "Power =100%",

  # ---- +/-30% precision criteria ----
  "p30_50"                 = "+/-30% in >=50%",
  "p30_80"                 = "+/-30% in >=80%",
  "p30_95"                 = "+/-30% in >=95%",
  "p30_99"                 = "+/-30% in >=99%",
  "p30_100"                = "+/-30% in 100%",

  # ---- +/-20% precision criteria ----
  "p20_50"                 = "+/-20% in >=50%",
  "p20_80"                 = "+/-20% in >=80%",
  "p20_95"                 = "+/-20% in >=95%",
  "p20_99"                 = "+/-20% in >=99%",
  "p20_100"                = "+/-20% in 100%",

  # ---- +/-10% precision criteria ----
  "p10_50"                 = "+/-10% in >=50%",
  "p10_80"                 = "+/-10% in >=80%",
  "p10_95"                 = "+/-10% in >=95%",
  "p10_99"                 = "+/-10% in >=99%",
  "p10_100"                = "+/-10% in 100%",

  # ---- T2 transition delta columns ----
  "delta_pow_80"           = "Delta n | Power >=80%",
  "delta_pow_95"           = "Delta n | Power >=95%",
  "delta_pow_99"           = "Delta n | Power >=99%",
  "delta_p30_80"           = "Delta n | +/-30% at >=80%",
  "delta_p30_95"           = "Delta n | +/-30% at >=95%",
  "delta_p30_99"           = "Delta n | +/-30% at >=99%",
  "delta_p20_80"           = "Delta n | +/-20% at >=80%",
  "delta_p20_95"           = "Delta n | +/-20% at >=95%",
  "delta_p20_99"           = "Delta n | +/-20% at >=99%",
  "delta_p10_95"           = "Delta n | +/-10% at >=95%",

  # ---- TS3 burden columns ----
  "total_items_both_forms" = "Total items (both forms)",
  "assumed_min_per_item"   = "Assumed min per item",
  "est_assess_time_min"    = "Est. assess. time (min)",
  "n_pow80"                = "Min n | Power >=80%",
  "n_pow95"                = "Min n | Power >=95%",
  "n_p30_95"               = "Min n | +/-30% at >=95%",
  "n_p20_95"               = "Min n | +/-20% at >=95%",
  "n_p10_95"               = "Min n | +/-10% at >=95%"
)

# Apply display labels; fall back to raw column name for anything not in map.
apply_labels <- function(nm) {
  ifelse(nm %in% names(COL_LABELS), COL_LABELS[nm], nm)
}

# =============================================================================
# CRITERION-FAMILY COLORS  (display only)
#
#   Columns are visually grouped by criterion family using distinct header
#   fill colors and matching light alternating-row tints.  This makes the
#   table scannable when all 20+ columns are present.
#
#   Family detection uses grepl() on the raw CSV column name:
#     identity cols  ->  slate  #374151
#     pow*           ->  navy   #1E3A5F
#     p30* / n_p30*  ->  green  #1A5438
#     p20* / n_p20*  ->  amber  #6B3300
#     p10* / n_p10*  ->  rose   #5C1A2E
# =============================================================================

.IDENTITY_COLS <- c(
  "k", "k_from", "k_to",
  "total_items_both_forms", "assumed_min_per_item", "est_assess_time_min"
)

col_hdr_fill <- function(raw_names) {
  sapply(raw_names, function(n) {
    if      (n %in% .IDENTITY_COLS)  "#374151"   # slate   -- context cols
    else if (grepl("pow", n))         "#1E3A5F"   # navy    -- power
    else if (grepl("p30", n))         "#1A5438"   # green   -- +/-30%
    else if (grepl("p20", n))         "#6B3300"   # amber   -- +/-20%
    else if (grepl("p10", n))         "#5C1A2E"   # rose    -- +/-10%
    else                              "#374151"   # fallback slate
  }, USE.NAMES = FALSE)
}

col_row_tint <- function(raw_names) {
  sapply(raw_names, function(n) {
    if      (n %in% .IDENTITY_COLS)  "#F3F4F6"   # pale grey
    else if (grepl("pow", n))         "#EBF1F9"   # pale blue
    else if (grepl("p30", n))         "#EBF5EE"   # pale green
    else if (grepl("p20", n))         "#FDF3E7"   # pale amber
    else if (grepl("p10", n))         "#FAE9EF"   # pale rose
    else                              "#F3F4F6"
  }, USE.NAMES = FALSE)
}

# =============================================================================
# HELPERS
# =============================================================================

fmt_col <- function(col) {
  if (!is.numeric(col)) return(as.character(col))
  if (all(col == floor(col), na.rm = TRUE)) {
    formatC(col, format = "d", big.mark = ",")
  } else {
    formatC(col, format = "f", digits = 1)
  }
}

fmt_df <- function(df) {
  as.data.frame(lapply(df, fmt_col), stringsAsFactors = FALSE, check.names = FALSE)
}

# Build a styled tableGrob.
#   Each criterion family gets a distinct header color + matching row tint.
#   Alternating rows: odd = family tint; even = white.
make_tgrob <- function(df, base_size = 9, pad_h = 5, pad_v = 3) {
  orig_names <- names(df)
  disp       <- fmt_df(df)
  nr         <- nrow(disp)
  nc         <- ncol(disp)

  names(disp) <- apply_labels(orig_names)   # display labels only

  hdr_fills <- col_hdr_fill(orig_names)     # nc-length vector
  tints     <- col_row_tint(orig_names)     # nc-length vector of light tints

  # Row fills: odd rows = family tint per column; even rows = plain white
  body_fills <- unlist(lapply(seq_len(nr), function(i) {
    if (i %% 2 == 1) tints else rep("white", nc)
  }))

  mytheme <- ttheme_minimal(
    base_size = base_size,
    padding   = unit(c(pad_h, pad_v), "mm"),
    core = list(
      bg_params = list(fill = body_fills, col = "#D1D5DB", lwd = 0.3),
      fg_params = list(col  = "#111111",  fontsize = base_size,
                       hjust = 0.5, x = 0.5)
    ),
    colhead = list(
      bg_params = list(fill = hdr_fills,  col = "#555555", lwd = 0.35),
      fg_params = list(col  = "white",    fontsize = base_size,
                       fontface = "bold", hjust = 0.5, x = 0.5)
    )
  )

  tableGrob(disp, rows = NULL, theme = mytheme)
}

# Render table ONLY (no title, no caption) to PDF + PNG.
# Canvas is auto-sized to match the grob's natural dimensions.
save_timg <- function(df, stem, base_size = 9, pad_h = 5, pad_v = 3,
                      extra_w = 0.2, extra_h = 0.15) {
  tg <- make_tgrob(df, base_size = base_size, pad_h = pad_h, pad_v = pad_v)

  # Measure natural grob dimensions using a temporary scratch device.
  tmp <- tempfile(fileext = ".pdf")
  on.exit(unlink(tmp), add = TRUE)
  pdf(tmp, width = 60, height = 60, onefile = FALSE)
  nat_w <- as.numeric(convertWidth( sum(tg$widths),  "in", valueOnly = TRUE))
  nat_h <- as.numeric(convertHeight(sum(tg$heights), "in", valueOnly = TRUE))
  invisible(dev.off())

  w <- nat_w + extra_w
  h <- nat_h + extra_h

  # PDF (vector, scalable)
  pdf(file.path(OUT_DIR, paste0(stem, ".pdf")),
      width = w, height = h, onefile = FALSE)
  grid.newpage()
  grid.draw(tg)
  invisible(dev.off())

  # PNG at 200 dpi
  png(file.path(OUT_DIR, paste0(stem, ".png")),
      width = w, height = h, units = "in", res = 200)
  grid.newpage()
  grid.draw(tg)
  invisible(dev.off())

  cat(sprintf("  -> %-36s  [%.2f in x %.2f in]\n",
              paste0(stem, ".{pdf,png}"), w, h))
  invisible(list(w = w, h = h))
}

# =============================================================================
# LOAD TABLES  (raw CSV data -- never modified)
# =============================================================================

t1  <- read.csv(file.path(TBL_MAIN, "T1_core_planning.csv"),         check.names = FALSE)
t2  <- read.csv(file.path(TBL_MAIN, "T2_transitions.csv"),            check.names = FALSE)
ts2 <- read.csv(file.path(TBL_SUPP, "TS2_full_criterion_matrix.csv"), check.names = FALSE)
ts3 <- read.csv(file.path(TBL_SUPP, "TS3_burden_time.csv"),           check.names = FALSE)

# =============================================================================
# RENDER TABLE IMAGES
# =============================================================================

cat("\nBuilding table images ...\n")

# ---------------------------------------------------------------------------
# T1 -- Core planning thresholds  (10 rows x 9 cols)
#   k [slate] | pow_50..pow_100 [navy x5] | p30_95 [green] |
#   p20_95 [amber] | p10_95 [rose]
# ---------------------------------------------------------------------------
save_timg(t1, stem = "T1_core_planning", base_size = 9, pad_h = 6, pad_v = 3)

# ---------------------------------------------------------------------------
# T2 -- Adjacent-k transitions  (9 rows x 9 cols)
#   k_from/k_to [slate x2] | delta_pow x2 [navy] | delta_p30 x2 [green] |
#   delta_p20 x2 [amber] | delta_p10 [rose]
# ---------------------------------------------------------------------------
save_timg(t2, stem = "T2_transitions", base_size = 9, pad_h = 6, pad_v = 3)

# ---------------------------------------------------------------------------
# TS2 -- Full 20-criterion matrix  (10 rows x 21 cols)
#   MANDATORY: all 21 columns in one artifact, no splitting.
#   Color grouping by family makes 20 criteria easy to scan.
#   Small base_size + tight padding keeps the canvas compact.
# ---------------------------------------------------------------------------
save_timg(ts2, stem = "TS2_full_criterion_matrix",
          base_size = 7, pad_h = 3, pad_v = 2.5)

# TS2_zoom -- practical subset for on-screen reading (9 cols)
#   k + the 8 practical planning criteria not already covered by T1
ts2_zoom_cols  <- c("k", "pow_80", "pow_95", "p30_80", "p30_95",
                    "p20_80", "p20_95", "p10_95", "p10_100")
ts2_zoom_avail <- ts2_zoom_cols[ts2_zoom_cols %in% names(ts2)]
ts2_zoom       <- ts2[, ts2_zoom_avail, drop = FALSE]
save_timg(ts2_zoom, stem = "TS2_zoom", base_size = 9, pad_h = 6, pad_v = 3)

# ---------------------------------------------------------------------------
# TS3 -- Assessment burden / time  (10 rows x 9 cols)
#   k + 3 context cols [slate] | n_pow80/n_pow95 [navy] |
#   n_p30_95 [green] | n_p20_95 [amber] | n_p10_95 [rose]
# ---------------------------------------------------------------------------
save_timg(ts3, stem = "TS3_burden_time", base_size = 9, pad_h = 6, pad_v = 3)

# =============================================================================
# VERIFICATION: confirm in-memory values match authoritative spot-checks
# =============================================================================

cat("\nVerifying rendered values against CSV source ...\n")

all_ok <- TRUE
chk <- function(label, got, exp) {
  ok <- as.integer(got) == as.integer(exp)
  if (!ok) all_ok <<- FALSE
  cat(sprintf("  %-44s  exp=%6s  got=%6s  %s\n",
              label, exp, got, ifelse(ok, "PASS", "FAIL")))
}

# T1
chk("T1  k=5   pow_95",  t1[t1$k ==  5, "pow_95"],  258)
chk("T1  k=10  pow_95",  t1[t1$k == 10, "pow_95"],  117)
chk("T1  k=40  p20_95",  t1[t1$k == 40, "p20_95"],  216)
chk("T1  k=50  p30_95",  t1[t1$k == 50, "p30_95"],   76)

# T2 (delta values)
chk("T2  k_from=5   delta_pow_95",  t2[t2$k_from ==  5, "delta_pow_95"],  141)
chk("T2  k_from=10  delta_p20_95",  t2[t2$k_from == 10, "delta_p20_95"],  370)
chk("T2  k_from=40  delta_p20_95",  t2[t2$k_from == 40, "delta_p20_95"],   15)
chk("T2  k_from=45  delta_p10_95",  t2[t2$k_from == 45, "delta_p10_95"],   85)

# TS2 spot-checks (raw data object -- not zoom subset)
chk("TS2 k=5   p10_100",  ts2[ts2$k ==  5, "p10_100"], 30000)
chk("TS2 k=10  p30_95",   ts2[ts2$k == 10, "p30_95"],    382)
chk("TS2 k=40  pow_95",   ts2[ts2$k == 40, "pow_95"],     31)
chk("TS2 k=50  p20_95",   ts2[ts2$k == 50, "p20_95"],    177)

# TS3 spot-checks
chk("TS3 k=5   n_p10_95",             ts3[ts3$k ==  5, "n_p10_95"],            7000)
chk("TS3 k=5   est_assess_time_min",  ts3[ts3$k ==  5, "est_assess_time_min"],   20)
chk("TS3 k=50  n_p10_95",             ts3[ts3$k == 50, "n_p10_95"],             700)
chk("TS3 k=50  est_assess_time_min",  ts3[ts3$k == 50, "est_assess_time_min"],  200)

cat(sprintf("\n==> Table image verification: %s\n",
            ifelse(all_ok, "ALL PASS", "SOME FAIL")))

} # end if(FALSE) --- legacy duplicate section disabled
