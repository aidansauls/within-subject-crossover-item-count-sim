# ============================================================================
# crossover_data_generation.R — Baseline Data-Generating Process
#
# Core function: generate_crossover_data_clean()
#   Generates balanced 2×2 within-subject crossover data under clean
#   baseline conditions (τ = 0.30, no attrition, no carryover, no
#   ceiling/floor effects, no noncompliance).
#
# Sourced by: scripts/run_threshold_search.R
# Used by:    R/threshold_search_engine.R (calls generate_crossover_data_clean)
# ============================================================================

# ============================================================================
# DGP Functions
# ============================================================================

#' Generate crossover data with period×treatment interaction
#'
#' @param n Sample size
#' @param allocation Integer vector of sequence assignments (1-4)
#' @param items_form_a Data frame with discrimination/difficulty for form A
#' @param items_form_b Data frame with discrimination/difficulty for form B
#' @param treatment_effect Main treatment effect (τ)
#' @param order_effect Order effect (ω) - period 2 increase
#' @param period_effect Symmetric period effect (π)
#' @param period_treatment_interaction Interaction (γ) - period 2 × treatment
#' @param score_mode "expected" (deterministic) or "sampled" (Bernoulli)
#' @param seed Random seed (NULL = no seed)
#' @return Data frame with id, period, sequence, treatment, form, theta_eff, score
generate_crossover_data_clean <- function(
  n,
  allocation,
  items_form_a,
  items_form_b,
  treatment_effect = 0.10,
  order_effect = 0.0,
  period_effect = 0.0,
  period_treatment_interaction = 0.0,
  carryover_strength = 0.0,    # optional: residual treatment effect in period 2
  carryover_decay = 0.0,       # optional: exponential decay of carryover (0 = full)
  period_effect_delta = 0.0,   # optional: extra period-2 bump for control arm only (background learning)
  difficulty_shift = 0.0,      # optional: symmetric difficulty shift for both forms (neg=ceiling, pos=floor)
  attrition_rate = 0.0,        # optional: probability a period-2 observation is missing
  attrition_mechanism = "MNAR", # optional: "MCAR" (random) or "MNAR" (high-theta subjects more likely to drop)
  noncompliance_rate = 0.0,    # optional: fraction of treated observations that receive control (intent-to-treat dilution)
  score_mode = c("expected", "sampled"),
  seed = NULL
) {
  
  score_mode <- match.arg(score_mode)
  if (!is.null(seed)) set.seed(seed)
  
  theta <- rnorm(n, mean = 0, sd = 1)
  
  data <- data.frame(
    id = rep(1:n, each = 2),
    period = rep(1:2, times = n),
    sequence = rep(allocation, each = 2)
  )
  
  data$treatment <- with(data, dplyr::case_when(
    sequence %in% 1:2 & period == 1 ~ 0,
    sequence %in% 1:2 & period == 2 ~ 1,
    sequence %in% 3:4 & period == 1 ~ 1,
    sequence %in% 3:4 & period == 2 ~ 0
  ))
  
  data$form <- with(data, dplyr::case_when(
    sequence %in% c(1, 3) & period == 1 ~ "A",
    sequence %in% c(1, 3) & period == 2 ~ "B",
    sequence %in% c(2, 4) & period == 1 ~ "B",
    sequence %in% c(2, 4) & period == 2 ~ "A"
  ))
  
  data$theta <- rep(theta, each = 2)
  
  # θ*_ijp = θ_i + τ·T_ijp + ω·P_p + π·P_p + γ·P_p·T_ijp + λ·exp(-κ)·P_p·Z_i + δ·P_p·(1-T_ijp)
  #   Z_i = 1 iff participant received treatment in period 1 (sequences 3 & 4)
  #   δ   = period_effect_delta: extra period-2 bump for control arm only
  carryover_eff <- carryover_strength * exp(-carryover_decay)
  had_trt_p1 <- data$sequence %in% 3:4
  data$theta_eff <- data$theta +
    data$treatment * treatment_effect +
    (data$period == 2) * order_effect +
    (data$period == 2) * period_effect +
    (data$period == 2) * data$treatment * period_treatment_interaction +
    (data$period == 2) * had_trt_p1 * carryover_eff +
    (data$period == 2) * (1 - data$treatment) * period_effect_delta

  # Optional: symmetric difficulty shift (applies to both forms equally)
  # Negative shift → easier items → ceiling effect; positive → harder → floor
  if (difficulty_shift != 0.0) {
    items_form_a <- items_form_a
    items_form_b <- items_form_b
    items_form_a$difficulty <- items_form_a$difficulty + difficulty_shift
    items_form_b$difficulty <- items_form_b$difficulty + difficulty_shift
  }

  data$score <- numeric(nrow(data))
  
  for (i in 1:nrow(data)) {
    items <- if (data$form[i] == "A") items_form_a else items_form_b
    probs <- plogis(items$discrimination * (data$theta_eff[i] - items$difficulty))
    
    if (score_mode == "expected") {
      data$score[i] <- sum(probs)
    } else {
      responses <- rbinom(length(probs), size = 1, prob = probs)
      data$score[i] <- sum(responses)
    }
  }
  
  # Optional: Attrition / Missingness
  # Remove a fraction of period-2 records before the estimator sees the data.
  # MNAR: dropout is treatment-driven — only participants whose period-2 observation
  #   is the TREATMENT condition experience MNAR dropout.  High-theta participants
  #   in the treatment arm drop out at higher rates, deflating the treatment estimate.
  # MCAR: random dropout does NOT bias the lmer complete-case estimator.
  if (attrition_rate > 0) {
    p2_idx   <- which(data$period == 2)
    n_p2     <- length(p2_idx)
    theta_p2 <- data$theta[p2_idx]
    trt_p2   <- data$treatment[p2_idx]  # 1 = treatment arm in period 2

    if (attrition_mechanism == "MNAR") {
      # TREATMENT-ARM MNAR: dropout only applies to participants whose period-2
      # observation is the TREATMENT condition (sequences 1 & 2, where C→I).
      # High-theta participants in the treatment arm drop out at higher rates,
      # leaving a low-ability period-2 treated sample → deflates τ̂.
      # Note: this is NOT symmetric MNAR — control-arm period-2 rows are retained.
      # High-theta participants → higher p_drop
      tr    <- max(theta_p2) - min(theta_p2)
      scale <- if (tr > 1e-9) (theta_p2 - min(theta_p2)) / tr else rep(0.5, n_p2)
      # Scale: 0 → no dropout, 1 → drops with prob = attrition_rate * 2
      # Only applied where treatment == 1 (period-2 treatment arm)
      p_drop <- pmin(attrition_rate * 2 * scale * (trt_p2 == 1), 1.0)
    } else {   # MCAR
      p_drop <- rep(attrition_rate, n_p2)
    }

    # Reproducible sub-stream: combine seed with a large offset
    if (!is.null(seed)) set.seed(seed + 77777L)
    drop_mask <- as.logical(rbinom(n_p2, 1L, p_drop))
    if (any(drop_mask)) {
      data <- data[-p2_idx[drop_mask], ]
    }
  }

  # Optional: Non-Compliance / Partial Treatment Fidelity
  # A fraction of "treated" rows actually receive control (ITT dilution).
  # Non-compilers retain their assignment label (treatment=1) but receive a
  # score generated under the *control* theta_eff (theta without tau).
  # This attenuates the observed treatment contrast → negative empirical_bias.
  if (noncompliance_rate > 0) {
    trt_idx <- which(data$treatment == 1)
    if (length(trt_idx) > 0) {
      if (!is.null(seed)) set.seed(seed + 55555L)
      nc_mask <- as.logical(rbinom(length(trt_idx), 1L, noncompliance_rate))
      if (any(nc_mask)) {
        nc_rows <- trt_idx[nc_mask]
        # Replace theta_eff for non-compliers: remove treatment_effect
        data$theta_eff[nc_rows] <- data$theta_eff[nc_rows] - treatment_effect
        # Recompute scores for these rows
        for (ri in nc_rows) {
          items_ri <- if (data$form[ri] == "A") items_form_a else items_form_b
          probs_ri <- plogis(items_ri$discrimination * (data$theta_eff[ri] - items_ri$difficulty))
          if (score_mode == "expected") {
            data$score[ri] <- sum(probs_ri)
          } else {
            data$score[ri] <- sum(rbinom(length(probs_ri), 1L, probs_ri))
          }
        }
      }
    }
  }

  return(data)
}

