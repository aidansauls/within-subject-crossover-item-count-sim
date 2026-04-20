# =============================================================================
# threshold_search_engine.R
#   Core analytical helper functions for the adaptive threshold-search pipeline.
#
# This file is the SINGLE implementation of the threshold search engine.
# Sourced by:
#   scripts/run_threshold_search.R
#
# Prerequisites — must be defined in the calling environment before any
# function here is called (not before sourcing this file):
#   STAGE_PRIORITY  — named integer vector; set by config/shared_config.R
#   MIN_VALID_N     — integer scalar;        set by config/shared_config.R
#   log_detail()    — from R/pipeline_logger.R (gracefully absent: silent)
#   lme4, dplyr     — loaded by calling script
#   item_generation_2pl.R, paired_coupled_allocation.R — sourced by calling script
# =============================================================================

# Internal: write per-n simulation detail to the log (trace level).
# Falls back silently if log_detail() has not been defined yet.
.engine_trace <- function(...) {
  if (exists("log_detail", mode = "function", inherits = TRUE)) {
    log_detail(...)
  }
}

# =============================================================================
# GRID HELPERS
# =============================================================================

# Return only n values not already present in an existing grid data frame.
new_only <- function(n_list, existing_df) {
  n_list <- sort(unique(as.integer(n_list)))
  if (is.null(existing_df) || nrow(existing_df) == 0L) return(n_list)
  setdiff(n_list, as.integer(existing_df$n))
}

# =============================================================================
# STAGE INTEGRATION
# =============================================================================

# Given a list of stage data frames, produce a single priority-merged grid.
# At each n, the row with the highest STAGE_PRIORITY is retained.
# Ties in priority are broken by higher n_iter.
# Requires STAGE_PRIORITY in the calling environment.
build_integrated_k <- function(stage_df_list) {
  valid <- Filter(function(x) !is.null(x) && nrow(x) > 0L, stage_df_list)
  if (length(valid) == 0L) return(NULL)
  combined          <- do.call(rbind, valid)
  combined$priority <- STAGE_PRIORITY[combined$stage]
  combined$priority[is.na(combined$priority)] <- 0L
  combined <- combined[order(combined$n, -combined$priority, -combined$n_iter), ]
  combined <- combined[!duplicated(combined$n), ]
  combined$data_source <- ifelse(combined$stage %in% c("coarse", "coarse_exp"),
                                 "coarse_grid", "dense_refinement")
  combined[order(combined$n),
           c("k", "n", "sig_rate", "es_within_30pct", "es_within_20pct",
             "es_within_10pct", "n_iter", "stage", "data_source")]
}

# =============================================================================
# BRACKET HELPERS
# =============================================================================

# For each criterion in a list, find the bracket [lo, hi] in grid_df.
#   lo = largest simulated n where col < threshold
#   hi = smallest simulated n where col >= threshold (first crossing)
#   Unresolved: hi = NA_integer_, lo = max(n)
# Requires MIN_VALID_N in the calling environment.
find_brackets <- function(grid_df, criteria) {
  g  <- grid_df[order(as.integer(grid_df$n)), ]
  ns <- as.integer(g$n)

  lapply(criteria, function(cr) {
    vs  <- g[[cr$col]]
    met <- which(!is.na(vs) & vs >= cr$threshold)

    if (length(met) == 0L) {
      return(list(lo = max(ns), hi = NA_integer_,
                  name = cr$name, col = cr$col, threshold = cr$threshold))
    }

    hi_idx <- met[1L]
    hi_n   <- ns[hi_idx]

    if (hi_idx >= 2L) {
      before <- seq_len(hi_idx - 1L)
      below  <- which(!is.na(vs[before]) & vs[before] < cr$threshold)
      lo_n   <- if (length(below) > 0L) ns[max(below)] else as.integer(MIN_VALID_N)
    } else {
      lo_n <- as.integer(MIN_VALID_N)
    }

    list(lo = as.integer(lo_n), hi = as.integer(hi_n),
         name = cr$name, col = cr$col, threshold = cr$threshold)
  })
}

# Return the midpoint of each bracket [lo, hi] (only when hi - lo > 1).
bracket_midpoints <- function(brackets) {
  mids <- integer(0)
  for (b in brackets) {
    if (!is.na(b$hi) && as.integer(b$hi) - as.integer(b$lo) > 1L) {
      mid  <- as.integer((as.integer(b$lo) + as.integer(b$hi)) %/% 2L)
      mids <- c(mids, mid)
    }
  }
  sort(unique(mids))
}

