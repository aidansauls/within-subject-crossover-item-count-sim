# ============================================================================
# 2PL IRT Helper Functions for Monte Carlo Simulation
# ============================================================================
# Version: 2.0
# Last Updated: February 13, 2026
# Purpose: Item generation and score calculation using 2-parameter logistic model

#' Generate 2PL Item Parameters
#'
#' @param n_items Number of items to generate
#' @param mean_logit_a Mean of log(discrimination) (default: 0.25 → median a ≈ 1.28)
#' @param sd_logit_a SD of log(discrimination) (default: 0.3)
#' @param mean_b Mean item difficulty (default: 0, matched to N(0,1) ability)
#' @param sd_b SD of item difficulty (default: 1)
#' @param civ_prop Proportion of construct-irrelevant items (default: 0)
#' @param civ_type Type of CIV: "low_discrimination" or "nuisance_trait"
#' @param nuisance_loading Loading on nuisance trait (for CIV-B, default: 0.5)
#'
#' @return Data frame with columns: item_id, discrimination, difficulty, nuisance_loading
generate_2pl_items <- function(n_items,
                               mean_logit_a = 0.25,
                               sd_logit_a = 0.3,
                               mean_b = 0,
                               sd_b = 1,
                               civ_prop = 0,
                               civ_type = "none",
                               nuisance_loading = 0.5) {
  
  # Generate discriminations (log-normal to ensure > 0)
  discrimination <- rlnorm(n_items, meanlog = mean_logit_a, sdlog = sd_logit_a)
  
  # Generate difficulties (normal)
  difficulty <- rnorm(n_items, mean = mean_b, sd = sd_b)
  
  # Initialize nuisance loadings (default: 0)
  c_loadings <- rep(0, n_items)
  
  # Apply construct-irrelevant variance if specified
  if (civ_prop > 0) {
    n_civ <- round(civ_prop * n_items)
    civ_indices <- sample(1:n_items, n_civ)
    
    if (civ_type == "low_discrimination") {
      # CIV-A: Reduce discrimination for affected items
      discrimination[civ_indices] <- runif(n_civ, min = 0.3, max = 0.6)
      
    } else if (civ_type == "nuisance_trait") {
      # CIV-B: Add nuisance trait loading
      c_loadings[civ_indices] <- nuisance_loading
    }
  }
  
  # Return data frame
  items <- data.frame(
    item_id = 1:n_items,
    discrimination = discrimination,
    difficulty = difficulty,
    nuisance_loading = c_loadings
  )
  
  return(items)
}


#' Generate Score Using 2PL Model
#'
#' @param theta Latent ability (scalar or vector)
#' @param items Data frame with discrimination, difficulty, nuisance_loading columns
#' @param psi Nuisance trait value (default: 0, for CIV-B scenarios)
#' @param logit_boost Additional boost to logit (for test-taking mechanism, default: 0)
#'
#' @return Sum score (number of correct responses)
generate_2pl_score <- function(theta, items, psi = 0, logit_boost = 0) {
  
  n_items <- nrow(items)
  responses <- numeric(n_items)
  
  for (j in 1:n_items) {
    a_j <- items$discrimination[j]
    b_j <- items$difficulty[j]
    c_j <- items$nuisance_loading[j]
    
    # Compute logit: a(θ) + c(ψ) - b + boost
    logit_p <- a_j * theta + c_j * psi - b_j + logit_boost
    
    # Apply logistic function to get probability
    prob_correct <- 1 / (1 + exp(-logit_p))
    
    # Sample response (0 or 1)
    responses[j] <- rbinom(1, 1, prob_correct)
  }
  
  # Return sum score
  return(sum(responses))
}