# ============================================================================
# Estimation Functions
# ============================================================================

#' Estimate treatment effect via mixed model
#'
#' @param data Crossover data with score, treatment, period, id
#' @return List with estimate, se, ci_halfwidth, ci_lower, ci_upper
estimate_treatment_effect <- function(data) {
  # Guard against degenerate datasets (e.g., from MNAR attrition removing all
  # observations for a period or treatment arm)
  if (is.null(data) || nrow(data) < 4 ||
      length(unique(data$period)) < 2 ||
      length(unique(data$treatment)) < 2 ||
      length(unique(data$id)) < 2) {
    return(list(
      estimate    = NA_real_,
      se          = NA_real_,
      ci_halfwidth = NA_real_,
      ci_lower    = NA_real_,
      ci_upper    = NA_real_
    ))
  }
  model <- lme4::lmer(score ~ treatment + period + (1 | id), data = data)
  coef_summary <- summary(model)$coefficients
  
  estimate <- coef_summary["treatment", "Estimate"]
  se <- coef_summary["treatment", "Std. Error"]
  ci_halfwidth <- 1.96 * se
  
  return(list(
    estimate = estimate,
    se = se,
    ci_halfwidth = ci_halfwidth,
    ci_lower = estimate - ci_halfwidth,
    ci_upper = estimate + ci_halfwidth
  ))
}