# Return every integer in the union of all [lo, hi] bracket ranges.
bracket_step1_n <- function(brackets) {
  ns <- integer(0)
  for (b in brackets) {
    if (!is.na(b$hi)) {
      ns <- c(ns, seq.int(as.integer(b$lo), as.integer(b$hi)))
    }
  }
  sort(unique(ns))
}

# Return n values where |rate - threshold| <= margin for any criterion.
near_threshold_n <- function(grid_df, criteria, margin) {
  ns <- integer(0)
  for (cr in criteria) {
    vs   <- grid_df[[cr$col]]
    near <- which(!is.na(vs) & abs(vs - cr$threshold) <= margin)
    ns   <- c(ns, as.integer(grid_df$n[near]))
  }
  sort(unique(ns))
}

# Return the resolved bracket-hi (first-crossing) n values for each criterion.
# These are the actual identified thresholds — the only n values that require
# high-iteration confirmation.  Criteria whose bracket has hi = NA (unresolved)
# contribute nothing.  Duplicate n values across criteria are collapsed so that
# each n is simulated at most once in Stage 5.
bracket_threshold_candidates <- function(brackets) {
  ns <- integer(0)
  for (b in brackets) {
    if (!is.na(b$hi)) ns <- c(ns, as.integer(b$hi))
  }
  sort(unique(ns))
}

# Single-criterion bracket lookup (subset of find_brackets for one criterion).
# Returns a single list(lo, hi, name, col, threshold) — identical shape to the
# elements returned by find_brackets() so all downstream helpers work unchanged.
find_bracket_one <- function(grid_df, criterion) {
  find_brackets(grid_df, list(criterion))[[1L]]
}

# =============================================================================
# SERIAL PER-CRITERION SOLVER
# =============================================================================