#' Apply Form Inequivalence
#'
#' @param items Data frame of item parameters
#' @param inequiv_type Type: "fixed_k" (fixed number) or "fixed_rate" (proportion)
#' @param inequiv_k Number of items to shift (for fixed_k, default: 2)
#' @param inequiv_rate Proportion of items to shift (for fixed_rate, default: 0.20)
#' @param difficulty_shift How much to shift difficulty (default: -0.5, easier)
#'
#' @return Modified items data frame
apply_form_inequivalence <- function(items,
                                    inequiv_type = "fixed_k",
                                    inequiv_k = 2,
                                    inequiv_rate = 0.20,
                                    difficulty_shift = -0.5) {
  
  n_items <- nrow(items)
  
  # Determine how many items to shift
  if (inequiv_type == "fixed_k") {
    k_shift <- inequiv_k
  } else if (inequiv_type == "fixed_rate") {
    k_shift <- ceiling(inequiv_rate * n_items)
  } else {
    stop("inequiv_type must be 'fixed_k' or 'fixed_rate'")
  }
  
  # Ensure we don't try to shift more items than exist
  k_shift <- min(k_shift, n_items)
  
  # Randomly select items to shift
  shift_indices <- sample(1:n_items, k_shift)
  
  # Apply difficulty shift
  items$difficulty[shift_indices] <- items$difficulty[shift_indices] + difficulty_shift
  
  return(items)
}


#' Apply Ceiling Compression to Ability
#'
#' @param theta Latent ability value
#' @param compression_threshold Ability value above which to compress (default: 0.5)
#' @param compression_factor Proportion of excess to retain (default: 0.3)
#'
#' @return Compressed ability value
apply_ceiling_compression <- function(theta,
                                     compression_threshold = 0.5,
                                     compression_factor = 0.3) {
  
  if (theta > compression_threshold) {
    # Compress: θ* = threshold + factor × (θ - threshold)
    theta_compressed <- compression_threshold + compression_factor * (theta - compression_threshold)
    return(theta_compressed)
  } else {
    return(theta)
  }
}


#' Apply Fatigue Penalty
#'
#' @param n_items Number of items in test
#' @param fatigue_threshold Items beyond which fatigue applies (default: 30)
#' @param fatigue_rate Penalty per excess item (default: 0.01)
#'
#' @return Fatigue penalty (negative value to subtract from theta)
calculate_fatigue_penalty <- function(n_items,
                                     fatigue_threshold = 30,
                                     fatigue_rate = 0.01) {
  
  excess_items <- max(0, n_items - fatigue_threshold)
  penalty <- -fatigue_rate * excess_items
  return(penalty)
}


#' Calculate Treatment Effect (with heterogeneity)
#'
#' @param theta Participant's latent ability
#' @param delta_0 Average treatment effect (default: 0.10)
#' @param delta_1 Heterogeneity coefficient (default: 0, homogeneous)
#'
#' @return Individual treatment effect
calculate_treatment_effect <- function(theta, delta_0 = 0.10, delta_1 = 0) {
  
  delta_i <- delta_0 + delta_1 * theta
  return(delta_i)
}


#' Estimate Form Effect Size
#'
#' @param items_A Form A item parameters
#' @param items_B Form B item parameters
#'
#' @return Expected score difference (Form B - Form A) for θ=0 ability
estimate_form_effect <- function(items_A, items_B) {
  
  n_items <- nrow(items_A)
  
  # For θ=0, ψ=0 participant, calculate expected scores
  prob_A <- numeric(n_items)
  prob_B <- numeric(n_items)
  
  for (j in 1:n_items) {
    # Form A
    logit_A <- items_A$discrimination[j] * 0 - items_A$difficulty[j]
    prob_A[j] <- 1 / (1 + exp(-logit_A))
    
    # Form B
    logit_B <- items_B$discrimination[j] * 0 - items_B$difficulty[j]
    prob_B[j] <- 1 / (1 + exp(-logit_B))
  }
  
  expected_score_A <- sum(prob_A)
  expected_score_B <- sum(prob_B)
  
  form_effect <- expected_score_B - expected_score_A
  
  return(form_effect)
}