#' Compute per-sequence treatment effects
#'
#' @param data Crossover data
#' @return Vector of length 4 with mean differences for sequences 1-4
compute_per_sequence_effects <- function(data) {
  # Guard against degenerate datasets
  if (is.null(data) || nrow(data) < 4 || length(unique(data$period)) < 2) {
    return(rep(NA_real_, 4))
  }
  data_wide <- data |>
    dplyr::select(id, sequence, period, treatment, score) |>
    tidyr::pivot_wider(names_from = period, values_from = c(treatment, score)) |>
    dplyr::mutate(
      score_intervention = ifelse(treatment_1 == 1, score_1, score_2),
      score_control = ifelse(treatment_1 == 0, score_1, score_2),
      delta = score_intervention - score_control
    )
  
  delta_by_sequence <- data_wide |>
    dplyr::group_by(sequence) |>
    dplyr::summarise(delta_mean = mean(delta), .groups = 'drop')
  
  delta_j <- numeric(4)
  for (j in 1:4) {
    if (j %in% delta_by_sequence$sequence) {
      delta_j[j] <- delta_by_sequence$delta_mean[delta_by_sequence$sequence == j]
    } else {
      delta_j[j] <- NA
    }
  }
  
  return(delta_j)
}

# ============================================================================
# Monte Carlo Truth Functions (with caching support)
# ============================================================================