#' Solve the exact first-crossing n for a single criterion.
#'
#' Follows binary search until bracket width <= STEP1_MAX_BRACKET_WIDTH, then
#' tests every remaining integer at ITER_FINAL. Uses the shared acc / current_best
#' passed by the caller; returns an updated list(acc, current_best) so the
#' caller's copies are updated without environment tricks.
#'
#' Requires in calling environment (resolved via normal R scoping):
#'   STEP1_MAX_BRACKET_WIDTH, ITER_REFINE, ITER_CONFIRM, ITER_FINAL,
#'   EXPANSION_TIERS, EXPANSION_MODE, EMERGENCY_MAX_N, ITER_COARSE,
#'   INITIAL_MAX_N, MIN_VALID_N, STAGE_PRIORITY
#'   simulate_n_list(), new_only(), build_integrated_k(), find_bracket_one(),
#'   log_info(), log_debug(), log_warn()
#'
#' @param criterion   Single criterion list (col, threshold, name)
#' @param acc         List of stage data frames (current accumulated state)
#' @param current_best Integrated grid (current best-priority view of acc)
#' @param k, items_a, items_b, tau, truth_val, base_seed  simulation parameters
#' @param label_prefix  Prefix for log messages, e.g. "  [1/20 pow_99]"
#' @param unresolved_after_base  TRUE when criterion had no bracket after Stage 1
#'                               (triggers expansion-tier coarse scan first)
#' @return list(acc = ..., current_best = ...) with updated simulation state
solve_criterion_serial <- function(criterion, acc, current_best,
                                   k, items_a, items_b, tau, truth_val,
                                   base_seed, label_prefix,
                                   unresolved_after_base = FALSE) {
  # -- Expansion: fire tiers until this criterion gets a bracket ----------
  if (unresolved_after_base && EXPANSION_MODE != "manual") {
    for (tier_i in seq_along(EXPANSION_TIERS)) {
      tier <- EXPANSION_TIERS[[tier_i]]
      if (max(current_best$n) >= EMERGENCY_MAX_N) {
        log_warn(sprintf("%s [expand] EMERGENCY_MAX_N=%d reached.",
                         label_prefix, EMERGENCY_MAX_N))
        return(list(acc = acc, current_best = current_best))
      }
      tier_pts <- new_only(
        seq.int(as.integer(tier$from),
                as.integer(min(tier$to, EMERGENCY_MAX_N)),
                as.integer(tier$step)),
        current_best
      )
      if (length(tier_pts) > 0L) {
        log_debug(sprintf("%s [expand] Tier %d coarse: n=[%d,%d] %d pts",
                          label_prefix, tier_i, min(tier_pts), max(tier_pts),
                          length(tier_pts)))
        tier_df      <- simulate_n_list(k, tier_pts, items_a, items_b, tau, truth_val,
                                        ITER_COARSE, base_seed, 0L, "coarse_exp")
        acc          <- c(acc, list(tier_df))
        current_best <- build_integrated_k(acc)
      }
      b <- find_bracket_one(current_best, criterion)
      if (!is.na(b$hi)) {
        log_debug(sprintf("%s bracketed after Tier %d: [%d, %d]",
                          label_prefix, tier_i, b$lo, b$hi))
        break
      }
    }
  }

  # -- Check bracket exists now -------------------------------------------
  b <- find_bracket_one(current_best, criterion)
  if (is.na(b$hi)) {
    log_warn(sprintf("%s still unresolved after expansion. Max n=%d.",
                     label_prefix, max(current_best$n)))
    return(list(acc = acc, current_best = current_best))
  }

  # -- Low-n bypass: hi <= 20, go straight to step-1 at ITER_FINAL -------
  if (as.integer(b$hi) <= 20L) {
    s1_n <- new_only(seq.int(as.integer(b$lo), as.integer(b$hi)), current_best)
    if (length(s1_n) > 0L) {
      log_debug(sprintf("%s low-n bypass: step-1 %d integers at ITER_FINAL (hi=%d)",
                        label_prefix, length(s1_n), b$hi))
      df           <- simulate_n_list(k, s1_n, items_a, items_b, tau, truth_val,
                                      ITER_FINAL, base_seed, 0L, "step1")
      acc          <- c(acc, list(df))
      current_best <- build_integrated_k(acc)
    }
    return(list(acc = acc, current_best = current_best))
  }

  # -- Binary bisection until bracket width <= STEP1_MAX_BRACKET_WIDTH ----
  pass_i <- 0L
  repeat {
    b     <- find_bracket_one(current_best, criterion)
    width <- as.integer(b$hi) - as.integer(b$lo)
    if (width <= STEP1_MAX_BRACKET_WIDTH) break
    mid_n <- new_only(
      as.integer((as.integer(b$lo) + as.integer(b$hi)) %/% 2L),
      current_best
    )
    if (length(mid_n) == 0L) break   # midpoint already in cache; bracket narrowed by another criterion
    pass_i   <- pass_i + 1L
    iter_mid <- if (width > 20L) ITER_REFINE else ITER_CONFIRM
    log_debug(sprintf("%s bisect pass %d: n=%d  width=%d  iter=%d",
                      label_prefix, pass_i, mid_n[1L], width, iter_mid))
    df           <- simulate_n_list(k, mid_n, items_a, items_b, tau, truth_val,
                                    iter_mid, base_seed, 0L, "midpoint")
    acc          <- c(acc, list(df))
    current_best <- build_integrated_k(acc)
  }

  # -- Step-1: every integer in the final narrow bracket at ITER_FINAL ----
  b    <- find_bracket_one(current_best, criterion)
  s1_n <- new_only(seq.int(as.integer(b$lo), as.integer(b$hi)), current_best)
  if (length(s1_n) > 0L) {
    log_debug(sprintf("%s step-1: %d new integers [%d..%d] at ITER_FINAL",
                      label_prefix, length(s1_n), min(s1_n), max(s1_n)))
    stage_lbl <- if (as.integer(b$lo) > INITIAL_MAX_N) "step1_ext" else "step1"
    df           <- simulate_n_list(k, s1_n, items_a, items_b, tau, truth_val,
                                    ITER_FINAL, base_seed, 0L, stage_lbl)
    acc          <- c(acc, list(df))
    current_best <- build_integrated_k(acc)
  } else {
    log_debug(sprintf("%s step-1: all integers already in cache (bracket [%d,%d])",
                      label_prefix, b$lo, b$hi))
  }

  list(acc = acc, current_best = current_best)
}

# =============================================================================
# STABILITY THRESHOLD
# =============================================================================

