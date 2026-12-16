# ============================================================================
# PAIRED-COUPLED ALLOCATION FOR CROSSOVER DESIGN  [SIMULATION LAYER]
# ============================================================================
# Purpose: Allocate participants to 4 crossover sequences maintaining symmetry
# Date: February 16, 2026
# Status: PRODUCTION
#
# TWO-LAYER ALLOCATION ARCHITECTURE
# ----------------------------------
# This file implements the SIMULATION layer.  assign_paired_coupled() is
# called on every Monte Carlo iteration to randomly assign participants while
# preserving opposite-pair balance across sequences.
#
# A separate DISPLAY/MANIFEST layer (allocate_4cell() in R/n_allocation.R)
# uses deterministic left-to-right fill for manifest generation and
# n_comparison display output.  The two layers produce different cell counts
# when n %% 4 != 0.  In particular, for n %% 4 == 2 (r=2):
#   - allocate_4cell (display): cells [q+1, q+1, q, q] => treat_diff = +2
#   - assign_paired_coupled (simulation): one full opposite pair boosted =>
#       treat_diff = 0 and form_diff = 0 always (opposite-pair guarantee)
# The simulation layer is authoritative for statistical interpretation.
# ============================================================================

#' Paired-Coupled Group Allocation
#'
#' Allocates n participants to 4 crossover sequences using paired-coupled logic.
#' Remainder participants maintain crossover balance through opposite pairing.
#'
#' @param n Sample size
#' @param seed Optional random seed for reproducibility
#'
#' @return Vector of group assignments (1-4), length n
#'
#' @note SIMULATION LAYER: this function is called on every MC iteration.
#'   For display/manifest purposes, see allocate_4cell() in R/n_allocation.R.
#'   For r=2 (n %% 4 == 2), the opposite-pair guarantee produces treat_diff=0
#'   and form_diff=0 in every iteration.  The display layer (allocate_4cell)
#'   shows treat_diff=+2 for r=2, which is a display artefact — not a design
#'   imbalance.
#'
#' @details
#' Four sequences form two oppositional pairs:
#'   Pair 1: Sequence 1 (IA→CB) ↔ Sequence 4 (CB→IA)
#'   Pair 2: Sequence 2 (IB→CA) ↔ Sequence 3 (CA→IB)
#'
#' Allocation algorithm:
#'   Base: q = floor(n/4) per sequence
#'   Remainder r = n %% 4:
#'     r=1: Add +1 to random sequence
#'     r=2: Add +1 to opposite pair (maintains balance)
#'     r=3: Add +1 to opposite pair, then +1 to random from other pair
#'
#' Examples:
#'   n=13 (q=3, r=1): [3,3,3,4] or [4,3,3,3] etc. (one sequence boosted)
#'   n=14 (q=3, r=2): [4,3,3,4] or [3,4,4,3] (opposite pair boosted)
#'   n=15 (q=3, r=3): [4,4,3,4] or [4,3,4,4] etc. (pair + one extra)
assign_paired_coupled <- function(n, seed = NULL) {
  
  if (!is.null(seed)) set.seed(seed)
  
  q <- floor(n / 4)
  r <- n %% 4
  
  # Opposite mapping: 1↔4, 2↔3
  opposite <- c(4, 3, 2, 1)
  
  # Base allocation
  groups <- rep(1:4, each = q)
  
  # Assign remainder
  if (r == 1) {
    # One extra: assign to random sequence
    extra_seq <- sample(1:4, 1)
    groups <- c(groups, extra_seq)
    
  } else if (r == 2) {
    # Two extras: assign to opposite pair
    first_seq <- sample(1:4, 1)
    second_seq <- opposite[first_seq]
    groups <- c(groups, first_seq, second_seq)
    
  } else if (r == 3) {
    # Three extras: opposite pair + one from remaining pair
    first_seq <- sample(1:4, 1)
    second_seq <- opposite[first_seq]
    remaining <- setdiff(1:4, c(first_seq, second_seq))
    third_seq <- sample(remaining, 1)
    groups <- c(groups, first_seq, second_seq, third_seq)
  }
  
  # Randomize order (so group 1 isn't always first)
  sample(groups)
}

#' Get Group Counts for Sample Size
#'
#' Returns the expected group counts for a given n using paired-coupled allocation
#' 
#' @param n Sample size
#' @param seed Seed for reproducibility of random allocation
#'
#' @return Named vector of counts [n1, n2, n3, n4]
get_group_counts <- function(n, seed = NULL) {
  allocation <- assign_paired_coupled(n, seed)
  counts <- table(factor(allocation, levels = 1:4))
  as.integer(counts)
}

#' Compute Group Weights from Counts
#'
#' Converts group counts to probability weights for MC truth
#'
#' @param group_counts Vector of 4 group sizes
#'
#' @return Vector of 4 probabilities (sum to 1)
compute_group_weights <- function(group_counts) {
  group_counts / sum(group_counts)
}

# ============================================================================
# DEMONSTRATION: Show Patterns for Specific n
# ============================================================================

if (FALSE) {
  
  # Test n=13, 14, 15
  cat("Sample Size Patterns (Pair 1: 1↔4, Pair 2: 2↔3)\n")
  cat(strrep("=", 60), "\n\n")
  
  for (n_val in c(13, 14, 15, 25, 26, 27, 53, 54, 55)) {
    set.seed(42 + n_val)  # Different seed per n
    counts <- get_group_counts(n_val)
    q <- floor(n_val / 4)
    r <- n_val %% 4
    
    cat(sprintf("n=%d (q=%d, r=%d): counts=[%d,%d,%d,%d]",
                n_val, q, r, counts[1], counts[2], counts[3], counts[4]))
    
    # Check pairing
    pair1_balanced <- abs(counts[1] - counts[4]) <= 1
    pair2_balanced <- abs(counts[2] - counts[3]) <= 1
    
    if (r == 2) {
      # Should have one pair with +2 total
      pair1_sum <- counts[1] + counts[4]
      pair2_sum <- counts[2] + counts[3]
      if (abs(pair1_sum - pair2_sum) == 2) {
        cat("  ✓ Opposite pair boosted\n")
      } else {
        cat("  ✗ ERROR: r=2 should boost one pair\n")
      }
    } else {
      cat("\n")
    }
  }
}