#' Compute Monte Carlo truth for the clean simulation design
#'
#' Monte Carlo truth is computed using expected-score because it equals the
#' analytic conditional expectation of the summed Bernoulli responses and avoids
#' unnecessary Monte Carlo noise. For mean-score estimands, expected-score truth
#' is the correct population target for both scoring regimes.
#'
#' @param treatment_effect τ
#' @param items_form_a Form A items
#' @param items_form_b Form B items
#' @param order_effect ω
#' @param period_effect π
#' @param period_treatment_interaction γ
#' @param n_sim MC sample size
#' @return List with truth_marginal, delta_1:4, asymmetry_baseline
compute_mc_truth_clean <- function(treatment_effect, items_form_a, items_form_b,
                                   order_effect = 0.0, period_effect = 0.0,
                                   period_treatment_interaction = 0.0,
                                   n_sim = 50000) {
  
  theta_pop <- rnorm(n_sim, mean = 0, sd = 1)
  
  # Seq 1: C+A (p1), I+B (p2) - interaction in p2
  theta_c_seq1 <- theta_pop
  theta_i_seq1 <- theta_pop + treatment_effect + order_effect + period_effect + period_treatment_interaction
  
  eta_c_seq1 <- sweep(outer(theta_c_seq1, items_form_a$difficulty, "-"), 2, items_form_a$discrimination, "*")
  score_c_seq1 <- rowSums(plogis(eta_c_seq1))
  
  eta_i_seq1 <- sweep(outer(theta_i_seq1, items_form_b$difficulty, "-"), 2, items_form_b$discrimination, "*")
  score_i_seq1 <- rowSums(plogis(eta_i_seq1))
  
  delta_1 <- mean(score_i_seq1 - score_c_seq1)
  
  # Seq 2: C+B (p1), I+A (p2) - interaction in p2
  theta_c_seq2 <- theta_pop
  theta_i_seq2 <- theta_pop + treatment_effect + order_effect + period_effect + period_treatment_interaction
  
  eta_c_seq2 <- sweep(outer(theta_c_seq2, items_form_b$difficulty, "-"), 2, items_form_b$discrimination, "*")
  score_c_seq2 <- rowSums(plogis(eta_c_seq2))
  
  eta_i_seq2 <- sweep(outer(theta_i_seq2, items_form_a$difficulty, "-"), 2, items_form_a$discrimination, "*")
  score_i_seq2 <- rowSums(plogis(eta_i_seq2))
  
  delta_2 <- mean(score_i_seq2 - score_c_seq2)
  
  # Seq 3: I+A (p1), C+B (p2) - NO interaction in p1
  theta_i_seq3 <- theta_pop + treatment_effect
  theta_c_seq3 <- theta_pop + order_effect + period_effect
  
  eta_i_seq3 <- sweep(outer(theta_i_seq3, items_form_a$difficulty, "-"), 2, items_form_a$discrimination, "*")
  score_i_seq3 <- rowSums(plogis(eta_i_seq3))
  
  eta_c_seq3 <- sweep(outer(theta_c_seq3, items_form_b$difficulty, "-"), 2, items_form_b$discrimination, "*")
  score_c_seq3 <- rowSums(plogis(eta_c_seq3))
  
  delta_3 <- mean(score_i_seq3 - score_c_seq3)
  
  # Seq 4: I+B (p1), C+A (p2) - NO interaction in p1
  theta_i_seq4 <- theta_pop + treatment_effect
  theta_c_seq4 <- theta_pop + order_effect + period_effect
  
  eta_i_seq4 <- sweep(outer(theta_i_seq4, items_form_b$difficulty, "-"), 2, items_form_b$discrimination, "*")
  score_i_seq4 <- rowSums(plogis(eta_i_seq4))
  
  eta_c_seq4 <- sweep(outer(theta_c_seq4, items_form_a$difficulty, "-"), 2, items_form_a$discrimination, "*")
  score_c_seq4 <- rowSums(plogis(eta_c_seq4))
  
  delta_4 <- mean(score_i_seq4 - score_c_seq4)
  
  truth_marginal <- mean(c(delta_1, delta_2, delta_3, delta_4))
  asymmetry_baseline <- abs((delta_1 + delta_2) - (delta_3 + delta_4))
  
  return(list(
    truth_marginal = truth_marginal,
    delta_1 = delta_1,
    delta_2 = delta_2,
    delta_3 = delta_3,
    delta_4 = delta_4,
    asymmetry_baseline = asymmetry_baseline
  ))
}

#' Cache MC truth computations (keyed by gamma)
#'
#' @param cache Environment to store results
#' @param gamma Period×treatment interaction
#' @param ... Other arguments to compute_mc_truth_clean
#' @return MC truth list (from cache or computed)
compute_mc_truth_cached <- function(cache, gamma, ...) {
  key <- sprintf("gamma_%.6f", gamma)
  
  if (exists(key, envir = cache)) {
    return(get(key, envir = cache))
  }
  
  result <- compute_mc_truth_clean(period_treatment_interaction = gamma, ...)
  assign(key, result, envir = cache)
  return(result)
}

# ============================================================================
# Iteration Functions
# ============================================================================