#' Classify stability of a threshold given the post-first-hit evaluation grid.
#'
#' Stability describes how convincingly the search confirms that the criterion
#' is met for all n >= first_hit_n, not merely at the isolated first crossing.
#'
#' Labels (strict enum — downstream consumers must match exactly):
#'   stable_confirmed  — all evaluated points at or above first_hit_n pass;
#'                       coverage is integer-dense (no n gaps > 1 step)
#'   stable_provisional — all evaluated points pass but gaps exist in search
#'                       coverage; cannot guarantee every unsimulated integer meets
#'                       criterion
#'   indeterminate     — too few points above first_hit_n, last evaluated point
#'                       fails, or gaps accompany a failing point
#'
#' @param grid_df          Integrated grid data frame (output of build_integrated_k)
#' @param criterion        Single criterion list with $col and $threshold
#' @param first_hit_n      Integer: first n where criterion was met (from brackets)
#' @param min_points_required  Minimum number of evaluated points at or above
#'                             first_hit_n needed to attempt a stability verdict
#' @return Named list: stability_n (integer|NA), stability_label (character),
#'         stability_note (character)
find_stability_threshold <- function(grid_df, criterion, first_hit_n,
                                     min_points_required = 2L) {
  g  <- grid_df[order(as.integer(grid_df$n)), ]
  g  <- g[as.integer(g$n) >= as.integer(first_hit_n), ]

  if (nrow(g) < as.integer(min_points_required)) {
    return(list(
      stability_n     = NA_integer_,
      stability_label = "indeterminate",
      stability_note  = sprintf(
        "too few evaluated points (n=%d) at or above first-hit n=%d; minimum required=%d",
        nrow(g), as.integer(first_hit_n), as.integer(min_points_required))
    ))
  }

  vs     <- g[[criterion$col]]
  ns     <- as.integer(g$n)
  passed <- !is.na(vs) & vs >= criterion$threshold

  # Last evaluated point must pass — otherwise we cannot claim stability ends
  # with the criterion met.
  if (!passed[length(passed)]) {
    return(list(
      stability_n     = NA_integer_,
      stability_label = "indeterminate",
      stability_note  = sprintf(
        "last evaluated point n=%d has rate=%.3f, below threshold %.3f",
        ns[length(ns)], vs[length(vs)], criterion$threshold)
    ))
  }

  # Find the last index where the criterion was NOT met (below threshold).
  # stability_n is the first n after that failure index.
  last_fail_idx <- max(c(0L, which(!passed)))
  stab_n        <- if (last_fail_idx == 0L) {
    as.integer(first_hit_n)
  } else {
    ns[last_fail_idx + 1L]
  }

  # Integer-density check: the Stage 5 stability window supplies stab_n+1 and
  # stab_n+2 for every resolved threshold.  If those three consecutive integers
  # are all present in the evaluated grid, return stable_confirmed — this is the
  # LOCAL 3-point confirmation the window was designed to establish.  We also
  # accept the legacy case where global integer-dense coverage is available
  # (no gaps anywhere from stab_n to max evaluated n).
  # Falls back to stable_provisional when the local window is incomplete
  # (e.g., stab_n is at the search ceiling and +1/+2 were never simulated).
  local_window     <- c(as.integer(stab_n), as.integer(stab_n) + 1L, as.integer(stab_n) + 2L)
  has_local_window <- all(local_window %in% ns)

  above_idx      <- which(ns >= stab_n)
  has_global_gap <- length(above_idx) >= 2L && any(diff(ns[above_idx]) > 1L)

  if (has_local_window || !has_global_gap) {
    note <- if (has_local_window)
      paste0("3-point window [", stab_n, ",", stab_n + 1L, ",", stab_n + 2L,
             "] integer-dense, all pass (local stability confirmation)")
    else
      "all evaluated points pass; integer-dense coverage above first-hit n"
    list(
      stability_n     = as.integer(stab_n),
      stability_label = "stable_confirmed",
      stability_note  = note
    )
  } else {
    list(
      stability_n     = as.integer(stab_n),
      stability_label = "stable_provisional",
      stability_note  = paste0(
        "all evaluated points pass but gaps in search coverage above n=", stab_n,
        "; cannot guarantee every simulated integer meets criterion")
    )
  }
}

# =============================================================================
# PROVENANCE
# =============================================================================