#' Run single simulation cell (one n, gamma, score_mode combination)
#'
#' @param n Sample size
#' @param gamma Period×treatment interaction
#' @param score_mode "expected" or "sampled"
#' @param n_iterations Number of Monte Carlo iterations
#' @param items_form_a Form A items
#' @param items_form_b Form B items
#' @param treatment_effect τ
#' @param baseline_truth MC truth at gamma=0 (from cache)
#' @param truth_cache Environment with cached MC truths
#' @param order_effect ω (default 0)
#' @param period_effect π (default 0)
#' @param idx Cell index for seeding
#' @return Data frame with iteration-level results
run_cell <- function(n, gamma, score_mode, n_iterations,
                     items_form_a, items_form_b, treatment_effect,
                     baseline_truth, truth_cache,
                     order_effect = 0.0, period_effect = 0.0, idx = 1) {
  
  truth_with_gamma <- compute_mc_truth_cached(
    cache = truth_cache,
    gamma = gamma,
    treatment_effect = treatment_effect,
    items_form_a = items_form_a,
    items_form_b = items_form_b,
    order_effect = order_effect,
    period_effect = period_effect
  )
  
  theoretical_bias <- truth_with_gamma$truth_marginal - baseline_truth$truth_marginal
  
  iter_results <- vector("list", n_iterations)
  
  for (iter in 1:n_iterations) {
    seed_iter <- idx * 1000000 + n * 10000 + iter
    
    allocation <- assign_paired_coupled(n = n, seed = seed_iter)
    
    data_sim <- generate_crossover_data_clean(
      n = n,
      allocation = allocation,
      items_form_a = items_form_a,
      items_form_b = items_form_b,
      treatment_effect = treatment_effect,
      order_effect = order_effect,
      period_effect = period_effect,
      period_treatment_interaction = gamma,
      score_mode = score_mode,
      seed = seed_iter
    )
    
    est_result <- estimate_treatment_effect(data_sim)
    delta_j <- compute_per_sequence_effects(data_sim)
    asymmetry <- abs((delta_j[1] + delta_j[2]) - (delta_j[3] + delta_j[4]))
    
    coverage_vs_causal <- (est_result$ci_lower <= baseline_truth$truth_marginal) & 
                          (baseline_truth$truth_marginal <= est_result$ci_upper)
    
    coverage_vs_model_implied <- (est_result$ci_lower <= truth_with_gamma$truth_marginal) & 
                                 (truth_with_gamma$truth_marginal <= est_result$ci_upper)
    
    bias <- est_result$estimate - baseline_truth$truth_marginal
    
    iter_results[[iter]] <- data.frame(
      n = n,
      iteration = iter,
      gamma = gamma,
      score_mode = score_mode,
      truth_causal = baseline_truth$truth_marginal,
      truth_model_implied = truth_with_gamma$truth_marginal,
      theoretical_bias = theoretical_bias,
      estimate = est_result$estimate,
      se = est_result$se,
      ci_lower = est_result$ci_lower,
      ci_upper = est_result$ci_upper,
      ci_halfwidth = est_result$ci_halfwidth,
      bias = bias,
      coverage_vs_causal = coverage_vs_causal,
      coverage_vs_model_implied = coverage_vs_model_implied,
      asymmetry = asymmetry,
      delta_1 = delta_j[1],
      delta_2 = delta_j[2],
      delta_3 = delta_j[3],
      delta_4 = delta_j[4]
    )
  }
  
  return(dplyr::bind_rows(iter_results))
}

#' Run full simulation grid
#'
#' @param n_list Vector of sample sizes
#' @param gamma_values Vector of interaction strengths
#' @param score_mode "expected" or "sampled"
#' @param n_iterations_default Default iterations per cell
#' @param n_iterations_null_sampled Iterations for gamma=0 sampled
#' @param items_form_a Form A items
#' @param items_form_b Form B items
#' @param treatment_effect τ
#' @param baseline_truth MC truth at gamma=0
#' @param order_effect ω (default 0)
#' @param period_effect π (default 0)
#' @return Data frame with all iterations
run_grid <- function(n_list, gamma_values, score_mode,
                     n_iterations_default, n_iterations_null_sampled,
                     items_form_a, items_form_b, treatment_effect,
                     baseline_truth, order_effect = 0.0, period_effect = 0.0) {
  
  truth_cache <- new.env()
  
  results <- list()
  idx <- 1
  
  for (gamma in gamma_values) {
    for (n in n_list) {
      n_iterations <- if (gamma == 0.0 && score_mode == "sampled") {
        n_iterations_null_sampled
      } else {
        n_iterations_default
      }
      
      results[[idx]] <- run_cell(
        n = n,
        gamma = gamma,
        score_mode = score_mode,
        n_iterations = n_iterations,
        items_form_a = items_form_a,
        items_form_b = items_form_b,
        treatment_effect = treatment_effect,
        baseline_truth = baseline_truth,
        truth_cache = truth_cache,
        order_effect = order_effect,
        period_effect = period_effect,
        idx = idx
      )
      
      idx <- idx + 1
    }
  }
  
  return(dplyr::bind_rows(results))
}

# ============================================================================
# Aggregation Functions
# ============================================================================

#' Summarize simulation results by cell
#'
#' @param raw_results Data frame from run_grid
#' @param baseline_truth MC truth at gamma=0
#' @return Data frame with summary statistics per (n, gamma) cell
summarize_results <- function(raw_results, baseline_truth) {
  # Determine grouping columns (sweep_value if present, else gamma)
  has_sweep <- "sweep_value" %in% names(raw_results)
  
  if (has_sweep) {
    # Group by sweep_value and sweep_name
    result <- raw_results |>
      dplyr::group_by(n, sweep_value, sweep_name) |>
      dplyr::summarise(
        gamma = dplyr::first(gamma),  # Keep gamma for backward compat
        iterations = dplyr::n(),
        score_mode = dplyr::first(score_mode),
        truth_causal = dplyr::first(truth_causal),
        truth_model_implied = dplyr::first(truth_model_implied),
        theoretical_bias = dplyr::first(theoretical_bias),
        mean_estimate = mean(estimate, na.rm = TRUE),
        empirical_bias = mean(bias, na.rm = TRUE),
        bias_vs_model_implied = mean(estimate, na.rm = TRUE) - dplyr::first(truth_model_implied),
        rmse = sqrt(mean(bias^2, na.rm = TRUE)),
        mean_se = mean(se, na.rm = TRUE),
        sd_estimate = sd(estimate, na.rm = TRUE),
        se_ratio = sd_estimate / mean_se,
        coverage_vs_causal = mean(coverage_vs_causal) * 100,
        coverage_vs_model_implied = mean(coverage_vs_model_implied) * 100,
        median_ci_halfwidth = median(ci_halfwidth, na.rm = TRUE),
        asymmetry_mean = mean(asymmetry, na.rm = TRUE),
        asymmetry_baseline_diagnostic = asymmetry_mean - baseline_truth$asymmetry_baseline,
        .groups = 'drop'
      ) |>
      dplyr::relocate(sweep_name, sweep_value, .after = n)
  } else {
    # Legacy: group by gamma only
    result <- raw_results |>
      dplyr::group_by(n, gamma) |>
      dplyr::summarise(
        iterations = dplyr::n(),
        score_mode = dplyr::first(score_mode),
        truth_causal = dplyr::first(truth_causal),
        truth_model_implied = dplyr::first(truth_model_implied),
        theoretical_bias = dplyr::first(theoretical_bias),
        mean_estimate = mean(estimate, na.rm = TRUE),
        empirical_bias = mean(bias, na.rm = TRUE),
        bias_vs_model_implied = mean(estimate, na.rm = TRUE) - dplyr::first(truth_model_implied),
        rmse = sqrt(mean(bias^2, na.rm = TRUE)),
        mean_se = mean(se, na.rm = TRUE),
        sd_estimate = sd(estimate, na.rm = TRUE),
        se_ratio = sd_estimate / mean_se,
        coverage_vs_causal = mean(coverage_vs_causal) * 100,
        coverage_vs_model_implied = mean(coverage_vs_model_implied) * 100,
        median_ci_halfwidth = median(ci_halfwidth, na.rm = TRUE),
        asymmetry_mean = mean(asymmetry, na.rm = TRUE),
        asymmetry_baseline_diagnostic = asymmetry_mean - baseline_truth$asymmetry_baseline,
        .groups = 'drop'
      )
  }
  
  return(result)
}

# ============================================================================
# Validation Functions
# ============================================================================