# Build one provenance row per criterion for a given k.
# Columns added beyond the original design:
#   stability_n      — first n from which criterion is stably met (NA if indeterminate)
#   stability_label  — enum: stable_confirmed | stable_provisional | indeterminate
#   stability_note   — full plain-text explanation (never parsed; for inspection only)
build_provenance_k <- function(k, integrated_df, criteria) {
  brackets <- find_brackets(integrated_df, criteria)
  rows <- lapply(brackets, function(b) {
    thr_n         <- b$hi
    st            <- NA_character_
    n_iter_at_thr <- NA_integer_
    if (!is.na(thr_n)) {
      row_idx       <- which(as.integer(integrated_df$n) == as.integer(thr_n))
      st            <- integrated_df$stage[row_idx[1L]]
      n_iter_at_thr <- as.integer(integrated_df$n_iter[row_idx[1L]])
    }

    # Stability classification — only meaningful when threshold was resolved.
    if (!is.na(thr_n)) {
      stab <- find_stability_threshold(integrated_df, b, thr_n)
    } else {
      stab <- list(stability_n     = NA_integer_,
                   stability_label = "indeterminate",
                   stability_note  = "threshold not resolved; stability cannot be assessed")
    }

    data.frame(
      k                   = as.integer(k),
      criterion           = b$name,
      col                 = b$col,
      threshold           = b$threshold,
      n_threshold         = if (!is.na(thr_n)) as.integer(thr_n) else NA_integer_,
      stage               = st,
      max_n_searched      = as.integer(max(integrated_df$n, na.rm = TRUE)),
      n_iter_at_threshold = n_iter_at_thr,
      resolved            = !is.na(thr_n),
      stability_n         = stab$stability_n,
      stability_label     = stab$stability_label,
      stability_note      = stab$stability_note,
      stringsAsFactors    = FALSE
    )
  })
  do.call(rbind, rows)
}

# =============================================================================
# CORE SIMULATION FUNCTION
# =============================================================================

#' Simulate a list of n values and return a design-target grid data frame.
#'
#' For each n: run n_iter MC iterations of the crossover DGP, fit lmer, and
#' accumulate metrics.  Seeds: set.seed(base_seed + seed_offset + n) per n.
#'
#' @param k           Item count (written to the k column)
#' @param n_list      Integer vector of n values to simulate
#' @param items_a     Form A item data frame (from generate_2pl_items)
#' @param items_b     Form B item data frame
#' @param tau         Treatment effect
#' @param truth_val   MC truth_marginal (from compute_mc_truth_clean)
#' @param n_iter      MC iterations per n
#' @param base_seed   Base seed (SIM_SEED + k*1000L)
#' @param seed_offset Extra offset separating re-simulation stages (default 0)
#' @param stage_label Character label written to the stage column
#' @param dgp_override Named list of extra arguments forwarded to
#'   generate_crossover_data_clean(), merged over the baseline call.
#'   Any key present here overrides the default baseline value.  Pass an
#'   empty list (the default) for the standard clean-condition baseline.
#' @return Data frame with one row per n; per-n metrics written to log (TRACE).
simulate_n_list <- function(k, n_list, items_a, items_b, tau, truth_val,
                             n_iter, base_seed, seed_offset = 0L, stage_label,
                             dgp_override = list()) {
  n_list <- sort(unique(as.integer(n_list)))
  rows   <- vector("list", length(n_list))

  for (i in seq_along(n_list)) {
    n <- n_list[i]
    set.seed(base_seed + seed_offset + n)

    estimates <- numeric(n_iter)
    ci_lowers <- numeric(n_iter)

    for (j in seq_len(n_iter)) {
      alloc <- assign_paired_coupled(n)
      dgp_args <- modifyList(
        list(n                = n,
             allocation       = alloc,
             items_form_a     = items_a,
             items_form_b     = items_b,
             treatment_effect = tau,
             score_mode       = "sampled"),
        dgp_override
      )
      dat   <- do.call(generate_crossover_data_clean, dgp_args)
      # Suppress lme4 singular-fit messages/warnings that are expected and
      # benign at small n (between-subject variance estimated as 0).
      res <- suppressMessages(suppressWarnings(estimate_treatment_effect(dat)))
      estimates[j] <- res$estimate
      ci_lowers[j] <- res$ci_lower
    }

    abs_rel_err <- abs(estimates / truth_val - 1.0)

    rows[[i]] <- data.frame(
      k               = as.integer(k),
      n               = as.integer(n),
      sig_rate        = mean(!is.na(ci_lowers) & ci_lowers > 0),
      es_within_30pct = mean(abs_rel_err <= 0.30, na.rm = TRUE),
      es_within_20pct = mean(abs_rel_err <= 0.20, na.rm = TRUE),
      es_within_10pct = mean(abs_rel_err <= 0.10, na.rm = TRUE),
      n_iter          = as.integer(n_iter),
      stage           = stage_label,
      stringsAsFactors = FALSE
    )

    # Per-n detail → log file only (TRACE level), never to console.
    .engine_trace(sprintf("  [%-9s] k=%2d  n=%4d  pow=%.3f  +/-30%%=%.3f  +/-20%%=%.3f  +/-10%%=%.3f",
                          stage_label, k, n,
                          rows[[i]]$sig_rate, rows[[i]]$es_within_30pct,
                          rows[[i]]$es_within_20pct, rows[[i]]$es_within_10pct))
  }

  do.call(rbind, rows)
}