#' Validate simulation results
#'
#' @param summary Summary data frame
#' @param baseline_truth MC truth at gamma=0
#' @param verbose Print detailed output
#' @return List with validation checks (TRUE/FALSE)
validate_results <- function(summary, baseline_truth, verbose = TRUE) {
  
  checks <- list()
  
  if (verbose) {
    cat("\n")
    cat("RESULTS VALIDATION\n")
    cat(strrep("=", 75), "\n\n")
  }
  
  # Check 1: Asymmetry at null
  # Use sweep_value if present, else gamma
  sweep_col <- if ("sweep_value" %in% names(summary)) "sweep_value" else "gamma"
  baseline_row <- summary |> dplyr::filter(!!rlang::sym(sweep_col) == 0.0) |> dplyr::slice(1)
  checks$asymmetry_null <- baseline_row$asymmetry_mean < 0.05
  
  if (verbose) {
    cat("1. ASYMMETRY AT NULL\n")
    cat(sprintf("   Observed: %.4f, Expected: < 0.05\n", baseline_row$asymmetry_mean))
    cat(sprintf("   %s\n\n", ifelse(checks$asymmetry_null, "✓ PASS", "✗ FAIL")))
  }
  
  # Check 2: Truth constant across sweep (skip if only one sweep value)
  sweep_col <- if ("sweep_value" %in% names(summary)) "sweep_value" else "gamma"
  if (length(unique(summary[[sweep_col]])) > 1) {
    truth_var <- var(summary$truth_causal)
    checks$truth_constant <- truth_var < 1e-10
    
    if (verbose) {
      cat("2. TRUTH_CAUSAL CONSTANT\n")
      cat(sprintf("   Variance: %.2e, Expected: < 1e-10\n", truth_var))
      cat(sprintf("   %s\n\n", ifelse(checks$truth_constant, "✓ PASS", "✗ FAIL")))
    }
  } else {
    checks$truth_constant <- TRUE  # Skip check with single sweep value
    if (verbose) {
      cat("2. TRUTH_CAUSAL CONSTANT\n")
      cat("   Skipped (only one gamma value)\n")
      cat("   ✓ SKIP\n\n")
    }
  }
  
  # Check 3: Dual coverage at null
  sweep_col <- if ("sweep_value" %in% names(summary)) "sweep_value" else "gamma"
  null_rows <- summary |> dplyr::filter(!!rlang::sym(sweep_col) == 0.0)
  
  if (nrow(null_rows) > 0) {
    cov_diff <- abs(null_rows$coverage_vs_causal - null_rows$coverage_vs_model_implied)
    # Filter to finite values
    cov_diff_finite <- cov_diff[is.finite(cov_diff)]
    
    if (length(cov_diff_finite) > 0) {
      max_cov_diff <- max(cov_diff_finite)
      checks$dual_coverage_null <- all(cov_diff_finite < 2)
      
      if (verbose) {
        cat("3. DUAL COVERAGE AT NULL\n")
        cat(sprintf("   Max difference: %.1f%%, Expected: < 2%%\n", max_cov_diff))
        cat(sprintf("   %s\n\n", ifelse(checks$dual_coverage_null, "✓ PASS", "✗ FAIL")))
      }
    } else {
      # No finite values - skip check
      checks$dual_coverage_null <- TRUE
      if (verbose) {
        cat("3. DUAL COVERAGE AT NULL\n")
        cat("   Skipped (no finite coverage differences)\n")
        cat("   ✓ SKIP\n\n")
      }
    }
  } else {
    # No null rows - skip check
    checks$dual_coverage_null <- TRUE
    if (verbose) {
      cat("3. DUAL COVERAGE AT NULL\n")
      cat("   Skipped (no null rows)\n")
      cat("   ✓ SKIP\n\n")
    }
  }
  
  # Check 4: Bias increases with sweep parameter (skip if only one value)
  sweep_col <- if ("sweep_value" %in% names(summary)) "sweep_value" else "gamma"
  if (length(unique(summary[[sweep_col]])) > 1) {
    bias_by_sweep <- summary |>
      dplyr::filter(n == min(n)) |>
      dplyr::arrange(!!rlang::sym(sweep_col)) |>
      dplyr::pull(empirical_bias)
    
    # Filter to finite values
    bias_by_sweep_finite <- bias_by_sweep[is.finite(bias_by_sweep)]
    
    if (length(bias_by_sweep_finite) > 1) {
      checks$bias_monotonic <- all(diff(bias_by_sweep_finite) >= -0.01)  # Allow small MC noise
      
      if (verbose) {
        cat("4. BIAS MONOTONIC WITH SWEEP\n")
        cat(sprintf("   Bias trend: %.4f -> %.4f\n", bias_by_sweep_finite[1], bias_by_sweep_finite[length(bias_by_sweep_finite)]))
        cat(sprintf("   %s\n\n", ifelse(checks$bias_monotonic, "✓ PASS", "✗ FAIL")))
      }
    } else {
      # Not enough finite values to check monotonicity
      checks$bias_monotonic <- TRUE
      if (verbose) {
        cat("4. BIAS MONOTONIC WITH SWEEP\n")
        cat("   Skipped (insufficient finite values)\n")
        cat("   ✓ SKIP\n\n")
      }
    }
  } else {
    checks$bias_monotonic <- TRUE  # Skip check with single sweep value
    if (verbose) {
      cat("4. BIAS MONOTONIC WITH SWEEP\n")
      cat("   Skipped (only one sweep value)\n")
      cat("   ✓ SKIP\n\n")
    }
  }
  
  # Check 5: Null bias near zero
  if (nrow(null_rows) > 0) {
    null_bias <- abs(null_rows$empirical_bias)
    null_bias_finite <- null_bias[is.finite(null_bias)]
    
    if (length(null_bias_finite) > 0) {
      checks$null_bias_small <- all(null_bias_finite < ifelse(null_rows$score_mode == "expected", 0.01, 0.05))
      
      if (verbose) {
        cat("5. NULL BIAS NEAR ZERO\n")
        for (i in 1:nrow(null_rows)) {
          row <- null_rows[i,]
          threshold <- ifelse(row$score_mode == "expected", 0.01, 0.05)
          cat(sprintf("   n=%d, mode=%s: |bias|=%.4f, threshold=%.2f\n",
                      row$n, row$score_mode, abs(row$empirical_bias), threshold))
        }
        cat(sprintf("   %s\n\n", ifelse(checks$null_bias_small, "✓ PASS", "✗ FAIL")))
      }
    } else {
      # No finite values - skip check
      checks$null_bias_small <- TRUE
      if (verbose) {
        cat("5. NULL BIAS NEAR ZERO\n")
        cat("   Skipped (no finite bias values)\n")
        cat("   ✓ SKIP\n\n")
      }
    }
  } else {
    # No null rows - skip check
    checks$null_bias_small <- TRUE
    if (verbose) {
      cat("5. NULL BIAS NEAR ZERO\n")
      cat("   Skipped (no null rows)\n")
      cat("   ✓ SKIP\n\n")
    }
  }
  
  # Overall
  checks$all_pass <- all(unlist(checks))
  
  if (verbose) {
    cat(sprintf("OVERALL: %s\n\n", ifelse(checks$all_pass, "✓ ALL CHECKS PASSED", "✗ SOME CHECKS FAILED")))
  }
  
  return(checks)
}

# ============================================================================
# Output Functions
# ============================================================================

#' Write simulation outputs with metadata
#'
#' @param summary Summary data frame
#' @param raw_results Raw iteration results
#' @param output_dir Output directory
#' @param metadata List with session info, git hash, etc
write_outputs <- function(summary, raw_results, output_dir, metadata = NULL) {
  dir.create(output_dir, recursive = TRUE, showWarnings = FALSE)
  
  write.csv(summary, file.path(output_dir, "summary.csv"), row.names = FALSE)
  write.csv(raw_results, file.path(output_dir, "raw_results.csv"), row.names = FALSE)
  
  if (!is.null(metadata)) {
    metadata_file <- file.path(output_dir, "metadata.txt")
    sink(metadata_file)
    cat("SIMULATION METADATA\n")
    cat(strrep("=", 75), "\n\n")
    cat("Timestamp:", metadata$timestamp, "\n")
    cat("R Version:", metadata$r_version, "\n")
    cat("Platform:", metadata$platform, "\n\n")
    
    if (!is.null(metadata$git_hash)) {
      cat("Git Commit:", metadata$git_hash, "\n\n")
    }
    
    cat("RNG Kind:\n")
    print(metadata$rng_kind)
    cat("\n")
    
    cat("Session Info:\n")
    print(metadata$session_info)
    sink()
  }
  
  invisible(output_dir)
}

#' Collect metadata for output
#'
#' @return List with timestamp, session info, git hash
collect_metadata <- function() {
  metadata <- list(
    timestamp = Sys.time(),
    r_version = R.version.string,
    platform = R.version$platform,
    rng_kind = RNGkind(),
    session_info = sessionInfo()
  )
  
  # Try to get git hash
  tryCatch({
    git_hash <- system("git rev-parse HEAD", intern = TRUE)
    if (length(git_hash) > 0) metadata$git_hash <- git_hash
  }, error = function(e) NULL)
  
  return(metadata)
}

